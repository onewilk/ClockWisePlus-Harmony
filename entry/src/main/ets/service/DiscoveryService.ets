import { http } from '@kit.NetworkKit';
import { wifiManager } from '@kit.ConnectivityKit';
import { ClockHttp } from './ClockHttp';
import { ClockService } from './ClockService';
import { tr } from '../common/I18n';

export class DiscoveredDevice {
  chipId: string = '';
  localIp: string = '';
  ssid: string = '';
  deviceType: string = 'ClockWise Plus';
  lastSeen: string = '';
  online: boolean = false;
  version: string = '';

  /** 名称：优先 chipId，方便区分多台设备 */
  label(): string {
    if (this.chipId.length > 0) {
      return tr('common_clock_name', this.chipId);
    }
    return this.localIp;
  }
}

const DISCOVERY_URL: string = 'https://topyuan.top/clock/findapi';
const SUPPORTED_TYPE: string = 'ClockWise Plus';

export class DiscoveryService {
  /**
   * 云端发现：服务器用访问者公网 IP 匹配设备上报的公网 IP，
   * 返回最近 12 小时有上报、且公网 IP 相同的设备。
   */
  static async discover(): Promise<DiscoveredDevice[]> {
    let text: string = '';
    let code: number = 0;
    const req = http.createHttp();
    try {
      const resp = await req.request(DISCOVERY_URL, {
        method: http.RequestMethod.GET,
        connectTimeout: 6000,
        readTimeout: 8000,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false
      });
      code = resp.responseCode;
      text = typeof resp.result === 'string' ? resp.result as string : '';
    } catch (e) {
      throw new Error(tr('err_cloud_failed'));
    } finally {
      req.destroy();
    }
    if (code !== 200) {
      throw new Error(tr('err_cloud_unavailable', String(code)));
    }

    const list: DiscoveredDevice[] = [];
    if (text.trim().length === 0) {
      return list;
    }
    let arr: Array<Record<string, string>> = [];
    try {
      arr = JSON.parse(text) as Array<Record<string, string>>;
    } catch (e) {
      throw new Error(tr('err_cloud_bad_data'));
    }
    if (!Array.isArray(arr)) {
      return list;
    }
    for (let i = 0; i < arr.length; i++) {
      const o = arr[i];
      const d = new DiscoveredDevice();
      d.chipId = DiscoveryService.field(o, 'chipId');
      d.localIp = DiscoveryService.field(o, 'localIp');
      d.ssid = DiscoveryService.field(o, 'ssid');
      d.deviceType = DiscoveryService.field(o, 'deviceType');
      d.lastSeen = DiscoveryService.field(o, 'lastSeen');
      // 同一个查找服务也会返回作者的其他型号（SuperY 等），它们的本地接口不同，这里只保留 ClockWise Plus
      const typeOk: boolean = d.deviceType.length === 0 || d.deviceType === SUPPORTED_TYPE;
      if (d.localIp.length > 0 && typeOk) {
        list.push(d);
      }
    }
    return list;
  }

  private static field(o: Record<string, string>, key: string): string {
    const v = o[key];
    return v === undefined || v === null ? '' : String(v);
  }

  /** 逐个在局域网内校验可达性，并补充固件版本 */
  static async verify(list: DiscoveredDevice[]): Promise<DiscoveredDevice[]> {
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < list.length; i++) {
      const d: DiscoveredDevice = list[i];
      tasks.push(DiscoveryService.verifyOne(d));
    }
    await Promise.all(tasks);
    return list;
  }

  private static async verifyOne(d: DiscoveredDevice): Promise<void> {
    try {
      const cfg = await ClockService.fetchConfig(d.localIp);
      d.online = true;
      d.version = cfg.version;
      if (d.ssid.length === 0) {
        d.ssid = cfg.wifiSsid;
      }
    } catch (e) {
      d.online = false;
    }
  }

  /** 本机所在 WiFi 的 IPv4 地址，失败返回空串 */
  static currentLocalIp(): string {
    try {
      const info = wifiManager.getIpInfo();
      const v: number = info.ipAddress;
      if (v === 0) {
        return '';
      }
      const a: number = (v >>> 24) & 0xff;
      const b: number = (v >>> 16) & 0xff;
      const c: number = (v >>> 8) & 0xff;
      const d: number = v & 0xff;
      return `${a}.${b}.${c}.${d}`;
    } catch (e) {
      return '';
    }
  }

  /**
   * 局域网兜底扫描：云端发现依赖公网 IP 匹配，在 CGNAT / 双栈 / VPN 场景会失效，
   * 此时直接扫当前 /24 网段，用 /get 探测。
   */
  static async scanSubnet(onProgress: (done: number, found: DiscoveredDevice[]) => void): Promise<DiscoveredDevice[]> {
    const localIp: string = DiscoveryService.currentLocalIp();
    if (localIp.length === 0) {
      throw new Error(tr('err_no_local_ip'));
    }
    const segs: string[] = localIp.split('.');
    const prefix: string = `${segs[0]}.${segs[1]}.${segs[2]}.`;
    const targets: string[] = [];
    for (let i = 1; i <= 254; i++) {
      const ip: string = prefix + i;
      if (ip === localIp) {
        continue;
      }
      targets.push(ip);
    }

    const found: DiscoveredDevice[] = [];
    let done: number = 0;
    const chunk: number = 48;
    for (let start = 0; start < targets.length; start += chunk) {
      const batch: string[] = targets.slice(start, start + chunk);
      const jobs: Promise<void>[] = [];
      for (let i = 0; i < batch.length; i++) {
        const ip: string = batch[i];
        jobs.push(DiscoveryService.probeInto(ip, found));
      }
      await Promise.all(jobs);
      found.sort((a: DiscoveredDevice, b: DiscoveredDevice) => DiscoveryService.lastOctet(a.localIp) -
        DiscoveryService.lastOctet(b.localIp));
      done += batch.length;
      onProgress(done, found);
    }
    return found;
  }

  private static async probeInto(ip: string, found: DiscoveredDevice[]): Promise<void> {
    const version: string = await ClockService.probeVersion(ip);
    if (version.length > 0) {
      const d = new DiscoveredDevice();
      d.localIp = ip;
      d.online = true;
      d.version = version;
      found.push(d);
    }
  }

  private static lastOctet(ip: string): number {
    const n: number = Number.parseInt(ip.substring(ip.lastIndexOf('.') + 1), 10);
    return Number.isNaN(n) ? 0 : n;
  }

  /** 手动 IP 校验 */
  static async probeIp(ip: string): Promise<DiscoveredDevice> {
    const cfg = await ClockService.fetchConfig(ip);
    const d = new DiscoveredDevice();
    d.localIp = ip;
    d.online = true;
    d.version = cfg.version;
    d.ssid = cfg.wifiSsid;
    return d;
  }
}
