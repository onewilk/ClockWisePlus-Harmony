import { common, scriptManager } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { initI18n } from '../../../src/main/ets/common/I18n';
import { ClockService } from '../../../src/main/ets/service/ClockService';
import { CustomFaceService, SlotResult } from '../../../src/main/ets/service/CustomFaceService';
import { DeviceStore, SavedDevice } from '../../../src/main/ets/service/DeviceStore';
import { FaceLibrary, LibraryFace } from '../../../src/main/ets/service/FaceLibrary';
import { ClockConfig, SetField } from '../../../src/main/ets/model/ClockConfig';
import { CUSTOM_FACE_ID, FACES, FaceInfo, faceTitle } from '../../../src/main/ets/model/Faces';

/** 固件 v4.4 起才有 28 号自定义表盘 */
const CUSTOM_MIN_VERSION: number = 4.4;
/** 自带表盘的常见中文叫法 → 表盘编号 */
const FACE_ALIASES: Record<string, number> = {
  '马里奥': 1, '超级马里奥': 1, '超级玛丽': 1, '吃豆人': 2, '世界地图': 3, '地图': 3, '文字时钟': 4, '英文时钟': 4,
  '钟楼': 5, '宝可梦图鉴': 6, '图鉴': 6, '复古电脑': 7, '电脑': 7, '史努比': 8, '彩虹猫': 9, '变形金刚': 10,
  '我的世界火把': 11, '火把': 11, '咖啡': 12, '百事': 13, '百事可乐': 13, '皮卡丘': 14, '沙皮狗': 15, '女孩': 16,
  '卡比': 17, '星之卡比': 17, '拉布布': 18, '凯蒂猫': 19, 'kt猫': 19, '小星星': 20, '疯狂动物城': 21,
  '我的世界村庄': 22, '村庄': 22, '代码': 23, '雨窗': 24, '下雨': 24, 'gta': 25, '侠盗猎车': 25, '塞尔达': 26,
  '日出': 26, '粒子': 27, '粒子时钟': 27, '自定义': 28, '自定义表盘': 28
};
const NIGHT_MODES: Record<string, number> = { 'none': 0, 'screen_off': 1, 'big_clock': 2 };
const NIGHT_MODE_TEXT: string[] = ['不处理', '关闭显示', '超大时钟'];
const BRIGHT_METHOD_TEXT: string[] = ['环境光自动调节', '按时段调节', '固定亮度'];
const AUTO_CHANGE: Record<string, number> = { 'off': 0, 'order': 1, 'random': 2 };
const AUTO_CHANGE_TEXT: string[] = ['关闭', '按顺序', '随机'];

/** 找到的时钟和它当前的配置 */
class Target {
  dev: SavedDevice;
  cfg: ClockConfig;

  constructor(dev: SavedDevice, cfg: ClockConfig) {
    this.dev = dev;
    this.cfg = cfg;
  }
}

/** 解析失败时带着要回给小艺的错误 */
class Failure extends Error {
  errCode: string;
  suggestion: string;

  constructor(errCode: string, errMsg: string, suggestion: string) {
    super(errMsg);
    this.errCode = errCode;
    this.suggestion = suggestion;
  }
}

function clockTitle(d: SavedDevice): string {
  if (d.name.length > 0) {
    return d.name;
  }
  return d.chipId.length > 0 ? '时钟 ' + d.chipId : d.ip;
}

function norm(s: string): string {
  return s.trim().toLowerCase().replace(/[\s\-_·・.]/g, '');
}

function arg(argv: string[], i: number): string {
  return i < argv.length && argv[i] !== undefined && argv[i] !== null ? String(argv[i]).trim() : '';
}

function two(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

/** 'HH:MM' / 'H:MM' / '22' → [时, 分]，不合法返回 null */
function parseTime(s: string): number[] | null {
  const m = s.trim().match(/^(\d{1,2})(?:[:：](\d{1,2}))?$/);
  if (m === null) {
    return null;
  }
  const h: number = Number.parseInt(m[1], 10);
  const mm: number = m[2] !== undefined ? Number.parseInt(m[2], 10) : 0;
  if (h < 0 || h > 23 || mm < 0 || mm > 59) {
    return null;
  }
  return [h, mm];
}

/**
 * 「像素时钟」开放给小艺的 Skill 入口。每个 public 方法对应 SKILL.md 里的一项能力，
 * 参数按 arg1、arg2… 的顺序传入，都是字符串；不需要的参数传空字符串。
 * 结果按 SKILL.md 的返回值契约，用 completeArkTSScriptInApp 回传。
 */
export default class ClockSkill {
  // ---- 能力 ----

  /** 列出已保存的时钟和在线状态 */
  public async listClocks(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, async (ctx: common.Context): Promise<Record<string, Object>> => {
      const all: SavedDevice[] = await this.devices(ctx);
      const configs: Array<ClockConfig | null> = await Promise.all(all.map(
        (d: SavedDevice): Promise<ClockConfig | null> => ClockService.fetchConfig(d.ip).catch((): null => null)));
      const clocks: Array<Record<string, Object>> = [];
      for (let i = 0; i < all.length; i++) {
        const c: ClockConfig | null = configs[i];
        const item: Record<string, Object> = {
          'name': clockTitle(all[i]),
          'ip': all[i].ip,
          'online': c !== null,
          'isDefault': i === 0
        };
        if (c !== null) {
          item['firmware'] = c.version;
          item['currentFace'] = faceTitle(c.clockFace);
        }
        clocks.push(item);
      }
      const data: Record<string, Object> = { 'clocks': clocks };
      return data;
    });
  }

  /** 查看一台时钟的状态：当前表盘、亮度、夜间策略、自动换表盘 */
  public async getClockStatus(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, async (ctx: common.Context): Promise<Record<string, Object>> => {
      const t: Target = await this.target(ctx, arg(argv, 0));
      return this.status(t);
    });
  }

  /** 调亮度：arg1 百分比 1–100，arg2 时钟 */
  public async setBrightness(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, async (ctx: common.Context): Promise<Record<string, Object>> => {
      const raw: string = arg(argv, 0).replace(/[%％]/g, '');
      const pct: number = Number.parseFloat(raw);
      if (raw.length === 0 || Number.isNaN(pct) || pct < 1 || pct > 100) {
        throw new Failure('ERR_INVALID_PARAMS', `brightness out of range: ${raw}`, '亮度要在 1% 到 100% 之间，你想调到多少？');
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      const value: number = Math.max(1, Math.min(255, Math.round(pct * 255 / 100)));
      await ClockService.apply(t.dev.ip, [new SetField('displayBright', `${value}`)]);
      const after: ClockConfig = await ClockService.fetchConfig(t.dev.ip);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'brightnessPercent': Math.round(after.displayBright * 100 / 255),
        'brightMethod': BRIGHT_METHOD_TEXT[after.brightMethod] ?? '',
        'note': after.brightMethod === 0 ? '现在是环境光自动调节，设置的是最亮时的亮度' :
          (after.brightMethod === 1 ? '现在是按时段调节，设置的是夜间时段以外的亮度' : '')
      };
      return data;
    });
  }

  /** 夜间策略：arg1 none|screen_off|big_clock（空=不改），arg2 开始 HH:MM，arg3 结束 HH:MM，arg4 时钟 */
  public async setNightPolicy(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, async (ctx: common.Context): Promise<Record<string, Object>> => {
      const policy: string = arg(argv, 0).toLowerCase();
      const startText: string = arg(argv, 1);
      const endText: string = arg(argv, 2);
      if (policy.length > 0 && NIGHT_MODES[policy] === undefined) {
        throw new Failure('ERR_INVALID_PARAMS', `unknown policy: ${policy}`, '夜间可以关闭显示、显示超大时钟或者不处理，你想要哪种？');
      }
      const start: number[] | null = startText.length > 0 ? parseTime(startText) : null;
      const end: number[] | null = endText.length > 0 ? parseTime(endText) : null;
      if ((startText.length > 0 && start === null) || (endText.length > 0 && end === null)) {
        throw new Failure('ERR_INVALID_PARAMS', 'bad time', '没听清夜间时段，请说一下从几点到几点。');
      }
      if ((start === null) !== (end === null)) {
        throw new Failure('ERR_INVALID_PARAMS', 'need both start and end', '夜间时段要同时有开始和结束时间，从几点到几点？');
      }
      if (policy.length === 0 && start === null) {
        throw new Failure('ERR_INVALID_PARAMS', 'nothing to change', '你想把夜间改成关屏、超大时钟，还是调整夜间时段？');
      }
      const t: Target = await this.target(ctx, arg(argv, 3));
      const fields: SetField[] = [];
      const notes: string[] = [];
      if (policy.length > 0) {
        fields.push(new SetField('nightMode', `${NIGHT_MODES[policy]}`));
      }
      if (start !== null && end !== null) {
        fields.push(new SetField('nightStarth', `${start[0]}`));
        fields.push(new SetField('nightStartm', `${start[1]}`));
        fields.push(new SetField('nightEndh', `${end[0]}`));
        fields.push(new SetField('nightEndm', `${end[1]}`));
        // 夜间时段只在「按时段调节」亮度时生效
        if (t.cfg.brightMethod !== 1) {
          fields.push(new SetField('brightMethod', '1'));
          notes.push('夜间时段只在按时段调节亮度时生效，已把亮度改为按时段调节');
        }
      } else if (t.cfg.brightMethod === 2) {
        notes.push('现在是固定亮度，夜间策略不会生效；要按时间生效，请告诉我夜间从几点到几点');
      } else if (t.cfg.brightMethod === 0) {
        notes.push('现在是环境光自动调节，光线变暗时才会进入夜间');
      }
      await ClockService.apply(t.dev.ip, fields);
      const after: ClockConfig = await ClockService.fetchConfig(t.dev.ip);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'nightPolicy': NIGHT_MODE_TEXT[after.nightMode] ?? '',
        'nightPeriod': `${two(after.nightStarth)}:${two(after.nightStartm)}-${two(after.nightEndh)}:${two(after.nightEndm)}`,
        'brightMethod': BRIGHT_METHOD_TEXT[after.brightMethod] ?? '',
        'note': notes.join('；')
      };
      return data;
    });
  }

  /** 列出可以切换的表盘：自带 28 个 + 我的表盘 */
  public async listFaces(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, async (ctx: common.Context): Promise<Record<string, Object>> => {
      FaceLibrary.init(ctx);
      const builtIn: Array<Record<string, Object>> = FACES.map((f: FaceInfo): Record<string, Object> => {
        const r: Record<string, Object> = { 'id': f.id, 'name': f.title() };
        return r;
      });
      const mine: string[] = FaceLibrary.list().map((f: LibraryFace): string => f.name);
      const data: Record<string, Object> = { 'builtIn': builtIn, 'myFaces': mine };
      return data;
    });
  }

  /** 切换表盘：arg1 表盘名或编号，arg2 时钟 */
  public async switchFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, async (ctx: common.Context): Promise<Record<string, Object>> => {
      const query: string = arg(argv, 0);
      if (query.length === 0) {
        throw new Failure('ERR_INVALID_PARAMS', 'empty face name', '想换成哪个表盘？');
      }
      FaceLibrary.init(ctx);
      const mine: LibraryFace | null = this.matchMine(query);
      const builtIn: number = mine === null ? this.matchBuiltIn(query) : -1;
      if (mine === null && builtIn < 0) {
        throw new Failure('ERR_NOT_FOUND', `no face matches ${query}`,
          `没有找到叫「${query}」的表盘。可以说自带表盘的名字（比如 Super Mario、Pikachu），或者「我的表盘」里的名字。`);
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      if (mine !== null) {
        const v: number = Number.parseFloat(t.cfg.version);
        if (!Number.isNaN(v) && v < CUSTOM_MIN_VERSION) {
          throw new Failure('ERR_UNSUPPORTED', `firmware ${t.cfg.version}`,
            `这台时钟的固件是 v${t.cfg.version}，要 v4.4 以上才能用「我的表盘」，时钟会自动更新固件。`);
        }
        const r: SlotResult = await CustomFaceService.apply(t.dev.ip, FaceLibrary.read(mine.id));
        if (!r.ok) {
          throw new Failure('ERR_CLOCK_REJECTED', r.code, r.message());
        }
        FaceLibrary.touch(mine.id);
        const data: Record<string, Object> = {
          'clock': clockTitle(t.dev),
          'face': mine.name,
          'source': '我的表盘',
          'note': r.code === 'saved_night' ? '时钟正处于夜间大字模式，退出后才会显示' : ''
        };
        return data;
      }
      await ClockService.apply(t.dev.ip, [new SetField('clockFace', `${builtIn}`)]);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'face': faceTitle(builtIn),
        'source': builtIn === CUSTOM_FACE_ID ? '自定义表盘' : '自带表盘',
        'note': ''
      };
      return data;
    });
  }

  /** 自动换表盘：arg1 off|order|random，arg2 间隔分钟（0=每天 0 点，空=不改），arg3 时钟 */
  public async setAutoChange(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, async (ctx: common.Context): Promise<Record<string, Object>> => {
      const mode: string = arg(argv, 0).toLowerCase();
      if (AUTO_CHANGE[mode] === undefined) {
        throw new Failure('ERR_INVALID_PARAMS', `unknown mode: ${mode}`, '自动换表盘可以关闭、按顺序或随机，你想要哪种？');
      }
      const intervalText: string = arg(argv, 1);
      const fields: SetField[] = [new SetField('autoChange', `${AUTO_CHANGE[mode]}`)];
      if (intervalText.length > 0) {
        const iv: number = Number.parseInt(intervalText, 10);
        if (Number.isNaN(iv) || !(iv === 0 || (iv >= 10 && iv <= 1440 && iv % 10 === 0))) {
          throw new Failure('ERR_INVALID_PARAMS', `bad interval: ${intervalText}`,
            '换表盘的间隔可以是每天 0 点，或者 10 分钟到 24 小时之间（按 10 分钟取整），你想多久换一次？');
        }
        fields.push(new SetField('autoInterval', `${iv}`));
      }
      const t: Target = await this.target(ctx, arg(argv, 2));
      await ClockService.apply(t.dev.ip, fields);
      const after: ClockConfig = await ClockService.fetchConfig(t.dev.ip);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'autoChange': AUTO_CHANGE_TEXT[after.autoChange] ?? '',
        'interval': after.autoInterval === 0 ? '每天 0 点' : `每 ${after.autoInterval} 分钟`
      };
      return data;
    });
  }

  // ---- 内部 ----

  private async devices(ctx: common.Context): Promise<SavedDevice[]> {
    await DeviceStore.init(ctx);
    const all: SavedDevice[] = await DeviceStore.list(ctx);
    if (all.length === 0) {
      throw new Failure('ERR_NO_CLOCK', 'no saved clock', '像素时钟 App 里还没有连接过时钟，请先打开 App 连接一台时钟。');
    }
    return all;
  }

  /** 按名字、IP 或芯片编号找时钟；空则用最近用过的那台。顺带读出当前配置，连不上就报错 */
  private async target(ctx: common.Context, query: string): Promise<Target> {
    const all: SavedDevice[] = await this.devices(ctx);
    let dev: SavedDevice | undefined = all[0];
    if (query.length > 0) {
      const q: string = norm(query);
      dev = all.find((d: SavedDevice): boolean => norm(clockTitle(d)) === q || d.ip === query.trim() || d.chipId === query.trim());
      if (dev === undefined) {
        dev = all.find((d: SavedDevice): boolean => norm(clockTitle(d)).includes(q) || d.ip.includes(query.trim()));
      }
      if (dev === undefined) {
        throw new Failure('ERR_CLOCK_NOT_FOUND', `no clock matches ${query}`,
          `没有找到「${query}」这台时钟。已保存的有：${all.map((d: SavedDevice): string => clockTitle(d)).join('、')}。`);
      }
    }
    const found: SavedDevice = dev as SavedDevice;
    try {
      const cfg: ClockConfig = await ClockService.fetchConfig(found.ip);
      return new Target(found, cfg);
    } catch (e) {
      throw new Failure('ERR_OFFLINE', ClockService.errorText(e as BusinessError),
        `连不上「${clockTitle(found)}」，请确认手机和时钟连的是同一个 WiFi、时钟已开机。`);
    }
  }

  private status(t: Target): Record<string, Object> {
    const c: ClockConfig = t.cfg;
    const data: Record<string, Object> = {
      'clock': clockTitle(t.dev),
      'firmware': c.version,
      'currentFace': faceTitle(c.clockFace),
      'brightMethod': BRIGHT_METHOD_TEXT[c.brightMethod] ?? '',
      'brightnessPercent': Math.round(c.displayBright * 100 / 255),
      'nightPolicy': NIGHT_MODE_TEXT[c.nightMode] ?? '',
      'nightPeriod': `${two(c.nightStarth)}:${two(c.nightStartm)}-${two(c.nightEndh)}:${two(c.nightEndm)}`,
      'autoChange': AUTO_CHANGE_TEXT[c.autoChange] ?? '',
      'autoInterval': c.autoInterval === 0 ? '每天 0 点' : `每 ${c.autoInterval} 分钟`,
      'use24h': c.use24hFormat === 1,
      'wifi': c.wifiSsid
    };
    return data;
  }

  private matchMine(query: string): LibraryFace | null {
    const q: string = norm(query);
    const list: LibraryFace[] = FaceLibrary.list();
    const exact: LibraryFace | undefined = list.find((f: LibraryFace): boolean => norm(f.name) === q);
    if (exact !== undefined) {
      return exact;
    }
    const partial: LibraryFace[] = list.filter((f: LibraryFace): boolean => q.length >= 2 && norm(f.name).includes(q));
    return partial.length === 1 ? partial[0] : null;
  }

  /** 自带表盘：编号、英文名、常见中文叫法；找不到返回 -1 */
  private matchBuiltIn(query: string): number {
    const q: string = norm(query);
    const n: number = Number.parseInt(q, 10);
    if (`${n}` === q && n >= 1 && n <= FACES.length) {
      return n;
    }
    const byName: FaceInfo | undefined = FACES.find((f: FaceInfo): boolean => norm(f.title()) === q);
    if (byName !== undefined) {
      return byName.id;
    }
    const alias: number | undefined = FACE_ALIASES[q];
    if (alias !== undefined) {
      return alias;
    }
    const partial: FaceInfo[] = FACES.filter((f: FaceInfo): boolean => q.length >= 3 && norm(f.title()).includes(q));
    return partial.length === 1 ? partial[0].id : -1;
  }

  /** 统一执行和回包：成功 code 0，失败 code -1，回包格式与 SKILL.md 一致 */
  private async run(info: scriptManager.ArkTSScriptInfo,
    body: (ctx: common.Context) => Promise<Record<string, Object>>): Promise<void> {
    let result: scriptManager.ExecuteResult;
    // 服务层的提示文字走资源文件，Skill 不经过 EntryAbility.onCreate，这里先初始化
    initI18n(info.context as common.Context);
    try {
      const data: Record<string, Object> = await body(info.context as common.Context);
      const payload: Record<string, Object> = { 'type': 'result', 'status': 'success', 'data': data };
      result = { code: 0, result: payload };
    } catch (e) {
      let errCode: string = 'ERR_INTERNAL';
      let suggestion: string = '时钟没有回应，稍后再试试。';
      let errMsg: string = '';
      if (e instanceof Failure) {
        errCode = e.errCode;
        suggestion = e.suggestion;
        errMsg = e.message;
      } else {
        errMsg = ClockService.errorText(e as BusinessError);
      }
      const payload: Record<string, Object> = {
        'type': 'result',
        'status': 'failed',
        'errCode': errCode,
        'errMsg': errMsg.length > 0 ? errMsg : errCode,
        'suggestion': suggestion
      };
      result = { code: -1, result: payload };
    }
    try {
      await scriptManager.completeArkTSScriptInApp(info.context, info.requestCode, result);
    } catch (e) {
      const err = e as BusinessError;
      console.error(`completeArkTSScriptInApp failed, code: ${err.code}, message: ${err.message}`);
    }
  }
}
