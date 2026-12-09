import { T } from './UI';
import { presetColors, NamedValue, rgbTo565, c565ToRgb, c565ToCss } from '../model/CustomFace';
import { tr } from '../common/I18n';

/**
 * 颜色选择：默认（或自动对比）+ 预设色块 + 自定义（RGB 滑块）。
 * 颜色都是 RGB565，和时钟一致。
 */
@Component
export struct ColorRow {
  @Prop title: string = '';
  @Prop defaultLabel: string = tr('common_default');
  @Prop isDefault: boolean = true;
  /** 当前生效的颜色（默认时也传实际颜色，用来显示） */
  @Prop current: number = 0xffff;
  /** 宽屏时自定义颜色面板居中弹出 */
  @Prop wide: boolean = false;
  onDefault: () => void = () => {
  };
  onPick: (c565: number) => void = () => {
  };
  @State private sheet: boolean = false;
  @State private r: number = 255;
  @State private gr: number = 255;
  @State private b: number = 255;

  private isPreset(c: NamedValue): boolean {
    return !this.isDefault && rgbTo565(c.value) === this.current;
  }

  private isCustom(): boolean {
    if (this.isDefault) {
      return false;
    }
    for (let i = 0; i < presetColors().length; i++) {
      if (rgbTo565(presetColors()[i].value) === this.current) {
        return false;
      }
    }
    return true;
  }

  private openCustom(): void {
    const rgb: number = c565ToRgb(this.current);
    this.r = (rgb >> 16) & 255;
    this.gr = (rgb >> 8) & 255;
    this.b = rgb & 255;
    this.sheet = true;
  }

  private customCss(): string {
    return c565ToCss(rgbTo565((this.r << 16) | (this.gr << 8) | this.b));
  }

  private channelValue(idx: number): number {
    return idx === 0 ? this.r : (idx === 1 ? this.gr : this.b);
  }

  private setChannel(idx: number, v: number): void {
    if (idx === 0) {
      this.r = v;
    } else if (idx === 1) {
      this.gr = v;
    } else {
      this.b = v;
    }
  }

  /** 在 builder 里直接读状态（按值传参不会随状态刷新） */
  @Builder
  channel(idx: number) {
    Row({ space: 10 }) {
      Text(['R', 'G', 'B'][idx]).fontSize(13).fontColor(T.sub).width(16)
      Slider({ value: this.channelValue(idx), min: 0, max: 255, step: 1 })
        .selectedColor(T.accent)
        .trackColor(T.bgSoft)
        .layoutWeight(1)
        .onChange((v: number) => {
          this.setChannel(idx, Math.round(v));
        })
      Text(`${this.channelValue(idx)}`).fontSize(12).fontColor(T.text).width(32).textAlign(TextAlign.End)
    }
    .width('100%')
  }

  @Builder
  customSheet() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Column()
          .width(44)
          .height(44)
          .borderRadius(10)
          .backgroundColor(this.customCss())
          .border({ width: 1, color: T.line })
        Column({ space: 2 }) {
          Text(this.customCss().toUpperCase()).fontSize(15).fontColor(T.text).fontFamily('HarmonyOS Sans Mono')
          Text(tr('color_rgb565_hint')).fontSize(11).fontColor(T.dim)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      this.channel(0)
      this.channel(1)
      this.channel(2)
      Text(tr('common_ok'))
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(T.onAccent)
        .textAlign(TextAlign.Center)
        .width('100%')
        .height(46)
        .borderRadius(14)
        .backgroundColor(T.accent)
        .onClick(() => {
          this.onPick(rgbTo565((this.r << 16) | (this.gr << 8) | this.b));
          this.sheet = false;
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 24 })
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.title).fontSize(14).fontColor(T.text).layoutWeight(1)
        Column()
          .width(18)
          .height(18)
          .borderRadius(9)
          .backgroundColor(c565ToCss(this.current))
          .border({ width: 1, color: T.line })
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        Text(this.defaultLabel)
          .fontSize(12)
          .fontColor(this.isDefault ? T.onAccent : T.sub)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .backgroundColor(this.isDefault ? T.accent : T.bgSoft)
          .borderRadius(8)
          .margin({ right: 8, bottom: 8 })
          .onClick(() => {
            this.onDefault();
          })
        ForEach(presetColors(), (c: NamedValue) => {
          Stack() {
            Column()
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor(c565ToCss(rgbTo565(c.value)))
              .border({ width: this.isPreset(c) ? 2 : 1, color: this.isPreset(c) ? T.accent : T.line })
          }
          .width(36)
          .height(36)
          .margin({ right: 4, bottom: 8 })
          .accessibilityText(c.name)
          .onClick(() => {
            this.onPick(rgbTo565(c.value));
          })
        }, (c: NamedValue) => `${c.value}`)
        Text(tr('common_custom'))
          .fontSize(12)
          .fontColor(this.isCustom() ? T.onAccent : T.sub)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .backgroundColor(this.isCustom() ? T.accent : T.bgSoft)
          .borderRadius(8)
          .margin({ bottom: 8 })
          .onClick(() => {
            this.openCustom();
          })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .bindSheet($$this.sheet, this.customSheet(), {
      height: 380,
      preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
      title: { title: this.title },
      backgroundColor: T.card,
      dragBar: true
    })
  }
}
