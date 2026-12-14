import { common } from '@kit.AbilityKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { FaceBackground, FaceDesign, SIDE, frameToRgba, quantize, renderFace, toArrayBuffer } from '../../../src/main/ets/model/CustomFace';
import { PixelCanvas } from '../../../src/main/ets/model/PixelArt';
import { parseFillBackground, parsePixelArt } from './SkillArgs';

/** base64 图片最长多少个字符（约 1.5 MB 的图片） */
const MAX_BASE64: number = 2 * 1024 * 1024;
/** 解码时把短边缩到这么大就够了，再按 64 格取样 */
const DECODE_SHORT_SIDE: number = 512;
/** files/skill/ 下最多留多少个文件，多了删最旧的 */
const MAX_OUT_FILES: number = 40;

/**
 * 小艺 Skill 生成自定义表盘：把 Agent 给的背景（像素文本、图片、纯色、渐变）变成 64×64 背景，
 * 并写出预览图和 .cwf 文件交回 Agent。失败时抛出中文原因。
 */
export class FaceBuilder {
  /**
   * 解析不依赖「我的表盘」和时钟的背景写法：
   *   pixels:{...} 或直接 {...}   像素文本（见 SkillArgs.parsePixelArt）
   *   image:<base64>、data:image/...;base64,<...>   图片，裁成正方形后缩到 64×64
   *   pixelimage:<base64>   像素风图片，按格取中心点，不做平滑
   *   file://...   Agent 授权给本应用读取的图片文件
   *   solid:#RRGGBB、gradient:#上,#下[,horizontal]
   * 不认识的写法返回 null，交给调用方处理（我的表盘、时钟）。
   */
  static async background(spec: string): Promise<PixelCanvas | null> {
    const s: string = spec.trim();
    if (s.startsWith('pixels:') || s.startsWith('{')) {
      return parsePixelArt(s.startsWith('pixels:') ? s.substring(7) : s);
    }
    const fill: PixelCanvas | null = parseFillBackground(s);
    if (fill !== null) {
      return fill;
    }
    if (s.startsWith('pixelimage:')) {
      return FaceBuilder.fromImage(FaceBuilder.decodeBase64(s.substring(11)), true);
    }
    if (s.startsWith('image:') || s.startsWith('data:image')) {
      return FaceBuilder.fromImage(FaceBuilder.decodeBase64(s.startsWith('image:') ? s.substring(6) : s), false);
    }
    if (s.startsWith('file://')) {
      return FaceBuilder.fromImage(FaceBuilder.readFile(s), false);
    }
    return null;
  }

  private static decodeBase64(text: string): Uint8Array {
    let b64: string = text.trim();
    const comma: number = b64.indexOf(',');
    if (b64.startsWith('data:') && comma > 0) {
      b64 = b64.substring(comma + 1);
    }
    b64 = b64.replace(/\s/g, '');
    if (b64.length === 0) {
      throw new Error('图片内容是空的');
    }
    if (b64.length > MAX_BASE64) {
      throw new Error('图片太大了，请先缩小到 512×512 以内再传');
    }
    try {
      return new util.Base64Helper().decodeSync(b64);
    } catch (e) {
      throw new Error('图片不是合法的 base64');
    }
  }

  private static readFile(uri: string): Uint8Array {
    try {
      const f = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      try {
        const size: number = fs.statSync(f.fd).size;
        if (size > MAX_BASE64) {
          throw new Error('too large');
        }
        const buf = new ArrayBuffer(size);
        fs.readSync(f.fd, buf);
        return new Uint8Array(buf);
      } finally {
        fs.closeSync(f);
      }
    } catch (e) {
      throw new Error('读不到这个图片文件，可能没有授权给像素时钟，可以改用 base64 传图片');
    }
  }

  /**
   * 图片 → 64×64：居中裁成正方形，再按 64 格取样。
   * 照片按格内平均（平滑）；像素风图片（pixel 为 true）取每格中心点，保持硬边。
   */
  static async fromImage(bytes: Uint8Array, pixel: boolean): Promise<PixelCanvas> {
    let src: image.ImageSource | null = null;
    let pm: image.PixelMap | null = null;
    try {
      src = image.createImageSource(toArrayBuffer(bytes));
      const info: image.ImageInfo = await src.getImageInfo();
      const w0: number = info.size.width;
      const h0: number = info.size.height;
      if (w0 <= 0 || h0 <= 0) {
        throw new Error('empty');
      }
      // 像素风图片保持原尺寸取样，照片先缩小一点省内存
      const k: number = pixel ? 1 : Math.min(1, DECODE_SHORT_SIDE / Math.min(w0, h0));
      const opts: image.DecodingOptions = {
        desiredSize: { width: Math.max(1, Math.round(w0 * k)), height: Math.max(1, Math.round(h0 * k)) },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      pm = await src.createPixelMap(opts);
      const pinfo: image.ImageInfo = pm.getImageInfoSync();
      const w: number = pinfo.size.width;
      const h: number = pinfo.size.height;
      const stride: number = pm.getBytesNumberPerRow();
      const buf = new ArrayBuffer(stride * h);
      pm.readPixelsToBufferSync(buf);
      const px = new Uint8Array(buf);
      const side: number = Math.min(w, h);
      const ox: number = Math.floor((w - side) / 2);
      const oy: number = Math.floor((h - side) / 2);
      const cell: number = side / SIDE;
      const rgba = new Uint8ClampedArray(SIDE * SIDE * 4);
      for (let gy = 0; gy < SIDE; gy++) {
        for (let gx = 0; gx < SIDE; gx++) {
          let r: number = 0;
          let g: number = 0;
          let b: number = 0;
          let n: number = 0;
          if (pixel) {
            const sx: number = ox + Math.min(side - 1, Math.floor((gx + 0.5) * cell));
            const sy: number = oy + Math.min(side - 1, Math.floor((gy + 0.5) * cell));
            const o: number = sy * stride + sx * 4;
            r = px[o];
            g = px[o + 1];
            b = px[o + 2];
            n = 1;
          } else {
            const x0: number = ox + Math.floor(gx * cell);
            const x1: number = Math.max(x0 + 1, ox + Math.floor((gx + 1) * cell));
            const y0: number = oy + Math.floor(gy * cell);
            const y1: number = Math.max(y0 + 1, oy + Math.floor((gy + 1) * cell));
            for (let y = y0; y < y1 && y < h; y++) {
              for (let x = x0; x < x1 && x < w; x++) {
                const o: number = y * stride + x * 4;
                r += px[o];
                g += px[o + 1];
                b += px[o + 2];
                n++;
              }
            }
          }
          const t: number = (gy * SIDE + gx) * 4;
          rgba[t] = Math.round(r / Math.max(1, n));
          rgba[t + 1] = Math.round(g / Math.max(1, n));
          rgba[t + 2] = Math.round(b / Math.max(1, n));
          rgba[t + 3] = 255;
        }
      }
      return PixelCanvas.fromBackground(quantize(rgba));
    } catch (e) {
      const msg: string = (e as Error).message;
      throw new Error(msg !== undefined && /[一-龥]/.test(msg) ? msg : '图片解不开，支持 PNG、JPEG、WebP 等常见格式');
    } finally {
      if (pm !== null) {
        pm.release();
      }
      if (src !== null) {
        src.release();
      }
    }
  }

  /** 预览图：渲染第一帧并按最近邻放大成 PNG（默认 4 倍，256×256） */
  static async previewPng(d: FaceDesign, scale: number = 4): Promise<Uint8Array> {
    return FaceBuilder.framePng(renderFace(d, 0, 0).frame, scale);
  }

  /** 一帧 64×64 RGB565 按最近邻放大成 PNG（临时显示的预览图用） */
  static async framePng(frame: Uint16Array, scale: number = 4): Promise<Uint8Array> {
    const small = new Uint8ClampedArray(SIDE * SIDE * 4);
    frameToRgba(frame, small);
    const n: number = SIDE * scale;
    const buf = new ArrayBuffer(n * n * 4);
    const out = new Uint8Array(buf);
    for (let y = 0; y < n; y++) {
      for (let x = 0; x < n; x++) {
        const s: number = (Math.floor(y / scale) * SIDE + Math.floor(x / scale)) * 4;
        const t: number = (y * n + x) * 4;
        out[t] = small[s];
        out[t + 1] = small[s + 1];
        out[t + 2] = small[s + 2];
        out[t + 3] = 255;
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
      const data: ArrayBuffer = await packer.packing(pm, { format: 'image/png', quality: 100 });
      return new Uint8Array(data);
    } finally {
      packer.release();
      pm.release();
    }
  }

  /** 写到应用沙箱 files/skill/ 下，返回可以授权给 Agent 的 URI */
  static writeOut(ctx: common.Context, fileName: string, bytes: Uint8Array): string {
    const dir: string = ctx.filesDir + '/skill';
    if (!fs.accessSync(dir)) {
      fs.mkdirSync(dir);
    }
    const safe: string = fileName.replace(/[\\/:*?"<>|\s]+/g, '_');
    const path: string = `${dir}/${safe}`;
    const f = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(f.fd, toArrayBuffer(bytes));
    } finally {
      fs.closeSync(f);
    }
    FaceBuilder.prune(dir);
    return fileUri.getUriFromPath(path);
  }

  private static prune(dir: string): void {
    try {
      const names: string[] = fs.listFileSync(dir);
      if (names.length <= MAX_OUT_FILES) {
        return;
      }
      const byTime: string[] = names.sort((a: string, b: string) =>
        fs.statSync(`${dir}/${a}`).mtime - fs.statSync(`${dir}/${b}`).mtime);
      for (let i = 0; i < byTime.length - MAX_OUT_FILES; i++) {
        fs.unlinkSync(`${dir}/${byTime[i]}`);
      }
    } catch (e) {
      // 清理失败不影响这次生成
    }
  }

  /** 背景颜色数 */
  static colorCount(bg: FaceBackground): number {
    return PixelCanvas.fromBackground(bg).colorCount();
  }
}
