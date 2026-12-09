import { tr } from '../common/I18n';

/**
 * ClockWise Plus 设备配置模型
 *
 * 数据来源：GET http://<ip>/get
 * 注意：固件不返回 JSON，而是把全部配置放在 HTTP 响应头里，状态码 204、响应体为空。
 * 响应头名称大小写不敏感（部分客户端会把 displayBright 归一为 displaybright），
 * 因此所有读取都必须走不区分大小写的匹配。
 */

export class SetField {
  key: string;
  value: string;

  constructor(key: string, value: string) {
    this.key = key;
    this.value = value;
  }
}

export class ClockConfig {
  // ---- 显示 ----
  displayBright: number = 205;
  autoBrightMin: number = 30;
  autoBrightMax: number = 2000;
  brightMethod: number = 0; // 0 环境光 1 按时段 2 固定
  nightLevel: number = 1;

  // ---- 夜间时段 ----
  nightStarth: number = 22;
  nightStartm: number = 0;
  nightEndh: number = 8;
  nightEndm: number = 0;

  // ---- 夜间策略 ----
  nightMode: number = 2; // 0 无 1 关屏 2 超大时钟
  superColor: number = 16936; // RGB565

  // ---- 时间 ----
  use24hFormat: number = 1;
  ntpServer: string = 'ntp2.aliyun.com';
  ntpFailRestart: number = 1;
  timemode: number = 0; // 0 固定偏移 1 POSIX
  sqtext: string = '+8:00';
  posix: string = '<+8>-8';

  // ---- 表盘 ----
  clockFace: number = 1;
  displayRotation: number = 0;
  autoChange: number = 1; // 0 关 1 顺序 2 随机
  autoInterval: number = 0;
  faceControl: string = '1111111111111111111111111111';

  // ---- 硬件 ----
  specialLed: number = 0; // 0 RGB 1 RBG 2 GBR
  reversePhase: number = 0;
  ldrPin: number = 35;

  // ---- 其他 ----
  language: number = 0;
  wifiSsid: string = '';
  version: string = '';
  totalYear: number = 0;
  totalMonth: number = 0;
  totalDay: number = 0;

  /** 不区分大小写地从响应头取值 */
  static pick(headers: Record<string, string>, key: string): string {
    const target: string = key.toLowerCase();
    const keys: string[] = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === target) {
        const v: string = headers[keys[i]];
        return v === undefined || v === null ? '' : v.trim();
      }
    }
    return '';
  }

  static toInt(headers: Record<string, string>, key: string, def: number): number {
    const raw: string = ClockConfig.pick(headers, key);
    if (raw.length === 0) {
      return def;
    }
    const n: number = Number.parseInt(raw, 10);
    return Number.isNaN(n) ? def : n;
  }

  static toStr(headers: Record<string, string>, key: string, def: string): string {
    const raw: string = ClockConfig.pick(headers, key);
    return raw.length === 0 ? def : raw;
  }

  static fromHeaders(headers: Record<string, string>): ClockConfig {
    const c = new ClockConfig();
    c.displayBright = ClockConfig.toInt(headers, 'displayBright', c.displayBright);
    c.autoBrightMin = ClockConfig.toInt(headers, 'autoBrightMin', c.autoBrightMin);
    c.autoBrightMax = ClockConfig.toInt(headers, 'autoBrightMax', c.autoBrightMax);
    c.brightMethod = ClockConfig.toInt(headers, 'brightMethod', c.brightMethod);
    c.nightLevel = ClockConfig.toInt(headers, 'nightLevel', c.nightLevel);
    c.nightStarth = ClockConfig.toInt(headers, 'nightStarth', c.nightStarth);
    c.nightStartm = ClockConfig.toInt(headers, 'nightStartm', c.nightStartm);
    c.nightEndh = ClockConfig.toInt(headers, 'nightEndh', c.nightEndh);
    c.nightEndm = ClockConfig.toInt(headers, 'nightEndm', c.nightEndm);
    c.nightMode = ClockConfig.toInt(headers, 'nightMode', c.nightMode);
    c.superColor = ClockConfig.toInt(headers, 'superColor', c.superColor);
    c.use24hFormat = ClockConfig.toInt(headers, 'use24hFormat', c.use24hFormat);
    c.ntpServer = ClockConfig.toStr(headers, 'ntpServer', c.ntpServer);
    c.ntpFailRestart = ClockConfig.toInt(headers, 'ntpFailRestart', c.ntpFailRestart);
    c.timemode = ClockConfig.toInt(headers, 'timemode', c.timemode);
    c.sqtext = ClockConfig.toStr(headers, 'sqtext', c.sqtext);
    c.posix = ClockConfig.toStr(headers, 'posix', c.posix);
    c.clockFace = ClockConfig.toInt(headers, 'clockFace', c.clockFace);
    c.displayRotation = ClockConfig.toInt(headers, 'displayRotation', c.displayRotation);
    c.autoChange = ClockConfig.toInt(headers, 'autoChange', c.autoChange);
    c.autoInterval = ClockConfig.toInt(headers, 'autoInterval', c.autoInterval);
    c.faceControl = ClockConfig.toStr(headers, 'faceControl', c.faceControl);
    c.specialLed = ClockConfig.toInt(headers, 'specialLed', c.specialLed);
    c.reversePhase = ClockConfig.toInt(headers, 'reversePhase', c.reversePhase);
    c.ldrPin = ClockConfig.toInt(headers, 'ldrPin', c.ldrPin);
    c.language = ClockConfig.toInt(headers, 'language', c.language);
    c.wifiSsid = ClockConfig.toStr(headers, 'wifiSsid', c.wifiSsid);
    c.version = ClockConfig.toStr(headers, 'version', c.version);
    c.totalYear = ClockConfig.toInt(headers, 'totalYear', c.totalYear);
    c.totalMonth = ClockConfig.toInt(headers, 'totalMonth', c.totalMonth);
    c.totalDay = ClockConfig.toInt(headers, 'totalDay', c.totalDay);
    return c;
  }

  copy(): ClockConfig {
    const c = new ClockConfig();
    c.displayBright = this.displayBright;
    c.autoBrightMin = this.autoBrightMin;
    c.autoBrightMax = this.autoBrightMax;
    c.brightMethod = this.brightMethod;
    c.nightLevel = this.nightLevel;
    c.nightStarth = this.nightStarth;
    c.nightStartm = this.nightStartm;
    c.nightEndh = this.nightEndh;
    c.nightEndm = this.nightEndm;
    c.nightMode = this.nightMode;
    c.superColor = this.superColor;
    c.use24hFormat = this.use24hFormat;
    c.ntpServer = this.ntpServer;
    c.ntpFailRestart = this.ntpFailRestart;
    c.timemode = this.timemode;
    c.sqtext = this.sqtext;
    c.posix = this.posix;
    c.clockFace = this.clockFace;
    c.displayRotation = this.displayRotation;
    c.autoChange = this.autoChange;
    c.autoInterval = this.autoInterval;
    c.faceControl = this.faceControl;
    c.specialLed = this.specialLed;
    c.reversePhase = this.reversePhase;
    c.ldrPin = this.ldrPin;
    c.language = this.language;
    c.wifiSsid = this.wifiSsid;
    c.version = this.version;
    c.totalYear = this.totalYear;
    c.totalMonth = this.totalMonth;
    c.totalDay = this.totalDay;
    return c;
  }

  /** 累计运行时长文案 */
  runtimeText(): string {
    if (this.totalYear === 0 && this.totalMonth === 0 && this.totalDay === 0) {
      return tr('cfg_runtime_lt_day');
    }
    const parts: string[] = [];
    if (this.totalYear > 0) {
      parts.push(tr('cfg_runtime_years', String(this.totalYear)));
    }
    if (this.totalMonth > 0) {
      parts.push(tr('cfg_runtime_months', String(this.totalMonth)));
    }
    parts.push(tr('cfg_runtime_days', String(this.totalDay)));
    return parts.join(' ');
  }

  /** 亮度模式文案 */
  brightMethodText(): string {
    if (this.brightMethod === 0) {
      return tr('cfg_bright_auto');
    }
    return this.brightMethod === 1 ? tr('cfg_bright_schedule') : tr('cfg_bright_fixed');
  }

  nightModeText(): string {
    if (this.nightMode === 0) {
      return tr('cfg_night_none');
    }
    return this.nightMode === 1 ? tr('cfg_night_off') : tr('cfg_night_big');
  }

  autoChangeText(): string {
    if (this.autoChange === 0) {
      return tr('common_off');
    }
    return this.autoChange === 1 ? tr('cfg_auto_order') : tr('cfg_auto_random');
  }

  rotationText(): string {
    const deg: number[] = [0, 90, 180, 270];
    const i: number = this.displayRotation >= 0 && this.displayRotation <= 3 ? this.displayRotation : 0;
    return `${deg[i]}°`;
  }

  /** 已启用的表盘编号列表（1 基） */
  enabledFaces(): number[] {
    const out: number[] = [];
    for (let i = 0; i < this.faceControl.length && i < 28; i++) {
      if (this.faceControl.charAt(i) === '1') {
        out.push(i + 1);
      }
    }
    return out;
  }

  /** 生成 faceControl 掩码 */
  static maskFrom(enabled: boolean[]): string {
    let s: string = '';
    for (let i = 0; i < 28; i++) {
      s += i < enabled.length && enabled[i] ? '1' : '0';
    }
    return s;
  }

  /**
   * 保存前的校验。固件对多数字段不做检查，非法值会被静默截断或改成 0，
   * 所以在客户端拦下来。返回空串表示通过，否则是给用户看的原因。
   */
  validate(): string {
    if (this.ntpServer.length === 0) {
      return tr('cfg_err_ntp_empty');
    }
    if (/\s/.test(this.ntpServer)) {
      return tr('cfg_err_ntp_space');
    }
    if (this.timemode === 1 && !ClockConfig.isValidPosix(this.posix)) {
      return tr('cfg_err_posix');
    }
    if (this.timemode === 0 && ClockConfig.parseOffset(this.sqtext) === null) {
      return tr('cfg_err_offset');
    }
    if (!ClockConfig.inRange(this.nightStarth, 0, 23) || !ClockConfig.inRange(this.nightEndh, 0, 23) ||
      !ClockConfig.inRange(this.nightStartm, 0, 59) || !ClockConfig.inRange(this.nightEndm, 0, 59)) {
      return tr('cfg_err_night_range');
    }
    if (!ClockConfig.inRange(this.autoBrightMin, 1, 300) || !ClockConfig.inRange(this.autoBrightMax, 800, 4095)) {
      return tr('cfg_err_light_range');
    }
    if (this.autoInterval !== 0 && (this.autoInterval < 10 || this.autoInterval > 1440 || this.autoInterval % 10 !== 0)) {
      return tr('cfg_err_interval');
    }
    return '';
  }

  private static inRange(v: number, min: number, max: number): boolean {
    return Number.isInteger(v) && v >= min && v <= max;
  }

  // ---- 固定 UTC 偏移（timemode = 0）----

  static readonly MIN_OFFSET: number = -12 * 60;
  static readonly MAX_OFFSET: number = 14 * 60;

  /** 解析 "+8:00" / "-3:30" / "+08:00"，返回分钟数；格式不对返回 null */
  static parseOffset(s: string): number | null {
    const m = s.trim().match(/^([+-])(\d{1,2}):(\d{2})$/);
    if (m === null) {
      return null;
    }
    const sign: number = m[1] === '-' ? -1 : 1;
    const h: number = Number.parseInt(m[2], 10);
    const mm: number = Number.parseInt(m[3], 10);
    if (mm > 59) {
      return null;
    }
    const total: number = sign * (h * 60 + mm);
    if (total < ClockConfig.MIN_OFFSET || total > ClockConfig.MAX_OFFSET) {
      return null;
    }
    return total;
  }

  /** 分钟数 -> sqtext，格式与设备配置页一致：+8:00、-3:30、+5:45 */
  static formatOffset(totalMinutes: number): string {
    const sign: string = totalMinutes < 0 ? '-' : '+';
    const abs: number = Math.abs(totalMinutes);
    const mm: number = abs % 60;
    return `${sign}${Math.floor(abs / 60)}:${mm < 10 ? '0' + mm : '' + mm}`;
  }

  /**
   * 分钟数 -> 对应的 POSIX 字符串。POSIX 的符号与常识相反（东八区是 -8）。
   * 名称部分只允许 [A-Za-z0-9+-]，所以半点时区写成 <+0530>-5:30，整点写成 <+8>-8。
   */
  static posixForOffset(totalMinutes: number): string {
    const east: boolean = totalMinutes >= 0;
    const abs: number = Math.abs(totalMinutes);
    const h: number = Math.floor(abs / 60);
    const mm: number = abs % 60;
    const mm2: string = mm < 10 ? '0' + mm : '' + mm;
    const name: string = mm === 0 ? `${east ? '+' : '-'}${h}` : `${east ? '+' : '-'}${h < 10 ? '0' + h : '' + h}${mm2}`;
    const body: string = mm === 0 ? `${h}` : `${h}:${mm2}`;
    return `<${name}>${totalMinutes > 0 ? '-' : ''}${body}`;
  }

  /** POSIX 时区字符串校验（与固件文档给出的正则一致） */
  static isValidPosix(s: string): boolean {
    const re = new RegExp('^([a-zA-Z]{1,6}|<[a-zA-Z0-9+-]{1,6}>)([+-]?([0-9]|1[0-4])(:[0-5]\\d)?)' +
      '((([a-zA-Z]{1,6}|<[a-zA-Z0-9+-]{1,6}>)([+-]?([0-9]|1[0-4])(:[0-5]\\d)?)?)' +
      '(,M([1-9]|1[0-2]).([1-5]).([0-6])(/([0-9]|1[0-9]|2[0-4])(:[0-5]\\d)?)?' +
      ',M([1-9]|1[0-2]).([1-5]).([0-6])(/([0-9]|1[0-9]|2[0-4])(:[0-5]\\d)?)?)?)?$');
    return re.test(s);
  }

  /** RGB565 -> #RRGGBB */
  static rgb565ToHex(v: number): string {
    const r5: number = (v >> 11) & 0x1F;
    const g6: number = (v >> 5) & 0x3F;
    const b5: number = v & 0x1F;
    const r: number = Math.round(r5 * 255 / 31);
    const g: number = Math.round(g6 * 255 / 63);
    const b: number = Math.round(b5 * 255 / 31);
    return '#' + ClockConfig.hex2(r) + ClockConfig.hex2(g) + ClockConfig.hex2(b);
  }

  /** #RRGGBB -> RGB565 十进制值 */
  static hexToRgb565(hex: string): number {
    let h: string = hex.replace('#', '');
    if (h.length === 3) {
      h = h.charAt(0) + h.charAt(0) + h.charAt(1) + h.charAt(1) + h.charAt(2) + h.charAt(2);
    }
    if (h.length !== 6) {
      return 0;
    }
    const r: number = Number.parseInt(h.substring(0, 2), 16);
    const g: number = Number.parseInt(h.substring(2, 4), 16);
    const b: number = Number.parseInt(h.substring(4, 6), 16);
    const r5: number = Math.round(r * 31 / 255);
    const g6: number = Math.round(g * 63 / 255);
    const b5: number = Math.round(b * 31 / 255);
    return (r5 << 11) | (g6 << 5) | b5;
  }

  private static hex2(n: number): string {
    const s: string = n.toString(16).toUpperCase();
    return s.length === 1 ? '0' + s : s;
  }
}
