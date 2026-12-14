import { LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { SIDE } from '../model/CustomFace';
import { rgbaTo565 } from '../model/DisplayFrame';

/**
 * 时钟动画的取景：铺满（短边铺满 64 格，多出来的裁掉）或完整显示（长边放进 64 格，空白处黑色），
 * 再乘以缩放；偏移以 64 格为单位，限制在画面范围内（和照片做表盘的裁剪规则一样）。
 */
export class FrameCrop {
  fit: boolean = false;
  zoom: number = 1;
  offsetX: number = 0;
  offsetY: number = 0;

  copy(): FrameCrop {
    const c = new FrameCrop();
    c.fit = this.fit;
    c.zoom = this.zoom;
    c.offsetX = this.offsetX;
    c.offsetY = this.offsetY;
    return c;
  }

  same(o: FrameCrop): boolean {
    return this.fit === o.fit && this.zoom === o.zoom && this.offsetX === o.offsetX && this.offsetY === o.offsetY;
  }
}

/** 把中间帧按取景缩成 64×64 RGB565；黑底上画，平滑缩小 */
export class AnimationProcessor {
  private off: OffscreenCanvasRenderingContext2D =
    new OffscreenCanvasRenderingContext2D(SIDE, SIDE, new RenderingContextSettings(true), LengthMetricsUnit.PX);

  /** 把偏移夹到画面范围内（就地修改） */
  static clamp(crop: FrameCrop, width: number, height: number): void {
    const scale: number = AnimationProcessor.scale(crop, width, height);
    const maxX: number = Math.abs(width * scale - SIDE) / 2;
    const maxY: number = Math.abs(height * scale - SIDE) / 2;
    crop.offsetX = Math.max(-maxX, Math.min(maxX, crop.offsetX));
    crop.offsetY = Math.max(-maxY, Math.min(maxY, crop.offsetY));
  }

  static scale(crop: FrameCrop, width: number, height: number): number {
    const base: number = crop.fit ? Math.max(width, height) : Math.min(width, height);
    return SIDE / Math.max(1, base) * crop.zoom;
  }

  crop(pm: image.PixelMap, width: number, height: number, crop: FrameCrop): Uint16Array {
    const scale: number = AnimationProcessor.scale(crop, width, height);
    const w: number = width * scale;
    const h: number = height * scale;
    this.off.fillStyle = '#000000';
    this.off.fillRect(0, 0, SIDE, SIDE);
    this.off.imageSmoothingEnabled = true;
    this.off.imageSmoothingQuality = 'high';
    this.off.drawImage(pm, SIDE / 2 - w / 2 + crop.offsetX, SIDE / 2 - h / 2 + crop.offsetY, w, h);
    return rgbaTo565(this.off.getImageData(0, 0, SIDE, SIDE).data);
  }
}
