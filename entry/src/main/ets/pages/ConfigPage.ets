import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import {
  T, Card, AppBar, InfoRow, ToggleRow, Segmented, SliderRow, PrimaryButton, GhostButton, Dot, Chip
} from '../components/UI';
import { FaceCover, FaceNotice } from '../components/FaceCover';
import { Ui } from '../common/Ui';
import { ClockConfig, SetField } from '../model/ClockConfig';
import { ClockService } from '../service/ClockService';
import { ConfigDiff } from '../service/ConfigDiff';
import { DeviceStore, SavedDevice } from '../service/DeviceStore';
import { CUSTOM_FACE_ID, FACES, FaceInfo, findFace, faceTitle } from '../model/Faces';
import { SlotFace } from '../common/SlotFace';
import { LiveDisplay } from '../service/LiveDisplay';
import { DISPLAY_MIN_VERSION } from '../service/DisplayService';
import { IpParam, FaceFileParam, TAB_CONFIG, TAB_FACES, TAB_MAINTAIN } from '../model/Route';
import { tr } from '../common/I18n';

class Preset {
  name: string;
  value: string;

  constructor(name: string, value: string) {
    this.name = name;
    this.value = value;
  }
}

/** 轮换范围至少保留几个表盘 */
const MIN_ENABLED: number = 2;
const INTERVALS: number[] = [0, 30, 60, 180, 360, 720];
function intervalLabels(): string[] {
  return [tr('cfg_interval_midnight'), tr('cfg_interval_30m'), tr('cfg_interval_1h'), tr('cfg_interval_3h'), tr('cfg_interval_6h'), tr('cfg_interval_12h')];
}

/** 选项类改动稍等一下再写入，连点时合并成一次 */
const APPLY_DELAY: number = 250;
/** 时区加减按钮：连按时等停下来再写 */
const STEP_DELAY: number = 700;
/** 文本框：不自动写入，失焦或按回车时写 */
const ON_COMMIT: number = -1;

/**
 * 时钟设置，分三个标签，所有改动都立即写入时钟，没有「保存」按钮：
 *   表盘：当前表盘、自定义表盘入口、自动换表盘、全部表盘（切换 / 轮换范围）；
 *         固件 v4.42 起 28 号 Custom 显示时钟里实际保存的表盘（每次进页面现读，不缓存）
 *   配置：亮度、夜间策略、时间、时区、LED 屏幕。滑块松手后写入，文本框失焦或回车后写入；
 *         写入后回读，时钟修正过的值以读回的为准
 *   维护：设备信息、更新日志、重启、清除 WiFi
 */
@Entry
@Component
struct ConfigPage {
  @State ip: string = '';
  @State cfg: ClockConfig = new ClockConfig();
  @State orig: ClockConfig = new ClockConfig();
  @State loading: boolean = true;
  @State saving: boolean = false;
  @State error: string = '';
  @State adc: number = -1;
  @State readingAdc: boolean = false;
  /** 标题栏右侧的写入状态：写入中… / 已生效 */
  @State syncHint: string = '';
  @State tab: number = TAB_FACES;
  /** 表盘列表：0 切换表盘 1 轮换范围 */
  @State faceMode: number = 0;
  /** 表盘页的改动正在写入时钟 */
  @State faceBusy: boolean = false;
  @State faceColumns: string = '1fr 1fr 1fr';
  /** 宽屏（平板横屏、PC）时各标签改成两栏 */
  @State wide: boolean = false;
  /** 28 号表盘的缩略图换了以后自增 */
  @State slotRev: number = 0;
  /**
   * 时钟 28 号槽位里保存的表盘的缩略图，没有或读不到时为 undefined，显示自带预览图。
   * 必须是状态变量：放在普通字段里，换了表盘界面也不会重画。
   */
  @State slotMap: image.PixelMap | undefined = undefined;
  /** slotMap 所属的 SlotFace，换图时用来释放 */
  private slot: SlotFace | null = null;
  private slotReading: boolean = false;
  /** 正在读槽位时又要求刷新，读完再读一次，免得显示的是刷新前读到的 */
  private slotAgain: boolean = false;
  private tabsCtl: TabsController = new TabsController();
  private shownOnce: boolean = false;
  private flushTimer: number = -1;
  private hintTimer: number = -1;
  /** 写入过程中又有新改动，写完再写一次 */
  private flushAgain: boolean = false;

  private colors: Preset[] = [
    new Preset(tr('cfg_color_amber'), '#FFA840'),
    new Preset(tr('cfg_color_white'), '#FFFFFF'),
    new Preset(tr('cfg_color_warm_red'), '#FF5A4E'),
    new Preset(tr('cfg_color_green'), '#4ADE80'),
    new Preset(tr('cfg_color_sky'), '#5AC8FA'),
    new Preset(tr('cfg_color_purple'), '#B388FF')
  ];

  private ntpPresets: Preset[] = [
    new Preset(tr('cfg_ntp_aliyun'), 'ntp2.aliyun.com'),
    new Preset(tr('cfg_ntp_tencent'), 'time1.cloud.tencent.com'),
    new Preset(tr('cfg_ntp_microsoft'), 'time.windows.com')
  ];

  private halfHourZones: string[] = ['+5:30', '+5:45', '+9:30', '-3:30'];

  private posixPresets: Preset[] = [
    new Preset(tr('cfg_tz_us_east'), 'EST5EDT,M3.2.0,M11.1.0'),
    new Preset(tr('cfg_tz_us_west'), 'PST8PDT,M3.2.0,M11.1.0'),
    new Preset(tr('cfg_tz_uk'), 'GMT0BST,M3.5.0/1,M10.5.0'),
    new Preset(tr('cfg_tz_cet'), 'CET-1CEST,M3.5.0,M10.5.0/3'),
    new Preset(tr('cfg_tz_au_east'), 'AEST-10AEDT,M10.1.0,M4.1.0/3')
  ];

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg);
  }

  aboutToAppear(): void {
    const p = Ui.params(this.getUIContext()) as IpParam;
    if (p !== undefined && p.ip !== undefined) {
      this.ip = p.ip;
      if (p.tab !== undefined && p.tab >= TAB_FACES && p.tab <= TAB_MAINTAIN) {
        this.tab = p.tab;
      }
    }
    this.reload();
  }

  onPageShow(): void {
    // 从自定义表盘页返回时，当前表盘可能已经变了
    if (!this.shownOnce) {
      this.shownOnce = true;
      return;
    }
    if (this.loading) {
      return;
    }
    if (this.error.length === 0) {
      this.syncFromDevice();
    } else {
      this.retryQuietly();
    }
  }

  /** 连不上时钟：表盘标签照常显示（预览可看、自定义表盘可用），切换和设置置灰；配置、维护标签显示重试 */
  private offline(): boolean {
    return this.error.length > 0;
  }

  /** 不显示加载圈地再连一次，连上了就恢复正常界面 */
  private async retryQuietly(): Promise<void> {
    try {
      const c: ClockConfig = await ClockService.fetchConfig(this.ip);
      this.cfg = c.copy();
      this.orig = c.copy();
      this.error = '';
      this.rememberVersion(c);
      this.refreshSlot(c.version);
    } catch (e) {
      // 还是连不上，保持离线界面
    }
  }

  /** 读回 28 号槽位的表盘做缩略图；连不上时保留原来的 */
  private async refreshSlot(version: string): Promise<void> {
    if (this.slotReading) {
      this.slotAgain = true;
      return;
    }
    this.slotReading = true;
    try {
      const s: SlotFace = await SlotFace.read(this.ip, version);
      if (s.code === 'failed') {
        s.release();
        return;
      }
      this.setSlot(s.pixelMap !== null ? s : null);
    } finally {
      this.slotReading = false;
      if (this.slotAgain) {
        this.slotAgain = false;
        this.refreshSlot(this.orig.version);
      }
    }
  }

  /** 换缩略图：界面先换成新图，旧图过一会儿再释放，免得界面还没重画就用到已释放的图 */
  private setSlot(s: SlotFace | null): void {
    const old: SlotFace | null = this.slot;
    this.slot = s;
    this.slotMap = s !== null && s.pixelMap !== null ? s.pixelMap : undefined;
    this.slotRev++;
    if (old !== null && old !== s) {
      setTimeout(() => {
        old.release();
      }, 1000);
    }
  }

  /** 时钟里保存的 28 号表盘缩略图；直接读状态变量 slotMap，换了图会重画 */
  @Builder
  slotImage(size: number, fill: boolean) {
    Image(this.slotMap as image.PixelMap)
      .width(fill ? '100%' : size)
      .aspectRatio(1)
      .objectFit(ImageFit.Fill)
      .interpolation(ImageInterpolation.None)
      .borderRadius(12)
      .backgroundColor('#000000')
  }

  /** 表盘列表里的封面；28 号有时钟里保存的表盘时显示它。id 按值传入，只能用在编号不变的地方 */
  @Builder
  faceImage(id: number, size: number, fill: boolean) {
    if (id === CUSTOM_FACE_ID && this.slotMap !== undefined) {
      this.slotImage(size, fill)
    } else {
      FaceCover({ faceId: id, coverSize: size, fill: fill })
    }
  }

  /**
   * 「当前表盘」卡片的封面：在这里直接读 orig.clockFace。
   * 不能写成 faceImage(this.orig.clockFace, …)：@Builder 按值传参，切换表盘后编号变了，封面还停在旧表盘。
   */
  @Builder
  currentFaceImage() {
    if (this.orig.clockFace === CUSTOM_FACE_ID && this.slotMap !== undefined) {
      this.slotImage(80, false)
    } else {
      FaceCover({ faceId: this.orig.clockFace, coverSize: 80 })
    }
  }

  private isCurrent(id: number): boolean {
    return !this.offline() && this.orig.clockFace === id;
  }

  onPageHide(): void {
    // 切到自定义表盘页、退到后台时，把还没写入的改动写掉
    this.flushNow();
  }

  aboutToDisappear(): void {
    this.flushNow();
    if (this.hintTimer >= 0) {
      clearTimeout(this.hintTimer);
    }
    this.slotMap = undefined;
    if (this.slot !== null) {
      this.slot.release();
      this.slot = null;
    }
  }

  onBackPress(): boolean {
    this.flushNow();
    return false;
  }

  private goBack(): void {
    this.flushNow();
    Ui.back(this.getUIContext());
  }

  private async reload(): Promise<void> {
    this.loading = true;
    this.error = '';
    try {
      const c: ClockConfig = await ClockService.fetchConfig(this.ip);
      this.cfg = c.copy();
      this.orig = c.copy();
      this.rememberVersion(c);
      this.refreshSlot(c.version);
    } catch (e) {
      this.error = ClockService.errorText(e as BusinessError);
    } finally {
      this.loading = false;
    }
  }

  private hasPending(): boolean {
    return ConfigDiff.build(this.orig, this.cfg).length > 0;
  }

  /** 静默回读：没有待写入的改动就整体替换，否则只同步表盘相关和只读字段，保留用户正在改的内容 */
  private async syncFromDevice(): Promise<void> {
    try {
      const c: ClockConfig = await ClockService.fetchConfig(this.ip);
      // 从自定义表盘页回来时，28 号表盘可能换过
      this.refreshSlot(c.version);
      if (!this.hasPending() && !this.saving) {
        this.cfg = c.copy();
        this.orig = c.copy();
        return;
      }
      const o: ClockConfig = this.orig.copy();
      const n: ClockConfig = this.cfg.copy();
      const targets: ClockConfig[] = [o, n];
      for (let i = 0; i < targets.length; i++) {
        targets[i].clockFace = c.clockFace;
        targets[i].faceControl = c.faceControl;
        targets[i].autoChange = c.autoChange;
        targets[i].autoInterval = c.autoInterval;
        targets[i].wifiSsid = c.wifiSsid;
        targets[i].version = c.version;
        targets[i].totalYear = c.totalYear;
        targets[i].totalMonth = c.totalMonth;
        targets[i].totalDay = c.totalDay;
      }
      this.orig = o;
      this.cfg = n;
    } catch (e) {
      // 静默失败，保存时会再报错
    }
  }

  private async rememberVersion(c: ClockConfig): Promise<void> {
    LiveDisplay.remember(this.ip, c.version);
    try {
      const ctx = Ui.abilityContext(this.getUIContext());
      const list: SavedDevice[] = await DeviceStore.list(ctx);
      for (let i = 0; i < list.length; i++) {
        if (list[i].ip === this.ip && (list[i].version !== c.version || list[i].ssid !== c.wifiSsid)) {
          list[i].version = c.version;
          list[i].ssid = c.wifiSsid;
          await DeviceStore.upsert(ctx, list[i]);
        }
      }
    } catch (e) {
      // 忽略
    }
  }

  /**
   * 改一项配置：界面立即更新，稍后写入时钟。delay 为 ON_COMMIT 时不自动写入（文本框，失焦或回车再写）。
   */
  private edit(fn: (c: ClockConfig) => void, delay: number = APPLY_DELAY): void {
    const c: ClockConfig = this.cfg.copy();
    fn(c);
    this.cfg = c;
    if (this.flushTimer >= 0) {
      clearTimeout(this.flushTimer);
      this.flushTimer = -1;
    }
    if (delay >= 0) {
      this.flushTimer = setTimeout(() => {
        this.flushTimer = -1;
        this.flush();
      }, delay);
    }
  }

  /** 立即写入还没写的改动（离开页面、滑块松手、文本框失焦时） */
  private flushNow(): void {
    if (this.flushTimer >= 0) {
      clearTimeout(this.flushTimer);
      this.flushTimer = -1;
    }
    if (this.hasPending()) {
      this.flush();
    }
  }

  private showHint(text: string, ms: number): void {
    if (this.hintTimer >= 0) {
      clearTimeout(this.hintTimer);
      this.hintTimer = -1;
    }
    this.syncHint = text;
    if (ms > 0) {
      this.hintTimer = setTimeout(() => {
        this.hintTimer = -1;
        this.syncHint = '';
      }, ms);
    }
  }

  /** 把 cfg 和 orig 的差异写入时钟，再回读确认实际生效的值 */
  private async flush(): Promise<void> {
    if (this.saving || this.faceBusy) {
      this.flushAgain = true;
      return;
    }
    const fields: SetField[] = ConfigDiff.build(this.orig, this.cfg);
    if (fields.length === 0) {
      return;
    }
    const invalid: string = this.cfg.validate();
    if (invalid.length > 0) {
      // 不合法的值不写入，改对后再写
      this.toast(tr('cfg_invalid_not_written', String(invalid)));
      return;
    }
    this.saving = true;
    this.showHint(tr('cfg_writing'), 0);
    const sent: ClockConfig = this.cfg.copy();
    try {
      await ClockService.apply(this.ip, fields);
      // 固件不做严格校验，必须回读确认实际生效的值
      const c: ClockConfig = await ClockService.fetchConfig(this.ip);
      const corrected: boolean = ConfigDiff.build(c, sent).length > 0;
      if (ConfigDiff.build(sent, this.cfg).length === 0) {
        // 写入期间没有新改动，界面以读回的为准
        this.cfg = c.copy();
      }
      this.orig = c.copy();
      if (corrected) {
        this.showHint('', 0);
        this.toast(tr('cfg_corrected'));
      } else {
        this.showHint(tr('cfg_applied'), 1500);
      }
    } catch (e) {
      // 没写进去：界面改回时钟上的值
      this.cfg = this.orig.copy();
      this.showHint('', 0);
      this.toast((e as Error).message.length > 0 ? tr('cfg_write_failed_msg', String((e as Error).message)) : tr('cfg_write_failed'));
    } finally {
      this.saving = false;
      if (this.flushAgain) {
        this.flushAgain = false;
        this.flush();
      }
    }
  }

  // ---- 表盘页：点了立即写入时钟 ----

  /**
   * 立即写入一项：先更新界面，失败再改回去。cfg 和 orig 一起改，不会和配置页排队中的改动混在一起。
   */
  private async applyNow(field: SetField, update: (c: ClockConfig) => void, revert: (c: ClockConfig) => void,
    okMsg: string): Promise<void> {
    if (this.faceBusy || this.saving) {
      return;
    }
    this.faceBusy = true;
    this.patchBoth(update);
    try {
      await ClockService.apply(this.ip, [field]);
      if (okMsg.length > 0) {
        Ui.toast(this.getUIContext(), okMsg, 1500);
      }
    } catch (e) {
      this.patchBoth(revert);
      this.toast(tr('cfg_write_failed'));
    } finally {
      this.faceBusy = false;
      if (this.flushAgain) {
        this.flushAgain = false;
        this.flush();
      }
    }
  }

  private patchBoth(fn: (c: ClockConfig) => void): void {
    const c: ClockConfig = this.cfg.copy();
    fn(c);
    this.cfg = c;
    const o: ClockConfig = this.orig.copy();
    fn(o);
    this.orig = o;
  }

  private switchFace(id: number): void {
    const prev: number = this.orig.clockFace;
    if (id === prev) {
      return;
    }
    this.applyNow(new SetField('clockFace', `${id}`), (c: ClockConfig) => {
      c.clockFace = id;
    }, (c: ClockConfig) => {
      c.clockFace = prev;
    }, tr('cfg_switched_to', String(faceTitle(id))));
  }

  private setAutoChange(i: number): void {
    const prev: number = this.orig.autoChange;
    if (i === prev) {
      return;
    }
    this.applyNow(new SetField('autoChange', `${i}`), (c: ClockConfig) => {
      c.autoChange = i;
    }, (c: ClockConfig) => {
      c.autoChange = prev;
    }, i === 0 ? tr('cfg_auto_off_done') : (i === 1 ? tr('cfg_auto_order_done') : tr('cfg_auto_random_done')));
  }

  private setAutoInterval(v: number, label: string): void {
    const prev: number = this.orig.autoInterval;
    if (v === prev) {
      return;
    }
    this.applyNow(new SetField('autoInterval', `${v}`), (c: ClockConfig) => {
      c.autoInterval = v;
    }, (c: ClockConfig) => {
      c.autoInterval = prev;
    }, v === 0 ? tr('cfg_interval_done_midnight') : tr('cfg_interval_done', label));
  }

  private faceOn(idx: number): boolean {
    const mask: string = this.orig.faceControl;
    return idx < mask.length ? mask.charAt(idx) === '1' : true;
  }

  private enabledCount(): number {
    let n: number = 0;
    for (let i = 0; i < FACES.length; i++) {
      if (this.faceOn(i)) {
        n++;
      }
    }
    return n;
  }

  private toggleFace(idx: number): void {
    const prev: string = this.orig.faceControl;
    const flags: boolean[] = [];
    for (let i = 0; i < FACES.length; i++) {
      flags.push(i === idx ? !this.faceOn(i) : this.faceOn(i));
    }
    let count: number = 0;
    for (let i = 0; i < flags.length; i++) {
      if (flags[i]) {
        count++;
      }
    }
    if (count < MIN_ENABLED) {
      this.toast(tr('cfg_min_enabled', String(MIN_ENABLED)));
      return;
    }
    const next: string = ClockConfig.maskFrom(flags);
    this.applyNow(new SetField('faceControl', next), (c: ClockConfig) => {
      c.faceControl = next;
    }, (c: ClockConfig) => {
      c.faceControl = prev;
    }, '');
  }

  private onFaceGridWidth(w: number): void {
    const n: number = Math.max(3, Math.min(8, Math.floor((w + 10) / 120)));
    const cols: string[] = [];
    for (let i = 0; i < n; i++) {
      cols.push('1fr');
    }
    const s: string = cols.join(' ');
    if (s !== this.faceColumns) {
      this.faceColumns = s;
    }
  }

  private async readAdc(): Promise<void> {
    if (this.readingAdc) {
      return;
    }
    this.readingAdc = true;
    try {
      this.adc = await ClockService.readAdc(this.ip, this.cfg.ldrPin);
    } catch (e) {
      this.toast(tr('cfg_read_failed'));
    } finally {
      this.readingAdc = false;
    }
  }

  private async doRestart(): Promise<void> {
    try {
      await ClockService.restart(this.ip);
      this.toast(tr('cfg_restarted'));
    } catch (e) {
      this.toast(tr('cfg_no_response_restarting'));
    }
  }

  private async doErase(): Promise<void> {
    try {
      await ClockService.erase(this.ip);
      this.toast(tr('cfg_wifi_cleared'));
    } catch (e) {
      this.toast(tr('cfg_no_response_restarting'));
    }
    Ui.back(this.getUIContext());
  }

  private two(n: number): string {
    return n < 10 ? '0' + n : `${n}`;
  }

  private currentOffset(): number {
    const v: number | null = ClockConfig.parseOffset(this.cfg.sqtext);
    return v === null ? 480 : v;
  }

  /** 固定偏移：sqtext 与 posix 一起改，三项一起提交（ConfigDiff 会整组发送） */
  private applyOffset(totalMinutes: number): void {
    const v: number = Math.max(ClockConfig.MIN_OFFSET, Math.min(ClockConfig.MAX_OFFSET, totalMinutes));
    this.edit((c: ClockConfig) => {
      c.timemode = 0;
      c.sqtext = ClockConfig.formatOffset(v);
      c.posix = ClockConfig.posixForOffset(v);
    }, STEP_DELAY);
  }

  private setTimemode(i: number): void {
    if (i === 0) {
      // 切回固定偏移时，按显示的偏移重新生成 posix，否则时钟仍按旧的夏令时规则走
      this.applyOffset(this.currentOffset());
      return;
    }
    this.edit((c: ClockConfig) => {
      c.timemode = 1;
    });
  }

  /** 两列（时、分）的选择器。TimePickerDialog 的标题固定显示日期，这里用不上 */
  private pickTime(start: boolean): void {
    const h: number = Math.min(Math.max(start ? this.cfg.nightStarth : this.cfg.nightEndh, 0), 23);
    const m: number = Math.min(Math.max(start ? this.cfg.nightStartm : this.cfg.nightEndm, 0), 59);
    const hours: string[] = [];
    for (let i = 0; i < 24; i++) {
      hours.push(this.two(i));
    }
    const minutes: string[] = [];
    for (let i = 0; i < 60; i++) {
      minutes.push(this.two(i));
    }
    this.getUIContext().showTextPickerDialog({
      range: [hours, minutes],
      selected: [h, m],
      canLoop: true,
      onAccept: (v: TextPickerResult) => {
        if (!Array.isArray(v.index)) {
          return;
        }
        const idx: number[] = v.index as number[];
        if (idx.length < 2) {
          return;
        }
        this.edit((c: ClockConfig) => {
          if (start) {
            c.nightStarth = idx[0];
            c.nightStartm = idx[1];
          } else {
            c.nightEndh = idx[0];
            c.nightEndm = idx[1];
          }
        });
      }
    });
  }

  private isPresetColor(): boolean {
    const cur: string = ClockConfig.rgb565ToHex(this.cfg.superColor);
    for (let i = 0; i < this.colors.length; i++) {
      if (ClockConfig.rgb565ToHex(ClockConfig.hexToRgb565(this.colors[i].value)) === cur) {
        return true;
      }
    }
    return false;
  }

  private nightRangeText(): string {
    return `${this.two(this.cfg.nightStarth)}:${this.two(this.cfg.nightStartm)} – ` +
      `${this.two(this.cfg.nightEndh)}:${this.two(this.cfg.nightEndm)}`;
  }

  private nightHint(): string {
    if (this.cfg.brightMethod === 0) {
      return tr('cfg_night_when_dark', String(this.cfg.autoBrightMin));
    }
    if (this.cfg.brightMethod === 1) {
      return tr('cfg_night_when_hours', String(this.nightRangeText()));
    }
    return tr('cfg_night_fixed_na');
  }

  private brightLabel(): string {
    if (this.cfg.brightMethod === 0) {
      return tr('cfg_max_brightness');
    }
    return this.cfg.brightMethod === 1 ? tr('cfg_day_brightness') : tr('cfg_brightness');
  }

  private brightHint(): string {
    if (this.cfg.brightMethod === 0) {
      return tr('cfg_max_brightness_hint');
    }
    return this.cfg.brightMethod === 1 ? tr('cfg_day_brightness_hint') : tr('cfg_brightness_hint');
  }

  @Builder
  overview() {
    Card() {
      Column({ space: 2 }) {
        Row({ space: 8 }) {
          Dot({ color: T.green, dotSize: 7 })
          Text(this.ip)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(T.text)
            .fontFamily('HarmonyOS Sans Mono')
          Blank()
          Text(this.orig.brightMethodText())
            .fontSize(11)
            .fontColor(T.accent)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(T.accentSoft)
            .borderRadius(6)
        }
        .width('100%')

        InfoRow({ label: tr('cfg_fw_version'), value: `v${this.orig.version}` })
        InfoRow({ label: tr('cfg_wifi_connected'), value: this.orig.wifiSsid.length > 0 ? this.orig.wifiSsid : '-' })
        InfoRow({ label: tr('cfg_uptime'), value: this.orig.runtimeText() })
        InfoRow({ label: tr('cfg_current_face'), value: faceTitle(this.orig.clockFace) })
      }
      .width('100%')
    }
  }

  @Builder
  brightnessSection() {
    Card({ title: tr('cfg_brightness') }) {
      Column({ space: 6 }) {
        Segmented({
          options: [tr('cfg_mode_ambient'), tr('cfg_mode_schedule'), tr('cfg_mode_fixed')],
          selected: this.cfg.brightMethod,
          onSelect: (i: number) => {
            this.edit((c: ClockConfig) => {
              c.brightMethod = i;
            });
          }
        })

        SliderRow({
          label: this.brightLabel(),
          value: this.cfg.displayBright,
          min: 0,
          max: 255,
          hint: this.brightHint(),
          onSlide: (v: number) => {
            this.edit((c: ClockConfig) => {
              c.displayBright = Math.round(v);
            }, ON_COMMIT);
          },
          onSlideEnd: () => {
            this.flushNow();
          }
        })

        if (this.cfg.brightMethod === 0) {
          SliderRow({
            label: tr('cfg_night_threshold'),
            value: this.cfg.autoBrightMin,
            min: 1,
            max: 300,
            hint: tr('cfg_night_threshold_hint'),
            onSlide: (v: number) => {
              this.edit((c: ClockConfig) => {
                c.autoBrightMin = Math.round(v);
              }, ON_COMMIT);
            },
            onSlideEnd: () => {
              this.flushNow();
            }
          })
          SliderRow({
            label: tr('cfg_bright_threshold'),
            value: this.cfg.autoBrightMax,
            min: 800,
            max: 4095,
            step: 10,
            hint: tr('cfg_bright_threshold_hint'),
            onSlide: (v: number) => {
              this.edit((c: ClockConfig) => {
                c.autoBrightMax = Math.round(v);
              }, ON_COMMIT);
            },
            onSlideEnd: () => {
              this.flushNow();
            }
          })
          Row({ space: 10 }) {
            Text(this.adc >= 0 ? tr('cfg_adc_now', String(this.adc)) : tr('cfg_adc_prompt'))
              .fontSize(12)
              .fontColor(this.adc >= 0 ? T.accent : T.sub)
              .layoutWeight(1)
            Text(this.readingAdc ? tr('cfg_reading') : tr('cfg_read'))
              .fontSize(13)
              .fontColor(T.text)
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .backgroundColor(T.cardHi)
              .borderRadius(10)
              .onClick(() => {
                this.readAdc();
              })
          }
          .width('100%')
          .padding({ top: 4 })
        }

        if (this.cfg.brightMethod === 1) {
          SliderRow({
            label: tr('cfg_night_level'),
            value: this.cfg.nightLevel,
            min: 1,
            max: 5,
            hint: tr('cfg_night_level_hint'),
            onSlide: (v: number) => {
              this.edit((c: ClockConfig) => {
                c.nightLevel = Math.round(v);
              }, ON_COMMIT);
            },
            onSlideEnd: () => {
              this.flushNow();
            }
          })
          this.timeRangeRow()
        }
      }
      .width('100%')
    }
  }

  /** 直接读 this.cfg，不用按值传参（@Builder 按值传参不会随状态刷新） */
  @Builder
  timeBox(start: boolean) {
    Text(start ? `${this.two(this.cfg.nightStarth)}:${this.two(this.cfg.nightStartm)}` :
      `${this.two(this.cfg.nightEndh)}:${this.two(this.cfg.nightEndm)}`)
      .fontSize(16)
      .fontColor(T.text)
      .fontFamily('HarmonyOS Sans Mono')
      .textAlign(TextAlign.Center)
      .width(84)
      .height(40)
      .backgroundColor(T.bgSoft)
      .borderRadius(10)
      .onClick(() => {
        this.pickTime(start);
      })
  }

  @Builder
  timeRangeRow() {
    Column({ space: 8 }) {
      Text(tr('cfg_night_hours')).fontSize(14).fontColor(T.text)
      Row({ space: 10 }) {
        this.timeBox(true)
        Text(tr('cfg_to')).fontSize(13).fontColor(T.sub)
        this.timeBox(false)
      }
      Text(tr('cfg_night_hours_hint')).fontSize(11).fontColor(T.dim)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 6 })
  }

  @Builder
  nightSection() {
    Card({ title: tr('cfg_night_mode') }) {
      Column({ space: 8 }) {
        Segmented({
          options: [tr('cfg_night_mode_none'), tr('cfg_night_off'), tr('cfg_night_big')],
          selected: this.cfg.nightMode,
          usable: this.cfg.brightMethod !== 2,
          onSelect: (i: number) => {
            this.edit((c: ClockConfig) => {
              c.nightMode = i;
            });
          }
        })

        Text(this.nightHint())
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)

        if (this.cfg.nightMode === 2 && this.cfg.brightMethod !== 2) {
          Text(tr('cfg_big_clock_color')).fontSize(13).fontColor(T.text).padding({ top: 6 })
          Row({ space: 12 }) {
            ForEach(this.colors, (c: Preset) => {
              Stack() {
                Column()
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor(c.value)
                if (ClockConfig.rgb565ToHex(this.cfg.superColor) === ClockConfig.rgb565ToHex(ClockConfig.hexToRgb565(c.value))) {
                  Text('✓').fontSize(15).fontColor('#000000')
                }
              }
              .accessibilityText(c.name)
              .onClick(() => {
                this.edit((cfg: ClockConfig) => {
                  cfg.superColor = ClockConfig.hexToRgb565(c.value);
                });
              })
            }, (c: Preset) => c.value)
            if (!this.isPresetColor()) {
              // 时钟上设的是预设以外的颜色（例如在网页端填的 RGB565 值）
              Stack() {
                Column()
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor(ClockConfig.rgb565ToHex(this.cfg.superColor))
                  .border({ width: 1, color: T.line })
                Text('✓').fontSize(15).fontColor(T.text)
              }
              .accessibilityText(tr('cfg_current_color'))
            }
          }
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  timeSection() {
    Card({ title: tr('cfg_time') }) {
      Column({ space: 6 }) {
        ToggleRow({
          label: tr('cfg_24h'),
          desc: tr('cfg_24h_desc'),
          checked: this.cfg.use24hFormat === 1,
          onToggle: (v: boolean) => {
            this.edit((c: ClockConfig) => {
              c.use24hFormat = v ? 1 : 0;
            });
          }
        })

        Text(tr('cfg_ntp')).fontSize(14).fontColor(T.text).padding({ top: 6 })
        TextInput({ text: this.cfg.ntpServer, placeholder: 'ntp2.aliyun.com' })
          .type(InputType.URL)
          .height(44)
          .fontColor(T.text)
          .placeholderColor(T.dim)
          .backgroundColor(T.bgSoft)
          .borderRadius(12)
          .onChange((v: string) => {
            this.edit((c: ClockConfig) => {
              c.ntpServer = v.trim();
            }, ON_COMMIT);
          })
          .onSubmit(() => {
            this.flushNow();
          })
          .onEditChange((editing: boolean) => {
            if (!editing) {
              this.flushNow();
            }
          })

        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.ntpPresets, (p: Preset) => {
            Chip({
              label: p.name,
              selected: this.cfg.ntpServer === p.value,
              onTap: () => {
                this.edit((c: ClockConfig) => {
                  c.ntpServer = p.value;
                });
              }
            })
          }, (p: Preset) => p.value)
        }
        .padding({ top: 4 })

        Text(tr('cfg_ntp_pool_warning'))
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)

        ToggleRow({
          label: tr('cfg_ntp_reboot'),
          desc: tr('cfg_ntp_reboot_desc'),
          checked: this.cfg.ntpFailRestart === 1,
          onToggle: (v: boolean) => {
            this.edit((c: ClockConfig) => {
              c.ntpFailRestart = v ? 1 : 0;
            });
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  stepButton(label: string, onTap: () => void) {
    Text(label)
      .fontSize(20)
      .fontColor(T.text)
      .width(44)
      .height(40)
      .textAlign(TextAlign.Center)
      .backgroundColor(T.cardHi)
      .borderRadius(10)
      .onClick(onTap)
  }

  @Builder
  timezoneSection() {
    Card({ title: tr('cfg_timezone') }) {
      Column({ space: 8 }) {
        Segmented({
          options: [tr('cfg_tz_fixed'), tr('cfg_tz_dst')],
          selected: this.cfg.timemode,
          onSelect: (i: number) => {
            this.setTimemode(i);
          }
        })

        if (this.cfg.timemode === 0) {
          Row({ space: 8 }) {
            Text(`UTC${ClockConfig.formatOffset(this.currentOffset())}`)
              .fontSize(22)
              .fontColor(T.accent)
              .fontFamily('HarmonyOS Sans Mono')
              .layoutWeight(1)
            this.stepButton('−', () => {
              this.applyOffset(this.currentOffset() - 60);
            })
            this.stepButton('+', () => {
              this.applyOffset(this.currentOffset() + 60);
            })
          }
          .width('100%')
          .padding({ top: 4 })

          Flex({ wrap: FlexWrap.Wrap }) {
            Chip({
              label: tr('cfg_tz_beijing'),
              selected: this.currentOffset() === 480,
              onTap: () => {
                this.applyOffset(480);
              }
            })
            ForEach(this.halfHourZones, (s: string) => {
              Chip({
                label: s,
                selected: this.cfg.sqtext === s,
                onTap: () => {
                  const v: number | null = ClockConfig.parseOffset(s);
                  if (v !== null) {
                    this.applyOffset(v);
                  }
                }
              })
            }, (s: string) => s)
          }

          Text(tr('cfg_tz_china_hint'))
            .fontSize(11)
            .fontColor(T.dim)
        } else {
          Text(tr('cfg_posix')).fontSize(14).fontColor(T.text).padding({ top: 6 })
          TextInput({ text: this.cfg.posix, placeholder: 'EST5EDT,M3.2.0,M11.1.0' })
            .type(InputType.URL)
            .height(44)
            .fontColor(T.text)
            .placeholderColor(T.dim)
            .backgroundColor(T.bgSoft)
            .borderRadius(12)
            .onChange((v: string) => {
              this.edit((c: ClockConfig) => {
                c.posix = v.trim();
              }, ON_COMMIT);
            })
            .onSubmit(() => {
              this.flushNow();
            })
            .onEditChange((editing: boolean) => {
              if (!editing) {
                this.flushNow();
              }
            })
          Text(ClockConfig.isValidPosix(this.cfg.posix) ? tr('cfg_format_ok') : tr('cfg_format_bad'))
            .fontSize(11)
            .fontColor(ClockConfig.isValidPosix(this.cfg.posix) ? T.green : T.red)
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.posixPresets, (p: Preset) => {
              Chip({
                label: p.name,
                selected: this.cfg.posix === p.value,
                onTap: () => {
                  this.edit((c: ClockConfig) => {
                    c.posix = p.value;
                  });
                }
              })
            }, (p: Preset) => p.value)
          }
          .padding({ top: 4 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  currentFaceCard() {
    Card({ title: tr('cfg_current_face'), subtitle: tr('cfg_tap_to_switch') }) {
      Row({ space: 14 }) {
        this.currentFaceImage()
        Column({ space: 5 }) {
          Text(faceTitle(this.orig.clockFace))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(T.text)
          Text(tr('face_number', String(this.orig.clockFace)) + (findFace(this.orig.clockFace) !== undefined ? ' · ' + (findFace(this.orig.clockFace) as FaceInfo).tagText() : ''))
            .fontSize(11)
            .fontColor(T.dim)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
    }
  }

  @Builder
  customFaceEntry() {
    Card() {
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Text(tr('face_custom_title')).fontSize(15).fontColor(T.text)
          Text(tr('cfg_custom_entry_desc')).fontSize(11).fontColor(T.dim)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('›').fontSize(22).fontColor(T.dim)
      }
      .width('100%')
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        Ui.push(this.getUIContext(), 'pages/CustomFacePage', new FaceFileParam(this.ip, ''));
      })
    }
  }

  /** 时钟动画（固件 v4.5 外部显示）：低版本照常列出，写明原因 */
  @Builder
  animationEntry() {
    Card() {
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Text(tr('anim_title')).fontSize(15).fontColor(T.text)
          Text(this.animationBlock().length > 0 ? this.animationBlock() : tr('anim_entry_desc'))
            .fontSize(11)
            .fontColor(T.dim)
            .lineHeight(16)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('›').fontSize(22).fontColor(T.dim)
      }
      .width('100%')
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        Ui.push(this.getUIContext(), 'pages/ClockAnimationPage', new IpParam(this.ip));
      })
    }
  }

  /** 时钟动画用不了的原因（固件太旧）；连不上时不提示，进去再说 */
  private animationBlock(): string {
    if (this.offline() || this.orig.version.length === 0 || LiveDisplay.supports(this.orig.version)) {
      return '';
    }
    return tr('live_need_fw', String(this.orig.version), String(DISPLAY_MIN_VERSION));
  }

  @Builder
  autoChangeCard() {
    Card({ title: tr('cfg_auto_change') }) {
      Column({ space: 10 }) {
        Segmented({
          options: [tr('common_off'), tr('cfg_order'), tr('cfg_random')],
          selected: this.offline() ? -1 : this.orig.autoChange,
          usable: !this.faceBusy && !this.offline(),
          onSelect: (i: number) => {
            this.setAutoChange(i);
          }
        })
        if (this.offline()) {
          Text(tr('cfg_auto_offline')).fontSize(11).fontColor(T.dim)
        } else if (this.orig.autoChange !== 0) {
          Text(tr('cfg_interval')).fontSize(13).fontColor(T.text).padding({ top: 4 })
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(INTERVALS, (v: number, i: number) => {
              Chip({
                label: intervalLabels()[i],
                selected: this.orig.autoInterval === v,
                onTap: () => {
                  this.setAutoInterval(v, intervalLabels()[i]);
                }
              })
            }, (v: number) => `${v}`)
            if (INTERVALS.indexOf(this.orig.autoInterval) < 0) {
              Chip({ label: tr('cfg_minutes', String(this.orig.autoInterval)), selected: true })
            }
          }
          Text(tr(this.wide ? 'cfg_rotation_hint_right' : 'cfg_rotation_hint_below', String(this.enabledCount())))
            .fontSize(11)
            .fontColor(T.dim)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  faceCell(f: FaceInfo) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        this.faceImage(f.id, 72, true)

        if (this.isCurrent(f.id)) {
          Text(tr('cfg_current_badge'))
            .fontSize(9)
            .fontColor(T.onAccent)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(T.accent)
            .borderRadius(4)
            .margin(6)
        } else if (this.faceMode === 1) {
          Text(this.faceOn(f.id - 1) ? '✓' : '')
            .fontSize(11)
            .fontColor(T.onAccent)
            .width(20)
            .height(20)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.faceOn(f.id - 1) ? T.green : '#3A4252')
            .borderRadius(10)
            .margin(6)
        }
      }
      .width('100%')
      .opacity(this.offline() ? 0.55 : (this.faceMode === 1 && !this.faceOn(f.id - 1) ? 0.35 : 1))
      .borderRadius(12)
      .border({
        width: this.isCurrent(f.id) ? 2 : 1,
        color: this.isCurrent(f.id) ? T.accent : T.line
      })

      Text(f.title())
        .fontSize(11)
        .fontColor(this.isCurrent(f.id) ? T.text : T.sub)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      if (this.offline()) {
        this.toast(tr('cfg_switch_offline'));
        return;
      }
      if (this.faceMode === 1) {
        this.toggleFace(f.id - 1);
      } else {
        this.switchFace(f.id);
      }
    })
  }

  @Builder
  faceListSection() {
    Column({ space: 12 }) {
      Segmented({
        options: [tr('cfg_mode_switch'), tr('cfg_mode_rotation')],
        selected: this.offline() ? 0 : this.faceMode,
        usable: !this.offline(),
        onSelect: (i: number) => {
          this.faceMode = i;
        }
      })
      Text(this.offline() ? tr('cfg_faces_offline') :
        (this.faceMode === 0 ? tr('cfg_faces_tap_switch') : tr('cfg_faces_tap_rotation', String(this.enabledCount()), String(MIN_ENABLED))))
        .fontSize(11)
        .fontColor(T.dim)
        .width('100%')
      Grid() {
        ForEach(FACES, (f: FaceInfo) => {
          GridItem() {
            this.faceCell(f)
          }
        }, (f: FaceInfo) => f.id === CUSTOM_FACE_ID ? `${f.id}_${this.slotRev}` : `${f.id}`)
      }
      .columnsTemplate(this.faceColumns)
      .columnsGap(10)
      .rowsGap(14)
      .width('100%')
      .onAreaChange((o: Area, n: Area) => {
        this.onFaceGridWidth(Number(n.width));
      })
    }
    .width('100%')
  }

  @Builder
  hardwareSection() {
    Card({ title: tr('cfg_led') }) {
      Column({ space: 8 }) {
        Text(tr('cfg_orientation')).fontSize(13).fontColor(T.text)
        Segmented({
          options: ['0°', '90°', '180°', '270°'],
          selected: this.cfg.displayRotation,
          onSelect: (i: number) => {
            this.edit((c: ClockConfig) => {
              c.displayRotation = i;
            });
          }
        })
        Text(tr('cfg_color_order')).fontSize(13).fontColor(T.text).padding({ top: 6 })
        Segmented({
          options: ['RGB', 'RBG', 'GBR'],
          selected: this.cfg.specialLed,
          onSelect: (i: number) => {
            this.edit((c: ClockConfig) => {
              c.specialLed = i;
            });
          }
        })
        Text(tr('cfg_color_order_hint'))
          .fontSize(11)
          .fontColor(T.dim)

        ToggleRow({
          label: tr('cfg_phase'),
          desc: tr('cfg_phase_desc'),
          checked: this.cfg.reversePhase === 1,
          onToggle: (v: boolean) => {
            this.edit((c: ClockConfig) => {
              c.reversePhase = v ? 1 : 0;
            });
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  systemSection() {
    Card({ title: tr('cfg_maintenance_card'), subtitle: tr('common_fw_version', String(this.cfg.version)) }) {
      Column({ space: 8 }) {
        GhostButton({ text: tr('cfg_view_changelog'), onTap: () => {
          Ui.openWeb(this.getUIContext(), 'https://topyuan.top/clock/changelog', tr('common_fw_changelog'));
        } })
        GhostButton({ text: tr('cfg_restart_clock'), onTap: () => {
          this.getUIContext().showAlertDialog({
            title: tr('cfg_restart_clock'),
            message: tr('cfg_restart_msg'),
            autoCancel: true,
            primaryButton: {
              value: tr('common_cancel'),
              action: () => {
              }
            },
            secondaryButton: {
              value: tr('cfg_restart'),
              fontColor: T.accent,
              action: () => {
                this.doRestart();
              }
            }
          });
        } })
        GhostButton({ text: tr('cfg_clear_wifi_button'), color: T.red, onTap: () => {
          this.getUIContext().showAlertDialog({
            title: tr('cfg_clear_wifi'),
            message: tr('cfg_clear_wifi_msg'),
            autoCancel: true,
            primaryButton: {
              value: tr('common_cancel'),
              action: () => {
              }
            },
            secondaryButton: {
              value: tr('cfg_clear'),
              fontColor: T.red,
              action: () => {
                this.doErase();
              }
            }
          });
        } })
      }
      .width('100%')
    }
  }

  @Builder
  configTab() {
    if (this.offline()) {
      this.offlineBlock()
    } else {
      this.configScroll()
    }
  }

  @Builder
  configScroll() {
    Scroll() {
      Column({ space: 14 }) {
        if (this.wide) {
          Row({ space: 14 }) {
            Column({ space: 14 }) {
              this.brightnessSection()
              this.nightSection()
            }
            .layoutWeight(1)

            Column({ space: 14 }) {
              this.timeSection()
              this.timezoneSection()
              this.hardwareSection()
            }
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        } else {
          this.brightnessSection()
          this.nightSection()
          this.timeSection()
          this.timezoneSection()
          this.hardwareSection()
        }
        Text(tr('cfg_instant_hint'))
          .fontSize(10)
          .fontColor(T.dim)
          .lineHeight(15)
          .width('100%')
          .padding({ bottom: 28 })
      }
      .width('100%')
      .constraintSize({ maxWidth: this.wide ? T.maxWideW : T.maxW })
      .padding({ left: 16, right: 16, top: 12 })
    }
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
  }

  /** 表盘标签顶部：连不上时钟的提示 + 重试 */
  @Builder
  offlineCard() {
    Card({ title: tr('cfg_offline_title') }) {
      Column({ space: 10 }) {
        Text(this.error).fontSize(12).fontColor(T.sub).lineHeight(18)
        Text(tr('cfg_offline_faces_hint'))
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)
        GhostButton({ text: tr('common_retry'), onTap: () => {
          this.reload();
        } })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  /** 配置、维护标签连不上时钟时的内容 */
  @Builder
  offlineBlock() {
    Column({ space: 14 }) {
      Text(tr('cfg_offline_title')).fontSize(16).fontColor(T.text)
      Text(this.error).fontSize(12).fontColor(T.sub).textAlign(TextAlign.Center)
      Text(tr('cfg_offline_hint'))
        .fontSize(12)
        .fontColor(T.dim)
        .lineHeight(18)
        .textAlign(TextAlign.Center)
      PrimaryButton({ text: tr('common_retry'), onTap: () => {
        this.reload();
      } })
      Text(tr('cfg_offline_web_hint'))
        .fontSize(11)
        .fontColor(T.dim)
        .lineHeight(16)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: 480 })
    .padding(32)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  faceSideColumn() {
    FaceNotice()
    if (this.offline()) {
      this.offlineCard()
    } else {
      this.currentFaceCard()
    }
    this.customFaceEntry()
    this.animationEntry()
    this.autoChangeCard()
  }

  @Builder
  faceFootnote() {
    Text(tr('cfg_faces_footer'))
      .fontSize(10)
      .fontColor(T.dim)
      .lineHeight(15)
      .width('100%')
      .padding({ bottom: 28 })
  }

  @Builder
  faceTab() {
    if (this.wide) {
      // 宽屏：左栏当前表盘和设置固定，右栏表盘列表单独滚动
      Row({ space: 16 }) {
        Scroll() {
          Column({ space: 14 }) {
            this.faceSideColumn()
          }
          .width('100%')
          .padding({ top: 12, bottom: 28 })
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .width(380)
        .height('100%')

        Scroll() {
          Column({ space: 14 }) {
            this.faceListSection()
            this.faceFootnote()
          }
          .width('100%')
          .padding({ top: 12 })
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .layoutWeight(1)
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: T.maxWideW })
      .padding({ left: 16, right: 16 })
    } else {
      Scroll() {
        Column({ space: 14 }) {
          this.faceSideColumn()
          this.faceListSection()
          this.faceFootnote()
        }
        .width('100%')
        .constraintSize({ maxWidth: T.maxW })
        .padding({ left: 16, right: 16, top: 12 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  maintainTab() {
    if (this.offline()) {
      this.offlineBlock()
    } else {
      this.maintainScroll()
    }
  }

  @Builder
  maintainScroll() {
    Scroll() {
      Column({ space: 14 }) {
        if (this.wide) {
          Row({ space: 14 }) {
            Column() {
              this.overview()
            }
            .layoutWeight(1)

            Column() {
              this.systemSection()
            }
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        } else {
          this.overview()
          this.systemSection()
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: this.wide ? T.maxWideW : T.maxW })
      .padding({ left: 16, right: 16, top: 12, bottom: 28 })
    }
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
  }

  @Builder
  tabTitle(label: string, index: number) {
    Column({ space: 6 }) {
      Text(label)
        .fontSize(15)
        .fontWeight(this.tab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.tab === index ? T.text : T.sub)
      Column()
        .width(20)
        .height(3)
        .borderRadius(2)
        .backgroundColor(this.tab === index ? T.accent : Color.Transparent)
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      this.tabsCtl.changeIndex(index);
      this.tab = index;
    })
  }

  /** 标签栏：和下面的内容一样居中，宽屏时不会铺满整行 */
  @Builder
  tabBar() {
    Column() {
      Row() {
        this.tabTitle(tr('cfg_tab_faces'), TAB_FACES)
        this.tabTitle(tr('cfg_tab_settings'), TAB_CONFIG)
        this.tabTitle(tr('cfg_tab_maintenance'), TAB_MAINTAIN)
      }
      .width('100%')
      .height(46)
      .constraintSize({ maxWidth: 560 })
      Divider().color(T.line)
    }
    .width('100%')
  }

  build() {
    Column() {
      AppBar({
        title: tr('cfg_title'),
        // 改动都立即写入时钟，标题栏只显示写入状态
        hint: this.syncHint,
        onBack: () => {
          this.goBack();
        }
      })

      if (this.loading) {
        Column({ space: 12 }) {
          LoadingProgress().width(36).height(36).color(T.accent)
          Text(tr('cfg_loading')).fontSize(13).fontColor(T.sub)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        this.tabBar()
        Tabs({ barPosition: BarPosition.Start, index: this.tab, controller: this.tabsCtl }) {
          TabContent() {
            this.faceTab()
          }

          TabContent() {
            this.configTab()
          }

          TabContent() {
            this.maintainTab()
          }
        }
        .barHeight(0)
        .animationDuration(220)
        .onChange((i: number) => {
          this.tab = i;
        })
        .layoutWeight(1)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(T.bg)
    .onAreaChange((o: Area, n: Area) => {
      const w: boolean = T.isWide(Number(n.width));
      if (w !== this.wide) {
        this.wide = w;
      }
    })
  }
}
