import { tr } from '../common/I18n';

/**
 * 深色主题的通用组件。
 *
 * 注意：父组件传进来、之后还会变化的参数一律用 @Prop。
 * 不加装饰器的成员变量只在创建时取一次值，父组件状态变了也不会刷新
 * （之前「设备列表 N 台」、在线圆点、当前连接的 WiFi 等都因此一直停在初始值）。
 */
export class T {
  static readonly bg: string = '#0B0E14';
  static readonly bgSoft: string = '#111621';
  static readonly card: string = '#151A23';
  static readonly cardHi: string = '#1C2231';
  static readonly line: string = '#252D3C';
  static readonly text: string = '#EAF0FA';
  static readonly sub: string = '#8C97AB';
  static readonly dim: string = '#6B7586';
  static readonly accent: string = '#FFA840';
  static readonly accentSoft: string = '#3A2A16';
  static readonly onAccent: string = '#14171F';
  static readonly disabled: string = '#2A303D';
  static readonly green: string = '#4ADE80';
  static readonly red: string = '#F87171';
  static readonly blue: string = '#5AC8FA';
  /** 平板 / 2in1 上内容区的最大宽度，避免整页拉得过宽 */
  static readonly maxW: number = 720;
  /** 宽屏断点：内容区宽度到这里就改成两栏（和系统 lg 断点一致：平板横屏、PC） */
  static readonly wideBreak: number = 840;
  /** 宽屏两栏时内容区的最大宽度 */
  static readonly maxWideW: number = 1200;

  static isWide(width: number): boolean {
    return width >= T.wideBreak;
  }
}

@Builder
function emptyBuilder() {
}

@Component
export struct Card {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @BuilderParam content: () => void = emptyBuilder;

  build() {
    Column({ space: 12 }) {
      if (this.title.length > 0 || this.subtitle.length > 0) {
        Row({ space: 8 }) {
          Text(this.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(T.text)
          Blank()
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(12)
              .fontColor(T.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
      }
      this.content()
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(T.card)
    .borderRadius(18)
    .border({ width: 1, color: T.line })
  }
}

@Component
export struct InfoRow {
  @Prop label: string = '';
  @Prop value: string = '';
  mono: boolean = false;

  build() {
    Row({ space: 12 }) {
      Text(this.label).fontSize(14).fontColor(T.sub)
      Text(this.value)
        .fontSize(14)
        .fontColor(T.text)
        .fontFamily(this.mono ? 'HarmonyOS Sans Mono' : 'HarmonyOS Sans')
        .textAlign(TextAlign.End)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }
}

@Component
export struct ToggleRow {
  @Prop label: string = '';
  @Prop desc: string = '';
  @Prop checked: boolean = false;
  @Prop usable: boolean = true;
  onToggle: (v: boolean) => void = () => {
  };

  build() {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(this.label).fontSize(14).fontColor(T.text)
        if (this.desc.length > 0) {
          Text(this.desc).fontSize(11).fontColor(T.dim).lineHeight(16)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.checked })
        .selectedColor(T.accent)
        .enabled(this.usable)
        .onChange((v: boolean) => {
          this.onToggle(v);
        })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .opacity(this.usable ? 1 : 0.45)
  }
}

/** 分段选择器 */
@Component
export struct Segmented {
  @Prop options: string[] = [];
  @Prop selected: number = 0;
  @Prop usable: boolean = true;
  onSelect: (i: number) => void = () => {
  };

  build() {
    Row({ space: 4 }) {
      ForEach(this.options, (opt: string, i: number) => {
        Text(opt)
          .fontSize(13)
          .fontWeight(this.selected === i ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.selected === i ? T.onAccent : T.sub)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .layoutWeight(1)
          .height(36)
          .backgroundColor(this.selected === i ? T.accent : T.bgSoft)
          .borderRadius(10)
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => {
            if (this.usable && this.selected !== i) {
              this.onSelect(i);
            }
          })
      }, (opt: string, i: number) => `${i}-${opt}`)
    }
    .width('100%')
    .padding(4)
    .backgroundColor(T.bgSoft)
    .borderRadius(12)
    .opacity(this.usable ? 1 : 0.45)
  }
}

@Component
export struct SliderRow {
  @Prop label: string = '';
  @Prop hint: string = '';
  @Prop value: number = 0;
  @Prop min: number = 0;
  @Prop max: number = 255;
  step: number = 1;
  /** 数值显示几位小数（默认取整） */
  digits: number = 0;
  onSlide: (v: number) => void = () => {
  };
  /** 松手或点击滑轨时调用（用来在拖动结束后才写入时钟） */
  onSlideEnd: (v: number) => void = () => {
  };

  build() {
    Column({ space: 4 }) {
      Row() {
        Text(this.label).fontSize(14).fontColor(T.text)
        Blank()
        Text(this.digits > 0 ? this.value.toFixed(this.digits) : `${Math.round(this.value)}`)
          .fontSize(14)
          .fontColor(T.accent)
          .fontFamily('HarmonyOS Sans Mono')
      }
      .width('100%')

      Slider({
        value: this.value,
        min: this.min,
        max: this.max,
        step: this.step,
        style: SliderStyle.OutSet
      })
        .selectedColor(T.accent)
        .trackColor(T.bgSoft)
        .blockColor(T.text)
        .onChange((v: number, mode: SliderChangeMode) => {
          this.onSlide(v);
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.onSlideEnd(v);
          }
        })
        .width('100%')

      if (this.hint.length > 0) {
        Text(this.hint).fontSize(11).fontColor(T.dim).lineHeight(16)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 6, bottom: 6 })
  }
}

@Component
export struct PrimaryButton {
  @Prop text: string = '';
  @Prop active: boolean = true;
  @Prop loading: boolean = false;
  onTap: () => void = () => {
  };

  build() {
    Row({ space: 8 }) {
      if (this.loading) {
        LoadingProgress().width(18).height(18).color(T.onAccent)
      }
      // 不可点时用浅灰字配深灰底：深色字放在深灰底上（再加半透明）几乎看不清
      Text(this.text)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.active ? T.onAccent : T.sub)
    }
    .justifyContent(FlexAlign.Center)
    .width('100%')
    .height(48)
    .backgroundColor(this.active ? T.accent : T.disabled)
    .borderRadius(14)
    .hoverEffect(this.active ? HoverEffect.Highlight : HoverEffect.None)
    .onClick(() => {
      if (this.active && !this.loading) {
        this.onTap();
      }
    })
  }
}

@Component
export struct GhostButton {
  @Prop text: string = '';
  @Prop color: string = T.text;
  onTap: () => void = () => {
  };

  build() {
    Text(this.text)
      .fontSize(14)
      .fontColor(this.color)
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(44)
      .borderRadius(12)
      .backgroundColor(T.cardHi)
      .border({ width: 1, color: T.line })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        this.onTap();
      })
  }
}

/**
 * 标题栏。右上角可放一个文字按钮（例如「保存」），左边配一句状态提示（例如「未保存」）。
 */
@Component
export struct AppBar {
  @Prop title: string = '';
  @Prop actionText: string = '';
  @Prop actionEnabled: boolean = true;
  @Prop hint: string = '';
  onBack: () => void = () => {
  };
  onAction: () => void = () => {
  };

  build() {
    Row({ space: 4 }) {
      Text('‹')
        .fontSize(30)
        .fontColor(T.text)
        .width(44)
        .height(44)
        .textAlign(TextAlign.Center)
        .accessibilityText(tr('common_back'))
        .onClick(() => {
          this.onBack();
        })
      Text(this.title)
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(T.text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.hint.length > 0) {
        Text(this.hint)
          .fontSize(12)
          .fontColor(T.accent)
          .maxLines(1)
      }
      if (this.actionText.length > 0) {
        Text(this.actionText)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.actionEnabled ? T.accent : T.dim)
          .height(44)
          .padding({ left: 12, right: 12 })
          .onClick(() => {
            if (this.actionEnabled) {
              this.onAction();
            }
          })
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: 4, right: 8 })
  }
}

@Component
export struct Dot {
  @Prop color: string = T.green;
  dotSize: number = 7;

  build() {
    Column()
      .width(this.dotSize)
      .height(this.dotSize)
      .borderRadius(this.dotSize / 2)
      .backgroundColor(this.color)
  }
}

/** 可选中的小标签（预设值、间隔等） */
@Component
export struct Chip {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  onTap: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(12)
      .fontColor(this.selected ? T.onAccent : T.sub)
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .backgroundColor(this.selected ? T.accent : T.bgSoft)
      .borderRadius(8)
      .margin({ right: 8, bottom: 8 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        this.onTap();
      })
  }
}
