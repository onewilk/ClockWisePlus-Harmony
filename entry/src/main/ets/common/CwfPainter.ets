import { LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { FaceBackground, FaceDesign, SIDE, frameToRgba, quantize, renderFace } from '../model/CustomFace';

/**
 * 把 64×64 的 RGB565 帧按最近邻放大画满 Canvas。
 * 帧写进一张复用的 64×64 PixelMap，再用 drawImage 整体缩放（关掉平滑），避免逐点 fillRect。
 * 主画布用 PX 单位（newPxContext），按画布实际像素尺寸绘制。
 */
export class CwfPainter {
  private buf: ArrayBuffer = new ArrayBuffer(SIDE * SIDE * 4);
  private rgba: Uint8ClampedArray = new Uint8ClampedArray(this.buf);
  private pm: image.PixelMap | null = null;

  static newPxContext(): CanvasRenderingContext2D {
    return new CanvasRenderingContext2D(new RenderingContextSettings(false), LengthMetricsUnit.PX);
  }

  paint(ctx: CanvasRenderingContext2D, frame: Uint16Array): void {
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    frameToRgba(frame, this.rgba);
    if (this.pm === null) {
      this.pm = image.createPixelMapSync(this.buf, {
        size: { width: SIDE, height: SIDE },
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE
      });
    } else {
      this.pm.writeBufferToPixelsSync(this.buf);
    }
    ctx.imageSmoothingEnabled = false;
    ctx.clearRect(0, 0, w, h);
    ctx.drawImage(this.pm, 0, 0, w, h);
  }

  /**
   * 手绘用：只画 (sx, sy) 起、边长 size 格的区域，铺满画布；cell 够大时画网格线。
   * 区域可以是小数（放大后平移），关掉平滑保持像素方块。
   */
  paintRegion(ctx: CanvasRenderingContext2D, frame: Uint16Array, sx: number, sy: number, size: number, grid: boolean): void {
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    frameToRgba(frame, this.rgba);
    if (this.pm === null) {
      this.pm = image.createPixelMapSync(this.buf, {
        size: { width: SIDE, height: SIDE },
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE
      });
    } else {
      this.pm.writeBufferToPixelsSync(this.buf);
    }
    ctx.imageSmoothingEnabled = false;
    ctx.clearRect(0, 0, w, h);
    ctx.drawImage(this.pm, sx, sy, size, size, 0, 0, w, h);
    const cell: number = w / size;
    if (!grid || cell < 6) {
      return;
    }
    ctx.strokeStyle = 'rgba(255,255,255,0.14)';
    ctx.lineWidth = 1;
    ctx.beginPath();
    const first: number = Math.ceil(sx);
    for (let gx = first; gx <= sx + size; gx++) {
      const x: number = Math.round((gx - sx) * cell) + 0.5;
      ctx.moveTo(x, 0);
      ctx.lineTo(x, h);
    }
    const firstY: number = Math.ceil(sy);
    for (let gy = firstY; gy <= sy + size; gy++) {
      const y: number = Math.round((gy - sy) * cell) + 0.5;
      ctx.moveTo(0, y);
      ctx.lineTo(w, y);
    }
    ctx.stroke();
  }

  release(): void {
    if (this.pm !== null) {
      this.pm.release();
      this.pm = null;
    }
  }
}

/** 表盘第一帧的 64×64 PixelMap，用作「我的表盘」列表里的缩略图（显示时关掉插值保持像素清晰） */
export function facePixelMap(d: FaceDesign): image.PixelMap {
  const buf = new ArrayBuffer(SIDE * SIDE * 4);
  frameToRgba(renderFace(d, 0, 0).frame, new Uint8ClampedArray(buf));
  return image.createPixelMapSync(buf, {
    size: { width: SIDE, height: SIDE },
    srcPixelFormat: image.PixelMapFormat.RGBA_8888,
    pixelFormat: image.PixelMapFormat.RGBA_8888,
    alphaType: image.AlphaType.OPAQUE
  });
}

/** 系统分享面板对缩略图的大小限制是 32KB，留一点余量 */
const THUMB_LIMIT: number = 30 * 1024;

/**
 * 分享面板用的表盘缩略图：第一帧按最近邻放大成 PNG。
 * 先试 2 倍（128×128），超出大小限制就退回原尺寸；都不行返回 undefined，面板会用默认图标。
 */
export async function faceThumbnail(d: FaceDesign): Promise<Uint8Array | undefined> {
  try {
    const small = new Uint8ClampedArray(SIDE * SIDE * 4);
    frameToRgba(renderFace(d, 0, 0).frame, small);
    const scales: number[] = [2, 1];
    for (let k = 0; k < scales.length; k++) {
      const scale: number = scales[k];
      const n: number = SIDE * scale;
      const buf = new ArrayBuffer(n * n * 4);
      const out = new Uint8Array(buf);
      for (let y = 0; y < n; y++) {
        for (let x = 0; x < n; x++) {
          const src: number = (Math.floor(y / scale) * SIDE + Math.floor(x / scale)) * 4;
          const dst: number = (y * n + x) * 4;
          out[dst] = small[src];
          out[dst + 1] = small[src + 1];
          out[dst + 2] = small[src + 2];
          out[dst + 3] = 255;
        }
      }
      const pm: image.PixelMap = image.createPixelMapSync(buf, {
        size: { width: n, height: n },
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE
      });
      const packer: image.ImagePacker = image.createImagePacker();
      try {
        // packToData 要 API 13，最低支持版本是 12，所以用 packing
        const data: ArrayBuffer = await packer.packing(pm, { format: 'image/png', quality: 100 });
        if (data.byteLength < THUMB_LIMIT) {
          return new Uint8Array(data);
        }
      } finally {
        packer.release();
        pm.release();
      }
    }
  } catch (e) {
    return undefined;
  }
  return undefined;
}

/** 解码后的照片（已按 EXIF 方向摆正，并缩小到够用的尺寸） */
export class PhotoSource {
  pixelMap: image.PixelMap;
  width: number;
  height: number;

  constructor(pixelMap: image.PixelMap, width: number, height: number) {
    this.pixelMap = pixelMap;
    this.width = width;
    this.height = height;
  }

  release(): void {
    this.pixelMap.release();
  }
}

/** 缩放最大 6 倍时，短边 768 像素仍有约 2 倍于 64 格的细节 */
const MAX_SHORT_SIDE: number = 768;

function orientationDegrees(value: string): number {
  const v: string = value.toLowerCase();
  if (v.indexOf('right-top') >= 0 || v === '6') {
    return 90;
  }
  if (v.indexOf('bottom-right') >= 0 || v === '3') {
    return 180;
  }
  if (v.indexOf('left-bottom') >= 0 || v === '8') {
    return 270;
  }
  return 0;
}

export async function loadPhoto(uri: string): Promise<PhotoSource> {
  const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
  try {
    const src: image.ImageSource = image.createImageSource(file.fd);
    try {
      const info: image.ImageInfo = await src.getImageInfo();
      let rotate: number = 0;
      try {
        rotate = orientationDegrees(await src.getImageProperty(image.PropertyKey.ORIENTATION));
      } catch (e) {
        rotate = 0;
      }
      const w: number = info.size.width;
      const h: number = info.size.height;
      if (w <= 0 || h <= 0) {
        throw new Error('empty image');
      }
      const k: number = Math.min(1, MAX_SHORT_SIDE / Math.min(w, h));
      const dw: number = Math.max(1, Math.round(w * k));
      const dh: number = Math.max(1, Math.round(h * k));
      const pm: image.PixelMap = await src.createPixelMap({ desiredSize: { width: dw, height: dh }, rotate: rotate });
      const out: image.ImageInfo = await pm.getImageInfo();
      return new PhotoSource(pm, out.size.width, out.size.height);
    } finally {
      src.release();
    }
  } finally {
    await fs.close(file);
  }
}

/** 裁剪参数：缩放 1~6，偏移以 64 格为单位（与时钟编辑器一致） */
export class CropState {
  zoom: number = 1;
  offsetX: number = 0;
  offsetY: number = 0;
}

/**
 * 按时钟编辑器的规则裁剪：短边铺满 64 格再乘以缩放，偏移限制在照片范围内，
 * 黑底上画出照片后量化成 256 色。会就地修正 state 里越界的偏移。
 */
export class PhotoCropper {
  private off: OffscreenCanvasRenderingContext2D =
    new OffscreenCanvasRenderingContext2D(SIDE, SIDE, new RenderingContextSettings(true), LengthMetricsUnit.PX);

  crop(photo: PhotoSource, state: CropState): FaceBackground {
    const scale: number = SIDE / Math.min(photo.width, photo.height) * state.zoom;
    const width: number = photo.width * scale;
    const height: number = photo.height * scale;
    const maxX: number = (width - SIDE) / 2;
    const maxY: number = (height - SIDE) / 2;
    state.offsetX = Math.max(-maxX, Math.min(maxX, state.offsetX));
    state.offsetY = Math.max(-maxY, Math.min(maxY, state.offsetY));
    this.off.fillStyle = '#000000';
    this.off.fillRect(0, 0, SIDE, SIDE);
    this.off.imageSmoothingEnabled = true;
    this.off.imageSmoothingQuality = 'high';
    this.off.drawImage(photo.pixelMap, state.offsetX - maxX, state.offsetY - maxY, width, height);
    const data: ImageData = this.off.getImageData(0, 0, SIDE, SIDE);
    return quantize(data.data);
  }
}
