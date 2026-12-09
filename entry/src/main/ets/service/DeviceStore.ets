import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { tr } from '../common/I18n';

export class SavedDevice {
  ip: string = '';
  chipId: string = '';
  name: string = '';
  version: string = '';
  ssid: string = '';
  updatedAt: number = 0;
}

const STORE_NAME: string = 'clock_devices';
const KEY_DEVICES: string = 'devices';

export class DeviceStore {
  private static pref: preferences.Preferences | null = null;

  static async init(ctx: common.Context): Promise<void> {
    if (DeviceStore.pref !== null) {
      return;
    }
    DeviceStore.pref = await preferences.getPreferences(ctx, STORE_NAME);
  }

  private static async ensure(ctx?: common.Context): Promise<preferences.Preferences> {
    if (DeviceStore.pref === null && ctx !== undefined) {
      await DeviceStore.init(ctx);
    }
    if (DeviceStore.pref === null) {
      throw new Error(tr('err_store_not_ready'));
    }
    return DeviceStore.pref;
  }

  static async list(ctx: common.Context): Promise<SavedDevice[]> {
    const p: preferences.Preferences = await DeviceStore.ensure(ctx);
    const raw: string = await p.get(KEY_DEVICES, '[]') as string;
    const out: SavedDevice[] = [];
    try {
      const arr = JSON.parse(raw) as Array<Record<string, string | number>>;
      for (let i = 0; i < arr.length; i++) {
        const o = arr[i];
        const d = new SavedDevice();
        d.ip = String(o['ip'] === undefined ? '' : o['ip']);
        d.chipId = String(o['chipId'] === undefined ? '' : o['chipId']);
        d.name = String(o['name'] === undefined ? '' : o['name']);
        d.version = String(o['version'] === undefined ? '' : o['version']);
        d.ssid = String(o['ssid'] === undefined ? '' : o['ssid']);
        const t = o['updatedAt'];
        d.updatedAt = typeof t === 'number' ? t : 0;
        if (d.ip.length > 0) {
          out.push(d);
        }
      }
    } catch (e) {
      return out;
    }
    // 最近使用的在前
    out.sort((a: SavedDevice, b: SavedDevice) => b.updatedAt - a.updatedAt);
    return out;
  }

  /**
   * 新增或更新。同一 IP 或同一 chipId 的旧记录全部替换成这一条，
   * 避免设备换了 IP（DHCP 重新分配）后存成两条。
   * 新记录没带 chipId / 名称时沿用旧记录里的。
   */
  static async upsert(ctx: common.Context, d: SavedDevice): Promise<void> {
    const p: preferences.Preferences = await DeviceStore.ensure(ctx);
    const all: SavedDevice[] = await DeviceStore.list(ctx);
    const keep: SavedDevice[] = [];
    for (let i = 0; i < all.length; i++) {
      const o: SavedDevice = all[i];
      const same: boolean = o.ip === d.ip || (d.chipId.length > 0 && o.chipId === d.chipId);
      if (!same) {
        keep.push(o);
        continue;
      }
      if (d.chipId.length === 0 && o.chipId.length > 0 && o.ip === d.ip) {
        d.chipId = o.chipId;
      }
      if (d.name.length === 0) {
        d.name = o.name;
      }
    }
    keep.push(d);
    await p.put(KEY_DEVICES, JSON.stringify(keep));
    await p.flush();
  }

  static async remove(ctx: common.Context, ip: string): Promise<void> {
    const p: preferences.Preferences = await DeviceStore.ensure(ctx);
    const all: SavedDevice[] = await DeviceStore.list(ctx);
    const keep: SavedDevice[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].ip !== ip) {
        keep.push(all[i]);
      }
    }
    await p.put(KEY_DEVICES, JSON.stringify(keep));
    await p.flush();
  }

  /** 最近使用的设备，没有返回 null */
  static async latest(ctx: common.Context): Promise<SavedDevice | null> {
    const all: SavedDevice[] = await DeviceStore.list(ctx);
    return all.length > 0 ? all[0] : null;
  }
}
