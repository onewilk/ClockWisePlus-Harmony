import { ToggleRow } from './UI';
import { LIVE_CHECKING, LIVE_ERROR, LIVE_ON } from '../service/LiveDisplay';
import { tr } from '../common/I18n';

/**
 * 「在时钟上实时预览」开关（表盘编辑器、手绘用）：下面一行写当前状态或用不了的原因。
 * block 不为空（没连时钟、固件低于 v4.5）时置灰，照常显示。
 */
@Component
export struct LiveRow {
  @Prop on: boolean = false;
  @Prop state: number = 0;
  @Prop info: string = '';
  @Prop block: string = '';
  onToggle: (v: boolean) => void = () => {
  };

  private desc(): string {
    if (this.block.length > 0) {
      return this.block;
    }
    if (this.state === LIVE_ERROR && this.info.length > 0) {
      return this.info;
    }
    if (this.on && this.state === LIVE_CHECKING) {
      return tr('live_connecting');
    }
    if (this.on && this.state === LIVE_ON) {
      return tr('live_on_desc');
    }
    return tr('live_off_desc');
  }

  build() {
    ToggleRow({
      label: tr('live_preview'),
      desc: this.desc(),
      checked: this.on,
      usable: this.block.length === 0,
      onToggle: (v: boolean) => {
        this.onToggle(v);
      }
    })
  }
}
