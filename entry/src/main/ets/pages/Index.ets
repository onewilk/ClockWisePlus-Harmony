import { T, Card, GhostButton, Dot } from '../components/UI';
import { Ui } from '../common/Ui';
import { DiscoveryService, DiscoveredDevice } from '../service/DiscoveryService';
import { DeviceStore, SavedDevice } from '../service/DeviceStore';
import { ClockService } from '../service/ClockService';
import { IpParam, WebParam, FaceFileParam, TAB_FACES } from '../model/Route';
import { INCOMING_CWF_KEY } from '../common/CwfFiles';
import { tr } from '../common/I18n';

/** 保存过的设备 + 在线状态 */
class SavedRow {
  dev: SavedDevice;
  /** 0 检测中 1 在线 2 离线 */
  status: number;
  version: string;

  constructor(dev: SavedDevice, status: number, version: string) {
    this.dev = dev;
    this.status = status;
    this.version = version;
  }

  title(): string {
    if (this.dev.name.length > 0) {
      return this.dev.name;
    }
    return this.dev.chipId.length > 0 ? tr('common_clock_name', this.dev.chipId) : this.dev.ip;
  }

  /** 第二行：标题已经是 IP 时不再重复 */
  subtitle(): string {
    const parts: string[] = [];
    if (this.title() !== this.dev.ip) {
      parts.push(this.dev.ip);
    }
    if (this.dev.ssid.length > 0) {
      parts.push(this.dev.ssid);
    }
    return parts.join('  ·  ');
  }
}

const AUTO_REFRESH_MS: number = 30000;

@Entry
@Component
struct Index {
  @State saved: SavedRow[] = [];
  /** 宽屏（平板横屏、PC）时两栏 */
  @State wide: boolean = false;
  @State devices: DiscoveredDevice[] = [];
  @State loading: boolean = false;
  @State scanning: boolean = false;
  @State scanProgress: number = 0;
  @State manualIp: string = '';
  @State connecting: boolean = false;
  @State message: string = '';
  /** 其他应用分享或打开的 .cwf（EntryAbility 写入） */
  @StorageLink(INCOMING_CWF_KEY) @Watch('onIncoming') incoming: string = '';
  private shownOnce: boolean = false;
  private lastRefreshAt: number = 0;
  private savedLoaded: boolean = false;

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg);
  }

  aboutToAppear(): void {
    this.bootstrap();
  }

  onPageShow(): void {
    // 首次显示由 aboutToAppear 负责；从配置页、配网页返回时刷新状态
    if (!this.shownOnce) {
      this.shownOnce = true;
      return;
    }
    this.loadSaved();
    if (Date.now() - this.lastRefreshAt > AUTO_REFRESH_MS) {
      this.refresh();
    }
  }

  private async bootstrap(): Promise<void> {
    try {
      await DeviceStore.init(Ui.abilityContext(this.getUIContext()));
    } catch (e) {
      // 本地存储失败不影响查找设备
    }
    await this.loadSaved();
    this.savedLoaded = true;
    this.onIncoming();
    this.refresh();
  }

  /** 收到 .cwf：交给自定义表盘页预览，目标时钟用最近使用的那台 */
  onIncoming(): void {
    const v: string = this.incoming;
    if (v.length === 0 || !this.savedLoaded) {
      return;
    }
    this.incoming = '';
    if (v === 'error') {
      this.toast(tr('home_cwf_read_failed'));
      return;
    }
    const ip: string = this.saved.length > 0 ? this.saved[0].dev.ip : '';
    Ui.push(this.getUIContext(), 'pages/CustomFacePage', new FaceFileParam(ip, v));
  }

  private openWeb(r: SavedRow): void {
    Ui.push(this.getUIContext(), 'pages/DeviceWebPage',
      new WebParam(ClockService.webHome(r.dev.ip), tr('home_web_settings_title', String(r.title()))));
  }

  private async loadSaved(): Promise<void> {
    let list: SavedDevice[] = [];
    try {
      list = await DeviceStore.list(Ui.abilityContext(this.getUIContext()));
    } catch (e) {
      list = [];
    }
    const rows: SavedRow[] = [];
    for (let i = 0; i < list.length; i++) {
      rows.push(new SavedRow(list[i], 0, list[i].version));
    }
    this.saved = rows;
    for (let i = 0; i < rows.length; i++) {
      this.probeSaved(rows[i].dev.ip);
    }
  }

  private async probeSaved(ip: string): Promise<void> {
    const version: string = await ClockService.probeVersion(ip, 2500);
    this.setSavedStatus(ip, version.length > 0 ? 1 : 2, version);
  }

  private setSavedStatus(ip: string, status: number, version: string): void {
    const next: SavedRow[] = [];
    for (let i = 0; i < this.saved.length; i++) {
      const r: SavedRow = this.saved[i];
      if (r.dev.ip === ip) {
        next.push(new SavedRow(r.dev, status, version.length > 0 ? version : r.version));
      } else {
        next.push(r);
      }
    }
    this.saved = next;
  }

  private isSaved(d: DiscoveredDevice): boolean {
    for (let i = 0; i < this.saved.length; i++) {
      const s: SavedDevice = this.saved[i].dev;
      if (s.ip === d.localIp || (d.chipId.length > 0 && s.chipId === d.chipId)) {
        return true;
      }
    }
    return false;
  }

  /** 已保存设备的 IP 变了（DHCP 重新分配）：按 chipId 对上后自动更新 */
  private async syncSavedIps(found: DiscoveredDevice[]): Promise<void> {
    let changed: boolean = false;
    for (let i = 0; i < found.length; i++) {
      const d: DiscoveredDevice = found[i];
      if (d.chipId.length === 0 || !d.online) {
        continue;
      }
      for (let k = 0; k < this.saved.length; k++) {
        const s: SavedDevice = this.saved[k].dev;
        if (s.chipId === d.chipId && s.ip !== d.localIp) {
          const n = new SavedDevice();
          n.ip = d.localIp;
          n.chipId = d.chipId;
          n.name = s.name;
          n.version = d.version.length > 0 ? d.version : s.version;
          n.ssid = d.ssid.length > 0 ? d.ssid : s.ssid;
          n.updatedAt = s.updatedAt;
          try {
            await DeviceStore.upsert(Ui.abilityContext(this.getUIContext()), n);
            changed = true;
          } catch (e) {
            // 忽略
          }
        }
      }
    }
    if (changed) {
      await this.loadSaved();
    }
  }

  private async refresh(): Promise<void> {
    if (this.loading || this.scanning) {
      return;
    }
    this.loading = true;
    this.message = '';
    this.lastRefreshAt = Date.now();
    try {
      const list: DiscoveredDevice[] = await DiscoveryService.discover();
      const verified: DiscoveredDevice[] = await DiscoveryService.verify(list);
      await this.syncSavedIps(verified);
      this.devices = verified;
      if (verified.length === 0) {
        this.message = tr('home_cloud_none');
      }
    } catch (e) {
      this.message = (e as Error).message;
    } finally {
      this.loading = false;
    }
  }

  private async scanLan(): Promise<void> {
    if (this.scanning || this.loading) {
      return;
    }
    this.scanning = true;
    this.scanProgress = 0;
    this.message = '';
    try {
      const found: DiscoveredDevice[] = await DiscoveryService.scanSubnet((done: number, list: DiscoveredDevice[]) => {
        this.scanProgress = done;
        this.devices = list.slice(0);
      });
      this.devices = found.slice(0);
      if (found.length === 0) {
        this.message = tr('home_scan_none');
      }
    } catch (e) {
      this.message = (e as Error).message;
    } finally {
      this.scanning = false;
    }
  }

  private async connectManual(): Promise<void> {
    const ip: string = this.manualIp.trim();
    if (ip.length === 0) {
      this.toast(tr('home_ip_empty'));
      return;
    }
    if (!ClockService.isValidHost(ip)) {
      this.toast(tr('home_ip_invalid'));
      return;
    }
    if (this.connecting) {
      return;
    }
    this.connecting = true;
    try {
      const d: DiscoveredDevice = await DiscoveryService.probeIp(ip);
      await this.openDevice(d.localIp, d.chipId, d.version, d.ssid);
    } catch (e) {
      this.toast(tr('home_ip_unreachable'));
    } finally {
      this.connecting = false;
    }
  }

  /** 记录为最近使用的设备，然后进入配置页 */
  private async openDevice(ip: string, chipId: string, version: string, ssid: string): Promise<void> {
    const s = new SavedDevice();
    s.ip = ip;
    s.chipId = chipId;
    s.version = version;
    s.ssid = ssid;
    s.updatedAt = Date.now();
    try {
      await DeviceStore.upsert(Ui.abilityContext(this.getUIContext()), s);
    } catch (e) {
      // 保存失败不影响进入配置页
    }
    // 收起键盘、清掉输入框焦点，否则返回首页时键盘会再弹出来
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (e) {
      // 忽略
    }
    Ui.push(this.getUIContext(), 'pages/ConfigPage', new IpParam(ip));
  }

  private openSaved(r: SavedRow): void {
    this.openDevice(r.dev.ip, r.dev.chipId, r.version, r.dev.ssid);
  }

  private confirmForget(r: SavedRow): void {
    this.getUIContext().showAlertDialog({
      title: tr('home_delete_q'),
      message: tr('home_delete_msg', String(r.title()), String(r.dev.ip)),
      autoCancel: true,
      primaryButton: {
        value: tr('common_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: tr('common_delete'),
        fontColor: T.red,
        action: () => {
          this.forget(r.dev.ip);
        }
      }
    });
  }

  private async forget(ip: string): Promise<void> {
    try {
      await DeviceStore.remove(Ui.abilityContext(this.getUIContext()), ip);
    } catch (e) {
      // 忽略
    }
    await this.loadSaved();
  }

  private openFaces(): void {
    if (this.saved.length === 0) {
      // 还没有时钟：直接进自定义表盘，我的表盘、制作、导入、分享都不需要连时钟
      Ui.push(this.getUIContext(), 'pages/CustomFacePage', new FaceFileParam('', ''));
      return;
    }
    Ui.push(this.getUIContext(), 'pages/ConfigPage', new IpParam(this.saved[0].dev.ip, TAB_FACES));
  }

  private nearby(): DiscoveredDevice[] {
    const out: DiscoveredDevice[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      if (!this.isSaved(this.devices[i])) {
        out.push(this.devices[i]);
      }
    }
    return out;
  }

  private statusText(): string {
    if (this.scanning) {
      return tr('home_scanning_progress', String(this.scanProgress));
    }
    if (this.loading) {
      return tr('home_cloud_searching');
    }
    if (this.devices.length > 0) {
      return tr('home_all_saved');
    }
    return tr('home_none_new');
  }

  @Builder
  hero() {
    Column({ space: 10 }) {
      Row() {
        Column({ space: 6 }) {
          Text(tr('app_title'))
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(T.text)
          Row({ space: 6 }) {
            Dot({ color: T.accent, dotSize: 6 })
            Text(tr('app_subtitle'))
              .fontSize(12)
              .fontColor(T.sub)
          }
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Text('64×64')
          .fontSize(11)
          .fontColor(T.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(T.accentSoft)
          .borderRadius(8)
      }
      .width('100%')

      Text(tr('home_tagline'))
        .fontSize(12)
        .fontColor(T.dim)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 4, top: 8, bottom: 8 })
  }

  @Builder
  quickActions() {
    Row({ space: 10 }) {
      this.quickCard('＋', tr('prov_title'), () => {
        Ui.push(this.getUIContext(), 'pages/ProvisionPage');
      })
      this.quickCard('▦', tr('home_faces'), () => {
        this.openFaces();
      })
    }
    .width('100%')
  }

  @Builder
  quickCard(icon: string, label: string, action: () => void) {
    Column({ space: 8 }) {
      Text(icon)
        .fontSize(20)
        .fontColor(T.accent)
      Text(label)
        .fontSize(13)
        .fontColor(T.text)
    }
    .layoutWeight(1)
    .padding({ top: 16, bottom: 16 })
    .backgroundColor(T.card)
    .borderRadius(16)
    .border({ width: 1, color: T.line })
    .hoverEffect(HoverEffect.Highlight)
    .onClick(action)
  }

  @Builder
  clockBadge() {
    Stack() {
      Column()
        .width(46)
        .height(46)
        .borderRadius(23)
        .backgroundColor(T.accentSoft)
      Text('◷')
        .fontSize(22)
        .fontColor(T.accent)
    }
  }

  @Builder
  savedCard(r: SavedRow) {
    Row({ space: 14 }) {
      this.clockBadge()

      Column({ space: 4 }) {
        Text(r.title())
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(T.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (r.subtitle().length > 0) {
          Text(r.subtitle())
            .fontSize(12)
            .fontColor(T.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        Row({ space: 6 }) {
          Dot({ color: r.status === 1 ? T.green : (r.status === 2 ? T.red : T.dim), dotSize: 6 })
          Text(r.status === 0 ? tr('home_checking') : (r.status === 1 ? tr('home_online') : tr('home_offline')))
            .fontSize(11)
            .fontColor(r.status === 1 ? T.green : (r.status === 2 ? T.red : T.dim))
          if (r.version.length > 0) {
            Text(tr('common_fw_version', String(r.version)))
              .fontSize(11)
              .fontColor(T.dim)
          }
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: 8 }) {
        Text(tr('home_settings'))
          .fontSize(13)
          .fontColor(T.accent)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(8)
          .backgroundColor(T.accentSoft)
        // 时钟固件更新得比 App 快时，用时钟自带的网页兜底
        Text(tr('home_web'))
          .fontSize(12)
          .fontColor(T.sub)
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .borderRadius(8)
          .backgroundColor(T.cardHi)
          .onClick(() => {
            this.openWeb(r);
          })
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(T.bgSoft)
    .borderRadius(14)
    .border({ width: 1, color: T.line })
    .onClick(() => {
      this.openSaved(r);
    })
    .gesture(
      LongPressGesture({ repeat: false })
        .onAction(() => {
          this.confirmForget(r);
        })
    )
  }

  @Builder
  deviceCard(d: DiscoveredDevice) {
    Row({ space: 14 }) {
      this.clockBadge()

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(d.label())
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(T.text)
          Dot({ color: d.online ? T.green : T.dim, dotSize: 6 })
        }
        Text(`${d.localIp}${d.ssid.length > 0 ? '  ·  ' + d.ssid : ''}`)
          .fontSize(12)
          .fontColor(T.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(d.version.length > 0 ? tr('common_fw_version', String(d.version)) : (d.online ? tr('home_online') : tr('home_unreachable')))
          .fontSize(11)
          .fontColor(d.online ? T.green : T.dim)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(tr('home_connect'))
        .fontSize(13)
        .fontColor(T.accent)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(8)
        .backgroundColor(T.accentSoft)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(T.bgSoft)
    .borderRadius(14)
    .border({ width: 1, color: T.line })
    .onClick(() => {
      this.openDevice(d.localIp, d.chipId, d.version, d.ssid);
    })
  }

  @Builder
  manualBox() {
    Row({ space: 10 }) {
      TextInput({ placeholder: tr('home_ip_placeholder'), text: this.manualIp })
        .type(InputType.URL)
        .enterKeyType(EnterKeyType.Go)
        .height(44)
        .layoutWeight(1)
        .backgroundColor(T.bgSoft)
        .fontColor(T.text)
        .placeholderColor(T.dim)
        .borderRadius(12)
        .onChange((v: string) => {
          this.manualIp = v;
        })
        .onSubmit(() => {
          this.connectManual();
        })
      Row({ space: 6 }) {
        if (this.connecting) {
          LoadingProgress().width(16).height(16).color(T.onAccent)
        }
        Text(this.connecting ? tr('home_connecting') : tr('home_connect'))
          .fontSize(14)
          .fontColor(T.onAccent)
      }
      .height(44)
      .padding({ left: 18, right: 18 })
      .backgroundColor(T.accent)
      .borderRadius(12)
      .onClick(() => {
        this.connectManual();
      })
    }
    .width('100%')
  }

  @Builder
  myClocksSection() {
    if (this.saved.length > 0) {
      Card({ title: tr('home_my_clocks'), subtitle: tr('home_my_clocks_sub') }) {
        Column({ space: 10 }) {
          ForEach(this.saved, (r: SavedRow) => {
            this.savedCard(r)
          }, (r: SavedRow) => `${r.dev.ip}-${r.status}-${r.version}`)
        }
        .width('100%')
      }
    }
  }

  @Builder
  nearbySection() {
    Card({ title: tr('home_nearby'), subtitle: this.loading ? tr('home_searching') : (this.scanning ? tr('home_scanning') : '') }) {
      Column({ space: 10 }) {
        if (this.nearby().length === 0) {
          Column({ space: 8 }) {
            Text(this.statusText())
              .fontSize(13)
              .fontColor(T.sub)
            if (this.message.length > 0 && !this.scanning && !this.loading) {
              Text(this.message)
                .fontSize(11)
                .fontColor(T.dim)
                .textAlign(TextAlign.Center)
                .lineHeight(16)
            }
          }
          .width('100%')
          .padding({ top: 14, bottom: 14 })
        } else {
          ForEach(this.nearby(), (d: DiscoveredDevice) => {
            this.deviceCard(d)
          }, (d: DiscoveredDevice) => `${d.localIp}-${d.online}-${d.version}`)
        }

        Row({ space: 10 }) {
          Text(this.loading ? tr('home_finding') : tr('home_cloud_search'))
            .fontSize(13)
            .fontColor(this.scanning ? T.dim : T.text)
            .layoutWeight(1)
            .height(42)
            .textAlign(TextAlign.Center)
            .backgroundColor(T.cardHi)
            .borderRadius(12)
            .onClick(() => {
              this.refresh();
            })
          Text(this.scanning ? tr('home_scan_progress_short', String(this.scanProgress)) : tr('home_scan'))
            .fontSize(13)
            .fontColor(this.loading ? T.dim : T.text)
            .layoutWeight(1)
            .height(42)
            .textAlign(TextAlign.Center)
            .backgroundColor(T.cardHi)
            .borderRadius(12)
            .onClick(() => {
              this.scanLan();
            })
        }
        .width('100%')
      }
      .width('100%')
    }
  }

  @Builder
  manualSection() {
    Card({ title: tr('home_not_found_title') }) {
      Column({ space: 14 }) {
        Text(tr('home_not_found_text'))
          .fontSize(12)
          .fontColor(T.sub)
          .lineHeight(19)
        this.manualBox()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  aboutEntry() {
    GhostButton({ text: tr('about_title'), onTap: () => {
      Ui.push(this.getUIContext(), 'pages/AboutPage');
    } })
  }

  @Builder
  footerNote() {
    Text(tr('home_footer'))
      .fontSize(10)
      .fontColor(T.dim)
      .width('100%')
      .textAlign(TextAlign.Center)
      .padding({ top: 4, bottom: 28 })
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 16 }) {
          this.hero()
          if (this.wide) {
            // 宽屏（平板横屏、PC）：左栏快捷入口和我的时钟，右栏找时钟和说明
            Row({ space: 16 }) {
              Column({ space: 16 }) {
                this.quickActions()
                this.myClocksSection()
              }
              .layoutWeight(1)

              Column({ space: 16 }) {
                this.nearbySection()
                this.manualSection()
                this.aboutEntry()
              }
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          } else {
            this.quickActions()
            this.myClocksSection()
            this.nearbySection()
            this.manualSection()
            this.aboutEntry()
          }
          this.footerNote()
        }
        .width('100%')
        .constraintSize({ maxWidth: this.wide ? T.maxWideW : T.maxW })
        .padding({ left: 16, right: 16 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .layoutWeight(1)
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
