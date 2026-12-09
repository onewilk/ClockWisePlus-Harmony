import { bundleManager } from '@kit.AbilityKit';
import { T, Card, AppBar } from '../components/UI';
import { Ui } from '../common/Ui';
import { tr } from '../common/I18n';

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
    tr('about_step_setup'),
    tr('about_step_find'),
    tr('about_step_settings'),
    tr('about_step_custom')
  ];

  private faqs: Faq[] = [
    new Faq(tr('about_faq_notfound_q'),
      tr('about_faq_notfound_a')),
    new Faq(tr('about_faq_setup_q'),
      tr('about_faq_setup_a')),
    new Faq(tr('about_faq_reprompt_q'),
      tr('about_faq_reprompt_a')),
    new Faq(tr('about_faq_time_q'),
      tr('about_faq_time_a')),
    new Faq(tr('about_faq_feature_q'),
      tr('about_faq_feature_a')),
    new Faq(tr('about_faq_bright_q'),
      tr('about_faq_bright_a'))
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
        Text(tr('app_title'))
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(T.text)
        Text(this.version.length > 0 ? tr('about_version', String(this.version)) : tr('app_subtitle'))
          .fontSize(12)
          .fontColor(T.sub)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 4, top: 8, bottom: 4 })

    Card({ title: tr('about_quick_start') }) {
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

    Card({ title: tr('about_faq') }) {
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
    Card({ title: tr('about_security') }) {
      this.paragraph(tr('about_security_text'))
    }

    Card({ title: tr('about_privacy') }) {
      Column({ space: 8 }) {
        this.paragraph(tr('about_privacy_1'))
        this.paragraph(tr('about_privacy_2'))
        this.paragraph(tr('about_privacy_3'))
        this.paragraph(tr('about_privacy_4'))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }

    Card({ title: tr('about_links') }) {
      Column() {
        this.linkRow(tr('about_link_source'), tr('about_link_source_desc'), 'https://github.com/onewilk/ClockWisePlus-Harmony')
        Divider().color(T.line)
        this.linkRow(tr('about_link_docs'), tr('about_link_docs_desc'), 'https://topyuan.top/clock/')
        Divider().color(T.line)
        this.linkRow(tr('common_fw_changelog'), tr('about_link_changelog_desc'), 'https://topyuan.top/clock/changelog')
        Divider().color(T.line)
        this.linkRow(tr('about_link_upstream'), tr('about_link_upstream_desc'), 'https://github.com/jnthas/clockwise')
        Divider().color(T.line)
        this.linkRow(tr('about_link_map'), tr('about_link_map_desc'), 'https://topyuan.top/ledhub75/map/online')
      }
      .width('100%')
    }
  }

  @Builder
  footNote() {
    Text(tr('about_disclaimer'))
      .fontSize(10)
      .fontColor(T.dim)
      .lineHeight(15)
      .width('100%')
      .textAlign(TextAlign.Center)
      .padding({ top: 8, bottom: 28 })
  }

  build() {
    Column() {
      AppBar({ title: tr('about_title'), onBack: () => {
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
