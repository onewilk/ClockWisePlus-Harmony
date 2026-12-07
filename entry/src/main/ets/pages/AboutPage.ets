import { bundleManager } from '@kit.AbilityKit';
import { T, Card, AppBar } from '../components/UI';
import { Ui } from '../common/Ui';

class Faq {
  q: string;
  a: string;

  constructor(q: string, a: string) {
    this.q = q;
    this.a = a;
  }
}

@Entry
@Component
struct AboutPage {
  @State version: string = '';
  /** 宽屏（平板横屏、PC）时两栏 */
  @State wide: boolean = false;

  private steps: string[] = [
    '新时钟先配网：首页点「新设备配网」，按提示在系统 WLAN 里连接时钟发出的 -Clock- 热点，再在时钟页面里填写家里的 2.4GHz WiFi。',
    '找到时钟：本机和时钟连同一个 WiFi，首页会自动通过云端查找；找不到时可以扫描局域网，或者填写时钟开机时屏幕上显示的 IP。',
    '调整设置：点时钟进入设置。「表盘」里切换表盘、设置自动换表盘；「配置」里改亮度、夜间策略、时间与时区、屏幕；改动都会立即写入时钟（滑块松手后、输入框改完按回车后）。「维护」里可以重启或清除 WiFi。',
    '自定义表盘：在首页「表盘库」或设置页的「表盘」里进入「自定义表盘」，用照片制作表盘并应用到时钟，或通过系统分享发给朋友；收到的 .cwf 表盘文件可以直接用「像素时钟」打开导入。应用过或保存的表盘收在「我的表盘」里，可以随时再切换、编辑、重命名、分享。'
  ];

  private faqs: Faq[] = [
    new Faq('首页找不到时钟？',
      '云端查找要求本机和时钟的公网出口相同，校园网、公司网络、开着 VPN 时可能找不到。请改用「扫描局域网」，或在路由器管理页面里查看时钟的 IP 后手动填写。建议在路由器里给时钟分配固定 IP。'),
    new Faq('配网时连上了热点，但一直没反应？',
      '先关闭本机的 VPN 和「WLAN+」之类的智能切换，确认连的是 -Clock- 热点，再点「重试」。如果系统提示「此 WLAN 无法上网」，选择保持连接。'),
    new Faq('配网后时钟又出现了配网提示？',
      '一般是 WiFi 密码不对，或者选了 5GHz 网络。时钟只支持 2.4GHz WiFi，重新配网即可。'),
    new Faq('时间不准？',
      '检查「时间」里的对时服务器，国内建议用阿里云或腾讯云；「时区」保持固定偏移 +8:00。不建议使用 pool.ntp.org。'),
    new Faq('时钟有了新功能，App 里找不到？',
      '时钟会自动更新固件，新增的功能 App 可能还没跟上。可以在首页点时钟卡片上的「网页」，使用时钟自带的设置页。'),
    new Faq('夜里屏幕太亮？',
      '在「亮度」里选择按环境光或按时段调节，再在「夜间策略」里选择关闭显示或超大时钟。环境光模式下，夜里进不了夜间模式就把夜间阈值调大。')
  ];

  aboutToAppear(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.version = info.versionName;
    } catch (e) {
      this.version = '';
    }
  }

  /** 在应用内的网页页面打开 */
  @Builder
  linkRow(label: string, desc: string, url: string) {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Text(label).fontSize(14).fontColor(T.text)
        if (desc.length > 0) {
          Text(desc).fontSize(11).fontColor(T.dim)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('›').fontSize(20).fontColor(T.dim)
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      Ui.openWeb(this.getUIContext(), url, label);
    })
  }

  @Builder
  paragraph(text: string) {
    Text(text)
      .fontSize(12)
      .fontColor(T.sub)
      .lineHeight(19)
  }

  @Builder
  leftSection() {
    Row({ space: 14 }) {
      Image($r('app.media.app_icon'))
        .width(56)
        .height(56)
        .borderRadius(14)
      Column({ space: 4 }) {
        Text('像素时钟')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(T.text)
        Text(this.version.length > 0 ? `版本 ${this.version}` : 'ClockWise Plus 时钟助手')
          .fontSize(12)
          .fontColor(T.sub)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 4, top: 8, bottom: 4 })

    Card({ title: '快速上手' }) {
      Column({ space: 12 }) {
        ForEach(this.steps, (s: string, i: number) => {
          Row({ space: 10 }) {
            Text(`${i + 1}`)
              .fontSize(12)
              .fontColor(T.accent)
              .width(22)
              .height(22)
              .textAlign(TextAlign.Center)
              .backgroundColor(T.accentSoft)
              .borderRadius(11)
            Text(s)
              .fontSize(12)
              .fontColor(T.sub)
              .lineHeight(19)
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (s: string, i: number) => `${i}`)
      }
      .width('100%')
    }

    Card({ title: '常见问题' }) {
      Column({ space: 14 }) {
        ForEach(this.faqs, (f: Faq) => {
          Column({ space: 4 }) {
            Text(f.q).fontSize(13).fontColor(T.text).fontWeight(FontWeight.Medium)
            this.paragraph(f.a)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }, (f: Faq) => f.q)
      }
      .width('100%')
    }
  }

  @Builder
  rightSection() {
    Card({ title: '安全提示' }) {
      this.paragraph('时钟的局域网接口没有密码，同一网络里的任何设备都能修改它的设置、重启或清除 WiFi。请只在家里等可信的网络中使用，不要把时钟映射到公网。')
    }

    Card({ title: '隐私' }) {
      Column({ space: 8 }) {
        this.paragraph('本应用没有账号，不收集、不上传任何个人信息，也没有统计和广告。')
        this.paragraph('「云端查找」会访问时钟固件作者提供的查找服务（topyuan.top），该服务按访问来源的公网 IP 返回同一网络下时钟的局域网地址；除此之外，本应用只与你局域网里的时钟直接通信。')
        this.paragraph('「相关链接」在应用内打开第三方网页（本 App 和上游项目的 GitHub、固件作者的文档站、更新日志、全球在线设备地图），其中有的页面带第三方访问统计（如 51.la），相关信息由网页提供方处理。')
        this.paragraph('读取 WLAN 信息只用于识别时钟热点和确定扫描的网段；保存过的时钟（IP、芯片编号、固件版本）只存在本机，卸载应用即删除。')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }

    Card({ title: '相关链接' }) {
      Column() {
        this.linkRow('本 App 源代码', 'GitHub 开源，欢迎反馈问题', 'https://github.com/onewilk/ClockWisePlus-Harmony')
        Divider().color(T.line)
        this.linkRow('时钟使用说明', 'ClockWise Plus 文档站', 'https://topyuan.top/clock/')
        Divider().color(T.line)
        this.linkRow('固件更新日志', '时钟会自动更新固件', 'https://topyuan.top/clock/changelog')
        Divider().color(T.line)
        this.linkRow('ClockWise 开源项目', '时钟固件的上游项目', 'https://github.com/jnthas/clockwise')
        Divider().color(T.line)
        this.linkRow('全球在线设备', '各地正在运行的时钟分布图，由固件作者提供', 'https://topyuan.top/ledhub75/map/online')
      }
      .width('100%')
    }
  }

  @Builder
  footNote() {
    Text('本应用是 ClockWise Plus 像素时钟的第三方客户端，与固件作者没有隶属关系。时钟固件和云端查找服务由 ClockWise Plus 项目提供。')
      .fontSize(10)
      .fontColor(T.dim)
      .lineHeight(15)
      .width('100%')
      .textAlign(TextAlign.Center)
      .padding({ top: 8, bottom: 28 })
  }

  build() {
    Column() {
      AppBar({ title: '使用说明与关于', onBack: () => {
        Ui.back(this.getUIContext());
      } })

      Scroll() {
        Column({ space: 14 }) {
          if (this.wide) {
            Row({ space: 14 }) {
              Column({ space: 14 }) {
                this.leftSection()
              }
              .layoutWeight(1)

              Column({ space: 14 }) {
                this.rightSection()
              }
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          } else {
            this.leftSection()
            this.rightSection()
          }
          this.footNote()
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
