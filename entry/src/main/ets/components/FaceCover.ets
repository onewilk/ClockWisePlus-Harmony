import { T } from './UI';
import { FaceInfo, findFace, faceNotice } from '../model/Faces';
import { tr } from '../common/I18n';

/**
 * 表盘封面：显示预览图；编号超出已知范围时显示编号。
 * 用组件 + @Prop 而不是 @Builder 传参：@Builder 按值传参时，表盘编号变了封面不会刷新。
 */
@Component
export struct FaceCover {
  @Prop faceId: number = 1;
  @Prop coverSize: number = 72;
  /** 为 true 时宽度占满父容器（网格里用），否则用 coverSize */
  fill: boolean = false;

  private face(): FaceInfo | undefined {
    return findFace(this.faceId);
  }

  private code(): string {
    const f: FaceInfo | undefined = this.face();
    return f === undefined ? `${this.faceId}` : f.code();
  }

  build() {
    if (this.face() !== undefined && (this.face() as FaceInfo).hasPreview()) {
      Image($rawfile((this.face() as FaceInfo).imagePath()))
        .width(this.fill ? '100%' : this.coverSize)
        .aspectRatio(1)
        .borderRadius(12)
        .objectFit(ImageFit.Cover)
        .interpolation(ImageInterpolation.None)
        .backgroundColor(T.bgSoft)
    } else {
      Column({ space: 2 }) {
        Text(this.code())
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(T.accent)
          .fontFamily('HarmonyOS Sans Mono')
        Text(this.face() === undefined ? tr('common_unknown') : (this.face() as FaceInfo).tagText())
          .fontSize(10)
          .fontColor(T.dim)
      }
      .width(this.fill ? '100%' : this.coverSize)
      .aspectRatio(1)
      .justifyContent(FlexAlign.Center)
      .borderRadius(12)
      .backgroundColor(T.bgSoft)
    }
  }
}

/** 表盘选择和展示处的提示：内容来自互联网爱好者自制，仅供学习体验 */
@Component
export struct FaceNotice {
  build() {
    Row({ space: 8 }) {
      Text('i')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(T.onAccent)
        .width(16)
        .height(16)
        .textAlign(TextAlign.Center)
        .borderRadius(8)
        .backgroundColor(T.sub)
      Text(faceNotice())
        .fontSize(11)
        .fontColor(T.sub)
        .lineHeight(16)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
    .backgroundColor(T.bgSoft)
    .borderRadius(10)
  }
}
