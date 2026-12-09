import { Want } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { T, Card, AppBar, PrimaryButton, GhostButton, InfoRow, Dot } from '../components/UI';
import { Ui } from '../common/Ui';
import { NetBinding } from '../service/NetBinding';
import { ClockHttp, HttpResult } from '../service/ClockHttp';
import { tr } from '../common/I18n';

const AP_URL: string = 'http://192.168.4.1';
const POLL_MS: number = 1500;

/**
 * 配网向导
 *
 * 为什么不能「一键配网」：
 * 鸿蒙把切换/连接 WiFi 的能力收在系统权限里（SET_WIFI_CONFIG 为 system_basic、
 * MANAGE_WIFI_CONNECTION 为 system_core），普通三方应用无法调用。
 * 所以第一步只能引导用户去系统 WLAN 手动连接设备热点，其余步骤自动完成：
 * 识别 SSID → 绑定网络出口(setAppNet) → 探测 192.168.4.1 → 内嵌设备的配网页面。
 *
 * 步骤：0 等待连接热点  1 正在连接时钟  2 在设备页面填写 WiFi  3 完成
 */
@Entry
@Component
struct ProvisionPage {
  @State step: number = 0;
  @State ssid: string = '';
  @State busy: boolean = false;
  @State probeFailed: boolean = false;
  @State webReady: boolean = false;
  @State webError: boolean = false;
  private timerId: number = -1;
  private controller: webview.WebviewController = new webview.WebviewController();

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg);
  }

  onPageShow(): void {
    // 从系统 WLAN 设置回来时立即检查一次
    this.startPolling();
  }

  onPageHide(): void {
    this.stopPolling();
  }

  aboutToDisappear(): void {
    this.stopPolling();
    // 不管从哪条路径离开（含侧滑返回），都要恢复网络出口
    NetBinding.unbind();
  }

  private startPolling(): void {
    this.pollSsid();
    if (this.timerId < 0) {
      this.timerId = setInterval(() => {
        this.pollSsid();
      }, POLL_MS);
    }
  }

  private stopPolling(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private onClockAp(): boolean {
    return this.ssid.indexOf(NetBinding.AP_KEYWORD) >= 0;
  }

  private async pollSsid(): Promise<void> {
    const s: string = await NetBinding.currentSsid();
    if (s === this.ssid) {
      return;
    }
    this.ssid = s;
    if (this.step === 0 && this.onClockAp()) {
      this.connectClock();
    } else if (this.step === 2 && !this.onClockAp()) {
      // 提交 WiFi 后时钟会关掉热点，本机自动连回原来的网络
      this.finish();
    }
  }

  private async connectClock(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.probeFailed = false;
    this.step = 1;
    try {
      await NetBinding.bindWifi('192.168.4.');
      // 刚连上热点时 DHCP 可能还没完成，多试几次
      let ok: boolean = false;
      for (let i = 0; i < 3 && !ok; i++) {
        ok = await this.probeDevice();
      }
      if (ok) {
        this.webReady = false;
        this.webError = false;
        this.step = 2;
      } else {
        this.probeFailed = true;
      }
    } finally {
      this.busy = false;
    }
  }

  private async probeDevice(): Promise<boolean> {
    try {
      const r: HttpResult = await ClockHttp.get(AP_URL, 3000);
      return r.code > 0 && r.code < 500;
    } catch (e) {
      return false;
    }
  }

  private finish(): void {
    this.step = 3;
    NetBinding.unbind();
  }

  private openWlanSettings(): void {
    const ctx = Ui.abilityContext(this.getUIContext());
    const want: Want = {
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'wifi_entry'
    };
    ctx.startAbility(want).catch(() => {
      this.toast(tr('prov_open_wlan_manual'));
    });
  }

  /** 第 idx 步（1~3）是否进行中 / 已完成。在 builder 里直接读 this.step，按值传参不会随状态刷新 */
  private stepActive(idx: number): boolean {
    return idx === 1 ? this.step <= 1 : (idx === 2 ? this.step === 2 : this.step === 3);
  }

  private stepDone(idx: number): boolean {
    return idx === 1 ? this.step > 1 : (idx === 2 ? this.step > 2 : false);
  }

  @Builder
  stepRow(idx: number, title: string, desc: string) {
    Row({ space: 12 }) {
      Stack() {
        Column()
          .width(24)
          .height(24)
          .borderRadius(12)
          .backgroundColor(this.stepDone(idx) ? T.accent : (this.stepActive(idx) ? T.accentSoft : T.bgSoft))
        if (this.stepDone(idx)) {
          Text('✓').fontSize(12).fontColor(T.onAccent)
        } else {
          Text(`${idx}`).fontSize(12).fontColor(this.stepActive(idx) ? T.accent : T.dim)
        }
      }

      Column({ space: 3 }) {
        Text(title)
          .fontSize(14)
          .fontColor(this.stepActive(idx) || this.stepDone(idx) ? T.text : T.dim)
          .fontWeight(this.stepActive(idx) ? FontWeight.Medium : FontWeight.Normal)
        Text(desc)
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  stepOne() {
    Column({ space: 16 }) {
      Card({ title: tr('prov_hotspot_title') }) {
        Column({ space: 10 }) {
          Text(tr('prov_hotspot_desc'))
            .fontSize(13)
            .fontColor(T.sub)
            .lineHeight(20)
          PrimaryButton({ text: tr('prov_open_wlan'), onTap: () => {
            this.openWlanSettings();
          } })
          Text(tr('prov_hotspot_note'))
            .fontSize(11)
            .fontColor(T.dim)
            .lineHeight(16)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      Card({ title: tr('prov_current') }) {
        Column({ space: 6 }) {
          InfoRow({ label: 'WiFi', value: this.ssid.length > 0 ? this.ssid : tr('prov_no_wifi') })
          Row({ space: 6 }) {
            Dot({ color: this.onClockAp() ? T.green : T.dim, dotSize: 6 })
            Text(this.step === 1 && this.busy ? tr('prov_on_ap_connecting') :
              (this.onClockAp() ? tr('prov_on_ap') : tr('prov_waiting_ap')))
              .fontSize(12)
              .fontColor(T.sub)
          }

          if (this.probeFailed) {
            Text(tr('prov_ap_unreachable'))
              .fontSize(12)
              .fontColor(T.red)
              .lineHeight(18)
              .padding({ top: 6 })
            PrimaryButton({ text: tr('common_retry'), loading: this.busy, onTap: () => {
              this.connectClock();
            } })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
  }

  @Builder
  stepTwo() {
    Column({ space: 12 }) {
      Card({ title: tr('prov_wifi_title'), subtitle: this.webError ? tr('prov_load_failed') : (this.webReady ? '' : tr('prov_loading')) }) {
        Column({ space: 10 }) {
          Text(tr('prov_wifi_desc'))
            .fontSize(12)
            .fontColor(T.sub)
            .lineHeight(18)

          Web({ src: AP_URL, controller: this.controller })
            .width('100%')
            .height(460)
            .borderRadius(12)
            .backgroundColor('#FFFFFF')
            .onPageEnd(() => {
              this.webReady = true;
              this.webError = false;
            })
            .onErrorReceive((event) => {
              if (event !== undefined && event.request !== undefined && event.request.isMainFrame()) {
                this.webError = true;
              }
            })

          Row({ space: 10 }) {
            GhostButton({ text: tr('prov_reload'), onTap: () => {
              try {
                this.webError = false;
                this.controller.refresh();
              } catch (e) {
                this.toast(tr('prov_load_failed_hint'));
              }
            } })
              .layoutWeight(1)
            GhostButton({ text: tr('prov_submitted'), onTap: () => {
              this.finish();
            } })
              .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
  }

  @Builder
  stepThree() {
    Column({ space: 12 }) {
      Card({ title: tr('prov_wait_online') }) {
        Column({ space: 10 }) {
          Text(tr('prov_wait_desc'))
            .fontSize(13)
            .fontColor(T.sub)
            .lineHeight(20)
          Text(tr('prov_reprompt_hint'))
            .fontSize(12)
            .fontColor(T.dim)
            .lineHeight(18)
          PrimaryButton({ text: tr('prov_go_home'), onTap: () => {
            Ui.back(this.getUIContext());
          } })
          GhostButton({ text: tr('prov_restart'), onTap: () => {
            this.step = 0;
            this.probeFailed = false;
            this.ssid = '';
            this.pollSsid();
          } })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      AppBar({ title: tr('prov_title'), onBack: () => {
        Ui.back(this.getUIContext());
      } })

      Scroll() {
        Column({ space: 16 }) {
          Column({ space: 14 }) {
            this.stepRow(1, tr('prov_step1'), tr('prov_step1_desc'))
            this.stepRow(2, tr('prov_step2'), tr('prov_step2_desc'))
            this.stepRow(3, tr('prov_step3'), tr('prov_step3_desc'))
          }
          .width('100%')
          .padding(16)
          .backgroundColor(T.card)
          .borderRadius(18)
          .border({ width: 1, color: T.line })

          if (this.step <= 1) {
            this.stepOne()
          } else if (this.step === 2) {
            this.stepTwo()
          } else {
            this.stepThree()
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: T.maxW })
        .padding({ left: 16, right: 16, bottom: 28 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(T.bg)
  }
}
