import { BusinessError } from '@kit.BasicServicesKit';
import { ClockHttp, HttpResult } from './ClockHttp';
import { ClockConfig, SetField } from '../model/ClockConfig';

export class ClockService {
  /** 把网络库的英文错误（如 Operation timeout）换成看得懂的中文；自己抛出的中文错误原样返回 */
  static errorText(e: BusinessError): string {
    const code: number | undefined = e.code;
    const msg: string = e.message !== undefined && e.message !== null ? e.message : '';
    if (code === 2300028) {
      return '时钟没有回应（连接超时）';
    }
    if (code === 2300007) {
      return '连不上这个地址，时钟可能关机了或者换了 IP';
    }
    if (code === 2300006) {
      return '找不到这个地址';
    }
    if (/[\u4e00-\u9fa5]/.test(msg)) {
      return msg;
    }
    return code !== undefined ? `网络错误（${code}）` : '网络错误';
  }

  /** 手动输入的地址校验：IPv4（可带端口）或主机名 */
  static isValidHost(s: string): boolean {
    const v: string = s.trim();
    const ipv4 = v.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(:\d{1,5})?$/);
    if (ipv4 !== null) {
      for (let i = 1; i <= 4; i++) {
        if (Number.parseInt(ipv4[i], 10) > 255) {
          return false;
        }
      }
      return true;
    }
    return /^[A-Za-z0-9]([A-Za-z0-9-]{0,62})(\.[A-Za-z0-9]([A-Za-z0-9-]{0,62}))*(:\d{1,5})?$/.test(v);
  }

  static base(ip: string): string {
    if (ip.startsWith('http://') || ip.startsWith('https://')) {
      return ip.endsWith('/') ? ip.substring(0, ip.length - 1) : ip;
    }
    return 'http://' + ip;
  }

  // ---- 时钟自带的网页（App 没跟上固件更新时用来兜底）----

  /** 时钟的配置主页 */
  static webHome(ip: string): string {
    return ClockService.base(ip) + '/';
  }

  /** 自定义表盘：导入 .cwf 表盘文件、恢复默认 */
  static customFacePage(ip: string): string {
    return ClockService.base(ip) + '/custom-clockface';
  }

  /** 自定义表盘编辑器：制作、保存分享 */
  static customFaceEditor(ip: string): string {
    return ClockService.base(ip) + '/custom-clockface/editor';
  }

  /** 读取全部配置（数据在响应头） */
  static async fetchConfig(ip: string): Promise<ClockConfig> {
    const r: HttpResult = await ClockHttp.get(ClockService.base(ip) + '/get', 4000);
    if (!r.ok()) {
      throw new Error(`读取配置失败（HTTP ${r.code}）`);
    }
    const cfg: ClockConfig = ClockConfig.fromHeaders(r.header);
    if (cfg.version.length === 0) {
      throw new Error('设备返回数据异常，未识别到固件版本');
    }
    return cfg;
  }

  /** 探测是否为可用的时钟设备：是则返回固件版本，否则返回空串 */
  static async probeVersion(ip: string, timeout: number = 1800): Promise<string> {
    try {
      const r: HttpResult = await ClockHttp.get(ClockService.base(ip) + '/get', timeout);
      if (!r.ok()) {
        return '';
      }
      return ClockConfig.pick(r.header, 'version');
    } catch (e) {
      return '';
    }
  }

  static async probe(ip: string, timeout: number = 1800): Promise<boolean> {
    const v: string = await ClockService.probeVersion(ip, timeout);
    return v.length > 0;
  }

  /** 写入配置：部分更新，未提交字段保持不变 */
  static async apply(ip: string, fields: SetField[]): Promise<void> {
    if (fields.length === 0) {
      return;
    }
    const parts: string[] = [];
    for (let i = 0; i < fields.length; i++) {
      parts.push(fields[i].key + '=' + encodeURIComponent(fields[i].value));
    }
    const r: HttpResult = await ClockHttp.postForm(ClockService.base(ip) + '/set', parts.join('&'), 6000);
    if (!r.ok()) {
      throw new Error(`保存失败（HTTP ${r.code}）`);
    }
  }

  /** 读取光敏电阻 ADC 原始值 */
  static async readAdc(ip: string, pin: number): Promise<number> {
    const r: HttpResult = await ClockHttp.get(`${ClockService.base(ip)}/read?pin=${pin}`, 4000);
    if (!r.ok()) {
      throw new Error(`读取 ADC 失败（HTTP ${r.code}）`);
    }
    const v: string = ClockConfig.pick(r.header, 'pin');
    const n: number = Number.parseInt(v, 10);
    return Number.isNaN(n) ? -1 : n;
  }

  /**
   * 重启。固件先回 204 再立即重启，个别情况下连接会在收到响应前断开，
   * 所以网络异常不一定代表失败，调用方按「可能已在重启」提示。
   */
  static async restart(ip: string): Promise<void> {
    const r: HttpResult = await ClockHttp.postForm(ClockService.base(ip) + '/restart', '', 3000);
    if (!r.ok()) {
      throw new Error(`重启失败（HTTP ${r.code}）`);
    }
  }

  /** 擦除 WiFi 并重启，随后设备会回到配网热点模式 */
  static async erase(ip: string): Promise<void> {
    const r: HttpResult = await ClockHttp.postForm(ClockService.base(ip) + '/erase', '', 3000);
    if (!r.ok()) {
      throw new Error(`擦除失败（HTTP ${r.code}）`);
    }
  }
}
