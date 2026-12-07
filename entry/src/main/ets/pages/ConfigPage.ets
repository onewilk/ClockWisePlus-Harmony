import {
  T, Card, AppBar, InfoRow, ToggleRow, Segmented, SliderRow, PrimaryButton, GhostButton, Dot, Chip
} from '../components/UI';
import { FaceCover, FaceNotice } from '../components/FaceCover';
import { Ui } from '../common/Ui';
import { ClockConfig, SetField } from '../model/ClockConfig';
import { ClockService } from '../service/ClockService';
import { ConfigDiff } from '../service/ConfigDiff';
import { DeviceStore, SavedDevice } from '../service/DeviceStore';
import { FACES, FaceInfo, findFace, faceTitle } from '../model/Faces';
import { IpParam, FaceFileParam, TAB_CONFIG, TAB_FACES, TAB_MAINTAIN } from '../model/Route';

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
const INTERVAL_LABELS: string[] = ['每天 0 点', '30 分钟', '1 小时', '3 小时', '6 小时', '12 小时'];

/** 选项类改动稍等一下再写入，连点时合并成一次 */
const APPLY_DELAY: number = 250;
/** 时区加减按钮：连按时等停下来再写 */
const STEP_DELAY: number = 700;
/** 文本框：不自动写入，失焦或按回车时写 */
const ON_COMMIT: number = -1;

/**
 * 时钟设置，分三个标签，所有改动都立即写入时钟，没有「保存」按钮：
 *   表盘：当前表盘、自定义表盘入口、自动换表盘、全部表盘（切换 / 轮换范围）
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
  private shownOnce: boolean = false;
  private flushTimer: number = -1;
  private hintTimer: number = -1;
  /** 写入过程中又有新改动，写完再写一次 */
  private flushAgain: boolean = false;

  private colors: Preset[] = [
    new Preset('琥珀', '#FFA840'),
    new Preset('正白', '#FFFFFF'),
    new Preset('暖红', '#FF5A4E'),
    new Preset('青绿', '#4ADE80'),
    new Preset('天蓝', '#5AC8FA'),
    new Preset('紫', '#B388FF')
  ];

  private ntpPresets: Preset[] = [
    new Preset('阿里云', 'ntp2.aliyun.com'),
    new Preset('腾讯云', 'time1.cloud.tencent.com'),
    new Preset('微软', 'time.windows.com')
  ];

  private halfHourZones: string[] = ['+5:30', '+5:45', '+9:30', '-3:30'];

  private posixPresets: Preset[] = [
    new Preset('美国东部', 'EST5EDT,M3.2.0,M11.1.0'),
    new Preset('美国西部', 'PST8PDT,M3.2.0,M11.1.0'),
    new Preset('英国', 'GMT0BST,M3.5.0/1,M10.5.0'),
    new Preset('欧洲中部', 'CET-1CEST,M3.5.0,M10.5.0/3'),
    new Preset('澳洲东部', 'AEST-10AEDT,M10.1.0,M4.1.0/3')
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
    if (!this.loading && this.error.length === 0) {
      this.syncFromDevice();
    }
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
    } catch (e) {
      this.error = (e as Error).message;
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
      this.toast(`${invalid}，改对后才会写入时钟`);
      return;
    }
    this.saving = true;
    this.showHint('写入中…', 0);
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
        this.toast('部分取值被时钟修正，已显示实际生效的值');
      } else {
        this.showHint('已生效', 1500);
      }
    } catch (e) {
      // 没写进去：界面改回时钟上的值
      this.cfg = this.orig.copy();
      this.showHint('', 0);
      this.toast((e as Error).message.length > 0 ? `没有写入时钟：${(e as Error).message}` : '没有写入时钟，请检查网络');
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
      this.toast('没有写入时钟，请检查网络');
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
    }, `已切换到「${faceTitle(id)}」`);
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
    }, i === 0 ? '已关闭自动换表盘' : (i === 1 ? '已改为按顺序换表盘' : '已改为随机换表盘'));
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
    }, `已改为${v === 0 ? '每天 0 点' : '每 ' + label}换一次`);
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
      this.toast(`至少保留 ${MIN_ENABLED} 个表盘参与轮换`);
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
    const n: number = Math.max(3, Math.min(6, Math.floor((w + 10) / 120)));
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
      this.toast('读取失败，请检查网络');
    } finally {
      this.readingAdc = false;
    }
  }

  private async doRestart(): Promise<void> {
    try {
      await ClockService.restart(this.ip);
      this.toast('已重启，约 10 秒后恢复');
    } catch (e) {
      this.toast('时钟没有回应，可能已经在重启');
    }
  }

  private async doErase(): Promise<void> {
    try {
      await ClockService.erase(this.ip);
      this.toast('已清除 WiFi，时钟将进入配网模式');
    } catch (e) {
      this.toast('时钟没有回应，可能已经在重启');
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
      return `光照低于夜间阈值（当前 ${this.cfg.autoBrightMin}）时启用，光线恢复后退出。`;
    }
    if (this.cfg.brightMethod === 1) {
      return `在夜间时段 ${this.nightRangeText()} 内启用。`;
    }
    return '固定亮度模式下不生效。';
  }

  private brightLabel(): string {
    if (this.cfg.brightMethod === 0) {
      return '最大亮度';
    }
    return this.cfg.brightMethod === 1 ? '日间亮度' : '亮度';
  }

  private brightHint(): string {
    if (this.cfg.brightMethod === 0) {
      return '光照最强时使用的亮度，0 最暗 · 255 最亮';
    }
    return this.cfg.brightMethod === 1 ? '夜间时段以外的亮度，0 最暗 · 255 最亮' : '0 最暗 · 255 最亮';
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

        InfoRow({ label: '固件版本', value: `v${this.orig.version}` })
        InfoRow({ label: '已连接 WiFi', value: this.orig.wifiSsid.length > 0 ? this.orig.wifiSsid : '-' })
        InfoRow({ label: '运行时长', value: this.orig.runtimeText() })
        InfoRow({ label: '当前表盘', value: faceTitle(this.orig.clockFace) })
      }
      .width('100%')
    }
  }

  @Builder
  brightnessSection() {
    Card({ title: '亮度' }) {
      Column({ space: 6 }) {
        Segmented({
          options: ['环境光', '按时段', '固定值'],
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
            label: '夜间阈值',
            value: this.cfg.autoBrightMin,
            min: 1,
            max: 300,
            hint: '光敏电阻采集值低于它就进入夜间策略，默认 30。夜里进不了夜间模式就调大，白天误进就调小',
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
            label: '明亮阈值',
            value: this.cfg.autoBrightMax,
            min: 800,
            max: 4095,
            step: 10,
            hint: '光照最强时的采集值，默认 2000，决定自动亮度的灵敏度',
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
            Text(this.adc >= 0 ? `当前采集值：${this.adc}` : '读一下现在的光照采集值，方便设阈值')
              .fontSize(12)
              .fontColor(this.adc >= 0 ? T.accent : T.sub)
              .layoutWeight(1)
            Text(this.readingAdc ? '读取中' : '读取')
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
            label: '夜间亮度级别',
            value: this.cfg.nightLevel,
            min: 1,
            max: 5,
            hint: '共 5 档，1 最暗',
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
      Text('夜间时段').fontSize(14).fontColor(T.text)
      Row({ space: 10 }) {
        this.timeBox(true)
        Text('至').fontSize(13).fontColor(T.sub)
        this.timeBox(false)
      }
      Text('点击时间修改，可以跨过 0 点').fontSize(11).fontColor(T.dim)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 6 })
  }

  @Builder
  nightSection() {
    Card({ title: '夜间策略' }) {
      Column({ space: 8 }) {
        Segmented({
          options: ['不处理', '关闭显示', '超大时钟'],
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
          Text('超大时钟颜色').fontSize(13).fontColor(T.text).padding({ top: 6 })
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
              .accessibilityText('当前颜色')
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
    Card({ title: '时间' }) {
      Column({ space: 6 }) {
        ToggleRow({
          label: '24 小时制',
          desc: '关闭则使用 12 小时制',
          checked: this.cfg.use24hFormat === 1,
          onToggle: (v: boolean) => {
            this.edit((c: ClockConfig) => {
              c.use24hFormat = v ? 1 : 0;
            });
          }
        })

        Text('对时服务器（NTP）').fontSize(14).fontColor(T.text).padding({ top: 6 })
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

        Text('不建议用 pool.ntp.org：它偶尔会分到不可用的节点，同步失败时每 5 秒重试一次，动画会一卡一卡的。')
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)

        ToggleRow({
          label: '对时失败自动重启',
          desc: '连续 24 次同步失败（约 24 小时）后重启。临时用手机热点、没有外网时建议关闭',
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
    Card({ title: '时区' }) {
      Column({ space: 8 }) {
        Segmented({
          options: ['固定偏移', '夏令时规则'],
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
              label: '北京时间 +8:00',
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

          Text('中国不实行夏令时，保持 +8:00 即可。')
            .fontSize(11)
            .fontColor(T.dim)
        } else {
          Text('POSIX 时区字符串').fontSize(14).fontColor(T.text).padding({ top: 6 })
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
          Text(ClockConfig.isValidPosix(this.cfg.posix) ? '格式正确' : '格式不正确，改对后才会写入时钟')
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
    Card({ title: '当前表盘', subtitle: '点下方表盘立即切换' }) {
      Row({ space: 14 }) {
        FaceCover({ faceId: this.orig.clockFace, coverSize: 80 })
        Column({ space: 5 }) {
          Text(faceTitle(this.orig.clockFace))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(T.text)
          Text(`编号 ${this.orig.clockFace}${findFace(this.orig.clockFace) !== undefined ? ' · ' + (findFace(this.orig.clockFace) as FaceInfo).tag : ''}`)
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
          Text('自定义表盘').fontSize(15).fontColor(T.text)
          Text('我的表盘 · 用照片制作 · 导入 .cwf 文件').fontSize(11).fontColor(T.dim)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('›').fontSize(22).fontColor(T.dim)
      }
      .width('100%')
      .onClick(() => {
        Ui.push(this.getUIContext(), 'pages/CustomFacePage', new FaceFileParam(this.ip, ''));
      })
    }
  }

  @Builder
  autoChangeCard() {
    Card({ title: '自动换表盘' }) {
      Column({ space: 10 }) {
        Segmented({
          options: ['关闭', '顺序', '随机'],
          selected: this.orig.autoChange,
          usable: !this.faceBusy,
          onSelect: (i: number) => {
            this.setAutoChange(i);
          }
        })
        if (this.orig.autoChange !== 0) {
          Text('更换间隔').fontSize(13).fontColor(T.text).padding({ top: 4 })
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(INTERVALS, (v: number, i: number) => {
              Chip({
                label: INTERVAL_LABELS[i],
                selected: this.orig.autoInterval === v,
                onTap: () => {
                  this.setAutoInterval(v, INTERVAL_LABELS[i]);
                }
              })
            }, (v: number) => `${v}`)
            if (INTERVALS.indexOf(this.orig.autoInterval) < 0) {
              Chip({ label: `${this.orig.autoInterval} 分钟`, selected: true })
            }
          }
          Text(`参与轮换的表盘在下方「轮换范围」里勾选，现在选了 ${this.enabledCount()} 个。`)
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
        FaceCover({ faceId: f.id, fill: true })

        if (this.orig.clockFace === f.id) {
          Text('当前')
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
      .opacity(this.faceMode === 1 && !this.faceOn(f.id - 1) ? 0.35 : 1)
      .borderRadius(12)
      .border({
        width: this.orig.clockFace === f.id ? 2 : 1,
        color: this.orig.clockFace === f.id ? T.accent : T.line
      })

      Text(f.title())
        .fontSize(11)
        .fontColor(this.orig.clockFace === f.id ? T.text : T.sub)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .onClick(() => {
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
        options: ['切换表盘', '轮换范围'],
        selected: this.faceMode,
        onSelect: (i: number) => {
          this.faceMode = i;
        }
      })
      Text(this.faceMode === 0 ? '点表盘立即切换。' : `点表盘勾选是否参与自动换表盘，已选 ${this.enabledCount()} 个，至少保留 ${MIN_ENABLED} 个。`)
        .fontSize(11)
        .fontColor(T.dim)
        .width('100%')
      Grid() {
        ForEach(FACES, (f: FaceInfo) => {
          GridItem() {
            this.faceCell(f)
          }
        }, (f: FaceInfo) => `${f.id}`)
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
    Card({ title: 'LED 屏幕' }) {
      Column({ space: 8 }) {
        Text('摆放方向').fontSize(13).fontColor(T.text)
        Segmented({
          options: ['0°', '90°', '180°', '270°'],
          selected: this.cfg.displayRotation,
          onSelect: (i: number) => {
            this.edit((c: ClockConfig) => {
              c.displayRotation = i;
            });
          }
        })
        Text('颜色通道顺序').fontSize(13).fontColor(T.text).padding({ top: 6 })
        Segmented({
          options: ['RGB', 'RBG', 'GBR'],
          selected: this.cfg.specialLed,
          onSelect: (i: number) => {
            this.edit((c: ClockConfig) => {
              c.specialLed = i;
            });
          }
        })
        Text('颜色显示不对时再改，正常请保持 RGB。')
          .fontSize(11)
          .fontColor(T.dim)

        ToggleRow({
          label: '反转相位',
          desc: '屏幕出现残影或错位时打开',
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
    Card({ title: '设备维护', subtitle: `固件 v${this.cfg.version}` }) {
      Column({ space: 8 }) {
        GhostButton({ text: '查看固件更新日志', onTap: () => {
          Ui.openWeb(this.getUIContext(), 'https://topyuan.top/clock/changelog', '固件更新日志');
        } })
        GhostButton({ text: '重启时钟', onTap: () => {
          this.getUIContext().showAlertDialog({
            title: '重启时钟',
            message: '时钟会立即重启，屏幕会短暂熄灭。',
            autoCancel: true,
            primaryButton: {
              value: '取消',
              action: () => {
              }
            },
            secondaryButton: {
              value: '重启',
              fontColor: T.accent,
              action: () => {
                this.doRestart();
              }
            }
          });
        } })
        GhostButton({ text: '清除 WiFi 并重新配网', color: T.red, onTap: () => {
          this.getUIContext().showAlertDialog({
            title: '清除 WiFi',
            message: '时钟会忘掉现在的 WiFi 并重启，之后发出 -Clock- 热点，需要重新配网才能使用。',
            autoCancel: true,
            primaryButton: {
              value: '取消',
              action: () => {
              }
            },
            secondaryButton: {
              value: '清除',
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
    Scroll() {
      Column({ space: 14 }) {
        this.brightnessSection()
        this.nightSection()
        this.timeSection()
        this.timezoneSection()
        this.hardwareSection()
        Text('改动会立即写入时钟：滑块松手后写入，输入框改完按回车或点别处后写入。写入后会重新读取一遍，时钟修正过的取值以读回的为准。')
          .fontSize(10)
          .fontColor(T.dim)
          .lineHeight(15)
          .padding({ bottom: 28 })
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

  @Builder
  faceTab() {
    Scroll() {
      Column({ space: 14 }) {
        FaceNotice()
        this.currentFaceCard()
        this.customFaceEntry()
        this.autoChangeCard()
        this.faceListSection()
        Text('点了就直接写入时钟。预览图来自 ClockWise Plus 文档站，实际画面以时钟屏幕为准。')
          .fontSize(10)
          .fontColor(T.dim)
          .lineHeight(15)
          .padding({ bottom: 28 })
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

  @Builder
  maintainTab() {
    Scroll() {
      Column({ space: 14 }) {
        this.overview()
        this.systemSection()
      }
      .width('100%')
      .constraintSize({ maxWidth: T.maxW })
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
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Column() {
      AppBar({
        title: '时钟设置',
        // 改动都立即写入时钟，标题栏只显示写入状态
        hint: this.syncHint,
        onBack: () => {
          this.goBack();
        }
      })

      if (this.loading) {
        Column({ space: 12 }) {
          LoadingProgress().width(36).height(36).color(T.accent)
          Text('正在读取时钟设置').fontSize(13).fontColor(T.sub)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.error.length > 0) {
        Column({ space: 14 }) {
          Text('连不上这台时钟').fontSize(16).fontColor(T.text)
          Text(this.error).fontSize(12).fontColor(T.sub).textAlign(TextAlign.Center)
          Text('请确认本机和时钟连的是同一个 WiFi。时钟重启后 IP 可能会变，可以回首页重新查找。')
            .fontSize(12)
            .fontColor(T.dim)
            .lineHeight(18)
            .textAlign(TextAlign.Center)
          PrimaryButton({ text: '重试', onTap: () => {
            this.reload();
          } })
          Text('如果时钟刚更新过固件、App 暂时读不了设置，可以回首页点时钟卡片上的「网页」，用时钟自带的网页设置。')
            .fontSize(11)
            .fontColor(T.dim)
            .lineHeight(16)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .constraintSize({ maxWidth: 480 })
        .padding(32)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Tabs({ barPosition: BarPosition.Start, index: this.tab }) {
          TabContent() {
            this.faceTab()
          }
          .tabBar(this.tabTitle('表盘', TAB_FACES))

          TabContent() {
            this.configTab()
          }
          .tabBar(this.tabTitle('配置', TAB_CONFIG))

          TabContent() {
            this.maintainTab()
          }
          .tabBar(this.tabTitle('维护', TAB_MAINTAIN))
        }
        .barMode(BarMode.Fixed)
        .barHeight(46)
        .barWidth('100%')
        .barBackgroundColor(T.bg)
        .animationDuration(220)
        .divider({ strokeWidth: 1, color: T.line })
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
  }
}
