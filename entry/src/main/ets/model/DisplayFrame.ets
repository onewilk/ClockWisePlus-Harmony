import { FaceDesign, SIDE, layoutTime } from './CustomFace';
import { reducePalette } from './PixelArt';

/**
 * 外部显示（固件 v4.5，PUT /display/frame）用到的纯计算：不依赖界面和网络，tools/logic_test 里能直接测。
 *   - 表盘的时间样式 → X-Display-Clock 请求头
 *   - RGB565 帧打包成请求体、RGBA 转 RGB565
 *   - 时钟动画：多帧共用一套颜色的精简、自动找循环点、播放顺序、按时间取帧
 */
export const FRAME_PIXELS: number = SIDE * SIDE;
export const FRAME_BYTES: number = FRAME_PIXELS * 2;
/** GIF 里过短的帧间隔（0、10 毫秒）浏览器都按 100 毫秒播，这里一样 */
const MIN_DELAY_MS: number = 20;
const SHORT_DELAY_AS_MS: number = 100;

/**
 * X-Display-Clock：x,y,font,layout,backing,color,backingColor（十进制，取值同 .cwf）。
 * 会先把 d.x / d.y 夹到屏幕内，和存成 .cwf 时一样。
 */
export function clockHeader(d: FaceDesign): string {
  layoutTime(d);
  return [d.x, d.y, d.fontId, d.layoutId, d.backingStyle, d.inkValue(), d.backingValue()].join(',');
}

/** 64×64 RGB565 → 8192 字节的请求体（每像素小端 uint16，逐行） */
export function packFrame(px: Uint16Array): ArrayBuffer {
  const buf: ArrayBuffer = new ArrayBuffer(FRAME_BYTES);
  const view: DataView = new DataView(buf);
  const n: number = Math.min(px.length, FRAME_PIXELS);
  for (let i = 0; i < n; i++) {
    view.setUint16(i * 2, px[i], true);
  }
  return buf;
}

/** 帧内容的指纹（FNV-1a），用来判断画面变了没有，没变就不重复推 */
export function frameHash(px: Uint16Array): number {
  let h: number = 0x811c9dc5;
  for (let i = 0; i < px.length; i++) {
    h ^= px[i];
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
}

/** RGBA（ImageData.data）→ RGB565 */
export function rgbaTo565(rgba: Uint8ClampedArray | Uint8Array, out?: Uint16Array): Uint16Array {
  const n: number = Math.floor(rgba.length / 4);
  const px: Uint16Array = out !== undefined ? out : new Uint16Array(n);
  for (let i = 0; i < n; i++) {
    const o: number = i * 4;
    px[i] = ((rgba[o] >> 3) << 11) | ((rgba[o + 1] >> 2) << 5) | (rgba[o + 2] >> 3);
  }
  return px;
}

/**
 * 多帧一起精简颜色：按所有帧的像素统计出一套共用的颜色再替换。
 * 每帧各算各的，同一块颜色在相邻帧里会被归到不同的颜色，播放时一闪一闪。
 * 权重用像素数的平方根：动画里大片背景占了绝大多数像素，按像素数分颜色时，
 * 火苗、眼睛这类面积小但显眼的颜色会被并进背景色。
 */
export function reduceFrames(frames: Uint16Array[], target: number): void {
  const counts: Map<number, number> = new Map<number, number>();
  for (let f = 0; f < frames.length; f++) {
    const px: Uint16Array = frames[f];
    for (let i = 0; i < px.length; i++) {
      counts.set(px[i], (counts.get(px[i]) ?? 0) + 1);
    }
  }
  counts.forEach((n: number, c: number) => {
    counts.set(c, Math.sqrt(n));
  });
  const map: Map<number, number> | null = reducePalette(counts, target);
  if (map === null) {
    return;
  }
  for (let f = 0; f < frames.length; f++) {
    const px: Uint16Array = frames[f];
    for (let i = 0; i < px.length; i++) {
      px[i] = map.get(px[i]) ?? px[i];
    }
  }
}

/** GIF 帧间隔规整：过短的按 100 毫秒 */
export function normalizeDelay(ms: number): number {
  return !(ms >= MIN_DELAY_MS) ? SHORT_DELAY_AS_MS : Math.round(ms);
}

/** 自动找到的循环段：播放 start..end（含），之后接回 start */
export class LoopPick {
  start: number = 0;
  end: number = 0;
  /** 首尾衔接处的差异（0～255 的平均亮度差） */
  seam: number = 0;
  /** 相邻两帧的平均差异，用来判断衔接是否自然：seam 不超过它就基本看不出跳动 */
  typical: number = 0;

  smooth(): boolean {
    return this.seam <= this.typical * 1.2;
  }
}

const THUMB: number = 16;

/** 缩成 16×16 灰度，比较两帧用 */
function thumb(px: Uint16Array): Float32Array {
  const out = new Float32Array(THUMB * THUMB);
  const cell: number = SIDE / THUMB;
  for (let y = 0; y < SIDE; y++) {
    for (let x = 0; x < SIDE; x++) {
      const v: number = px[y * SIDE + x];
      const r: number = (v >>> 11) * 255 / 31;
      const g: number = ((v >>> 5) & 63) * 255 / 63;
      const b: number = (v & 31) * 255 / 31;
      out[Math.floor(y / cell) * THUMB + Math.floor(x / cell)] += 0.299 * r + 0.587 * g + 0.114 * b;
    }
  }
  for (let i = 0; i < out.length; i++) {
    out[i] /= cell * cell;
  }
  return out;
}

function thumbDiff(a: Float32Array, b: Float32Array): number {
  let sum: number = 0;
  for (let i = 0; i < a.length; i++) {
    sum += Math.abs(a[i] - b[i]);
  }
  return sum / a.length;
}

/**
 * 找首尾最接近的一段（视频、动态照片做成循环用）：整段本来就首尾相接时用整段；
 * 否则在所有「第 i 帧 ≈ 第 j 帧」里找差异最小的，循环段为 i..j-1，至少 minFrames 帧。
 * 差异相近时取更长的一段。帧太少返回 null。
 */
export function findLoop(frames: Uint16Array[], minFrames: number): LoopPick | null {
  const n: number = frames.length;
  const min: number = Math.max(2, minFrames);
  if (n < min + 1) {
    return null;
  }
  const thumbs: Float32Array[] = frames.map((f: Uint16Array) => thumb(f));
  let adj: number = 0;
  for (let i = 0; i + 1 < n; i++) {
    adj += thumbDiff(thumbs[i], thumbs[i + 1]);
  }
  const typical: number = adj / Math.max(1, n - 1);
  // 整段本来就首尾相接（最后一帧到第一帧的变化和相邻帧差不多）：整段就是最长、最好的循环
  if (thumbDiff(thumbs[n - 1], thumbs[0]) <= typical * 1.2) {
    const whole = new LoopPick();
    whole.start = 0;
    whole.end = n - 1;
    whole.seam = 0;
    whole.typical = typical;
    return whole;
  }
  let best: LoopPick | null = null;
  for (let i = 0; i + min < n; i++) {
    for (let j = i + min; j < n; j++) {
      const seam: number = thumbDiff(thumbs[i], thumbs[j]);
      // 差异小于 0.5 视为一样，取更长的
      if (best === null || seam < best.seam - 0.5 || (Math.abs(seam - best.seam) <= 0.5 && j - 1 - i > best.end - best.start)) {
        const p = new LoopPick();
        p.start = i;
        p.end = j - 1;
        p.seam = seam;
        best = p;
      }
    }
  }
  if (best !== null) {
    best.typical = typical;
  }
  return best;
}

/** 播放顺序：start..end；来回播放时再倒着回到 start+1（首尾不重复） */
export function playOrder(start: number, end: number, pingpong: boolean): number[] {
  const out: number[] = [];
  for (let i = start; i <= end; i++) {
    out.push(i);
  }
  if (pingpong) {
    for (let i = end - 1; i > start; i--) {
      out.push(i);
    }
  }
  return out;
}

/** 按时间取帧：每帧停留 durations[i] 毫秒，循环播放；at(elapsed) 返回该显示第几项 */
export class Timeline {
  private ends: number[] = [];
  total: number = 0;

  constructor(durations: number[]) {
    let acc: number = 0;
    for (let i = 0; i < durations.length; i++) {
      acc += Math.max(1, durations[i]);
      this.ends.push(acc);
    }
    this.total = acc;
  }

  /** 第 i 项在时间轴上的起点（毫秒） */
  startOf(i: number): number {
    return i <= 0 || this.ends.length === 0 ? 0 : this.ends[Math.min(i, this.ends.length) - 1];
  }

  at(elapsed: number): number {
    if (this.ends.length === 0 || this.total <= 0) {
      return 0;
    }
    const t: number = ((elapsed % this.total) + this.total) % this.total;
    let lo: number = 0;
    let hi: number = this.ends.length - 1;
    while (lo < hi) {
      const mid: number = (lo + hi) >> 1;
      if (this.ends[mid] > t) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }
}
