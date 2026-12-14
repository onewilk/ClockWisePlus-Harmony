import { FaceBackground, SIDE, quantize } from './CustomFace';

/** 背景最多 256 种颜色（.cwf 的调色板） */
export const MAX_COLORS: number = 256;
const COUNT: number = SIDE * SIDE;

function expand5(v: number): number {
  return (v << 3) | (v >> 2);
}

function expand6(v: number): number {
  return (v << 2) | (v >> 4);
}

/**
 * 64×64 的像素画，每个像素是 RGB565（和时钟一致）。
 * 手绘编辑器和小艺 Skill 都用它：画好后 toBackground() 转成 .cwf 的 256 色调色板 + 索引。
 */
export class PixelCanvas {
  px: Uint16Array = new Uint16Array(COUNT);

  static fromBackground(bg: FaceBackground): PixelCanvas {
    const c = new PixelCanvas();
    for (let i = 0; i < COUNT; i++) {
      c.px[i] = bg.palette[bg.pixels[i]];
    }
    return c;
  }

  static filled(color: number): PixelCanvas {
    const c = new PixelCanvas();
    c.px.fill(color & 0xffff);
    return c;
  }

  copy(): PixelCanvas {
    const c = new PixelCanvas();
    c.px.set(this.px);
    return c;
  }

  equals(o: PixelCanvas): boolean {
    for (let i = 0; i < COUNT; i++) {
      if (this.px[i] !== o.px[i]) {
        return false;
      }
    }
    return true;
  }

  static inside(x: number, y: number): boolean {
    return x >= 0 && y >= 0 && x < SIDE && y < SIDE;
  }

  get(x: number, y: number): number {
    return PixelCanvas.inside(x, y) ? this.px[y * SIDE + x] : 0;
  }

  set(x: number, y: number, color: number): void {
    if (PixelCanvas.inside(x, y)) {
      this.px[y * SIDE + x] = color;
    }
  }

  /** 以 (x, y) 为中心画一个 size×size 的方块（size 为 1 时就是一个像素） */
  dot(x: number, y: number, color: number, size: number = 1): void {
    const s: number = Math.max(1, Math.floor(size));
    const x0: number = x - Math.floor((s - 1) / 2);
    const y0: number = y - Math.floor((s - 1) / 2);
    for (let dy = 0; dy < s; dy++) {
      for (let dx = 0; dx < s; dx++) {
        this.set(x0 + dx, y0 + dy, color);
      }
    }
  }

  /** 以 (x, y) 为中心、size×size 的方块恢复成 src 里同位置的像素（橡皮擦回原图） */
  restoreDot(x: number, y: number, src: PixelCanvas, size: number = 1): void {
    const s: number = Math.max(1, Math.floor(size));
    const x0: number = x - Math.floor((s - 1) / 2);
    const y0: number = y - Math.floor((s - 1) / 2);
    for (let dy = 0; dy < s; dy++) {
      for (let dx = 0; dx < s; dx++) {
        if (PixelCanvas.inside(x0 + dx, y0 + dy)) {
          this.set(x0 + dx, y0 + dy, src.get(x0 + dx, y0 + dy));
        }
      }
    }
  }

  /** 沿直线恢复成 src 的像素 */
  restoreLine(x0: number, y0: number, x1: number, y1: number, src: PixelCanvas, size: number = 1): void {
    PixelCanvas.walkLine(x0, y0, x1, y1, (x: number, y: number) => {
      this.restoreDot(x, y, src, size);
    });
  }

  /** Bresenham 直线，两端都包含 */
  line(x0: number, y0: number, x1: number, y1: number, color: number, size: number = 1): void {
    PixelCanvas.walkLine(x0, y0, x1, y1, (x: number, y: number) => {
      this.dot(x, y, color, size);
    });
  }

  /** 是否整幅只有一种颜色 c */
  isAll(c: number): boolean {
    for (let i = 0; i < COUNT; i++) {
      if (this.px[i] !== c) {
        return false;
      }
    }
    return true;
  }

  private static walkLine(x0: number, y0: number, x1: number, y1: number, fn: (x: number, y: number) => void): void {
    let x: number = Math.round(x0);
    let y: number = Math.round(y0);
    const tx: number = Math.round(x1);
    const ty: number = Math.round(y1);
    const dx: number = Math.abs(tx - x);
    const dy: number = -Math.abs(ty - y);
    const sx: number = x < tx ? 1 : -1;
    const sy: number = y < ty ? 1 : -1;
    let err: number = dx + dy;
    for (let guard = 0; guard < 4 * SIDE * SIDE; guard++) {
      fn(x, y);
      if (x === tx && y === ty) {
        break;
      }
      const e2: number = 2 * err;
      if (e2 >= dy) {
        err += dy;
        x += sx;
      }
      if (e2 <= dx) {
        err += dx;
        y += sy;
      }
    }
  }

  /** 矩形：filled 为 false 时只画边框 */
  rect(x0: number, y0: number, x1: number, y1: number, color: number, filled: boolean, size: number = 1): void {
    const l: number = Math.min(x0, x1);
    const r: number = Math.max(x0, x1);
    const t: number = Math.min(y0, y1);
    const b: number = Math.max(y0, y1);
    if (filled) {
      for (let y = t; y <= b; y++) {
        for (let x = l; x <= r; x++) {
          this.set(x, y, color);
        }
      }
      return;
    }
    this.line(l, t, r, t, color, size);
    this.line(r, t, r, b, color, size);
    this.line(r, b, l, b, color, size);
    this.line(l, b, l, t, color, size);
  }

  /** 椭圆（外接矩形内），filled 为 false 时只画轮廓 */
  ellipse(x0: number, y0: number, x1: number, y1: number, color: number, filled: boolean, size: number = 1): void {
    const l: number = Math.min(x0, x1);
    const r: number = Math.max(x0, x1);
    const t: number = Math.min(y0, y1);
    const b: number = Math.max(y0, y1);
    const cx: number = (l + r) / 2;
    const cy: number = (t + b) / 2;
    const rx: number = (r - l) / 2 + 0.5;
    const ry: number = (b - t) / 2 + 0.5;
    for (let y = t; y <= b; y++) {
      for (let x = l; x <= r; x++) {
        const nx: number = (x - cx) / rx;
        const ny: number = (y - cy) / ry;
        const d: number = nx * nx + ny * ny;
        if (d > 1) {
          continue;
        }
        if (filled) {
          this.set(x, y, color);
          continue;
        }
        // 轮廓：四邻域里有一个在椭圆外就是边
        const out = (px: number, py: number): boolean => {
          const ax: number = (px - cx) / rx;
          const ay: number = (py - cy) / ry;
          return ax * ax + ay * ay > 1;
        };
        if (out(x - 1, y) || out(x + 1, y) || out(x, y - 1) || out(x, y + 1)) {
          this.dot(x, y, color, size);
        }
      }
    }
  }

  /** 油漆桶：把和 (x, y) 同色、四邻接的一片改成 color */
  fill(x: number, y: number, color: number): void {
    if (!PixelCanvas.inside(x, y)) {
      return;
    }
    const target: number = this.px[y * SIDE + x];
    if (target === color) {
      return;
    }
    const stack: number[] = [y * SIDE + x];
    while (stack.length > 0) {
      const i: number = stack.pop() as number;
      if (this.px[i] !== target) {
        continue;
      }
      this.px[i] = color;
      const cx: number = i % SIDE;
      const cy: number = Math.floor(i / SIDE);
      if (cx > 0) {
        stack.push(i - 1);
      }
      if (cx < SIDE - 1) {
        stack.push(i + 1);
      }
      if (cy > 0) {
        stack.push(i - SIDE);
      }
      if (cy < SIDE - 1) {
        stack.push(i + SIDE);
      }
    }
  }

  /** 左右镜像的 x */
  static mirrorX(x: number): number {
    return SIDE - 1 - x;
  }

  /** 把图里所有 from 色换成 to 色，返回改了多少个像素 */
  replaceColor(from: number, to: number): number {
    if (from === to) {
      return 0;
    }
    let n: number = 0;
    for (let i = 0; i < COUNT; i++) {
      if (this.px[i] === from) {
        this.px[i] = to;
        n++;
      }
    }
    return n;
  }

  /**
   * 减少颜色：按像素数加权的中位切分，把相近的颜色合并成最多 target 种（拼豆图纸「合并相近色」那样）。
   * 每组换成组内的加权平均色。颜色本来就不多于 target 时不变。
   */
  reduceColors(target: number): void {
    const counts: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < COUNT; i++) {
      counts.set(this.px[i], (counts.get(this.px[i]) ?? 0) + 1);
    }
    const map: Map<number, number> | null = reducePalette(counts, target);
    if (map === null) {
      return;
    }
    for (let i = 0; i < COUNT; i++) {
      this.px[i] = map.get(this.px[i]) ?? this.px[i];
    }
  }

  /** 用到的颜色，按像素数从多到少 */
  colors(): number[] {
    const counts: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < COUNT; i++) {
      const c: number = this.px[i];
      counts.set(c, (counts.get(c) ?? 0) + 1);
    }
    return Array.from(counts.keys()).sort((a: number, b: number) => (counts.get(b) as number) - (counts.get(a) as number));
  }

  colorCount(): number {
    return new Set<number>(Array.from(this.px)).size;
  }

  /** 转成 .cwf 背景：不超过 256 色时原样保留，超过时按时钟编辑器的方法量化 */
  toBackground(): FaceBackground {
    const bg = new FaceBackground();
    const index: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < COUNT; i++) {
      const c: number = this.px[i];
      let k: number | undefined = index.get(c);
      if (k === undefined) {
        if (index.size >= MAX_COLORS) {
          return quantize(this.toRgba());
        }
        k = index.size;
        index.set(c, k);
        bg.palette[k] = c;
      }
      bg.pixels[i] = k;
    }
    return bg;
  }

  toRgba(): Uint8ClampedArray {
    const out = new Uint8ClampedArray(COUNT * 4);
    for (let i = 0; i < COUNT; i++) {
      const v: number = this.px[i];
      out[i * 4] = expand5(v >>> 11);
      out[i * 4 + 1] = expand6((v >>> 5) & 63);
      out[i * 4 + 2] = expand5(v & 31);
      out[i * 4 + 3] = 255;
    }
    return out;
  }
}

/**
 * 按像素数加权的中位切分：把 counts（RGB565 颜色 → 像素数）里的颜色合并成最多 target 种，
 * 每组换成组内的加权平均色。返回「原颜色 → 新颜色」；颜色本来就不多于 target 时返回 null（不用改）。
 * 手绘的「颜色精简」和时钟动画（多帧共用一套颜色，播放时不闪）都用它。
 */
export function reducePalette(counts: Map<number, number>, target: number): Map<number, number> | null {
  if (counts.size <= target || target < 1) {
    return null;
  }
  const all: ColorBin[] = [];
  counts.forEach((n: number, c: number) => {
    all.push(new ColorBin(c, n));
  });
  let boxes: ColorBin[][] = [all];
  while (boxes.length < target) {
    // 挑「颜色跨度 × 像素数」最大、还能再分的一组，沿跨度最大的通道从加权中位处切开
    let best: number = -1;
    let bestScore: number = -1;
    for (let i = 0; i < boxes.length; i++) {
      if (boxes[i].length < 2) {
        continue;
      }
      const score: number = binSpan(boxes[i]).span * binWeight(boxes[i]);
      if (score > bestScore) {
        bestScore = score;
        best = i;
      }
    }
    if (best < 0) {
      break;
    }
    const box: ColorBin[] = boxes[best];
    const ch: number = binSpan(box).channel;
    box.sort((a: ColorBin, b: ColorBin) => a.channel(ch) - b.channel(ch));
    const half: number = binWeight(box) / 2;
    let acc: number = 0;
    let cut: number = 1;
    for (let i = 0; i < box.length - 1; i++) {
      acc += box[i].count;
      if (acc >= half) {
        cut = i + 1;
        break;
      }
    }
    boxes.splice(best, 1, box.slice(0, cut), box.slice(cut));
    boxes = boxes.filter((b: ColorBin[]) => b.length > 0);
  }
  const map: Map<number, number> = new Map<number, number>();
  for (let i = 0; i < boxes.length; i++) {
    let r: number = 0;
    let g: number = 0;
    let b: number = 0;
    const w: number = binWeight(boxes[i]);
    for (let k = 0; k < boxes[i].length; k++) {
      const e: ColorBin = boxes[i][k];
      r += e.r * e.count;
      g += e.g * e.count;
      b += e.b * e.count;
    }
    const c: number = ((Math.round(r / w) >> 3) << 11) | ((Math.round(g / w) >> 2) << 5) | (Math.round(b / w) >> 3);
    for (let k = 0; k < boxes[i].length; k++) {
      map.set(boxes[i][k].color, c);
    }
  }
  return map;
}

/** 减少颜色用：一种颜色和它的像素数 */
class ColorBin {
  color: number;
  count: number;
  r: number;
  g: number;
  b: number;

  constructor(color: number, count: number) {
    this.color = color;
    this.count = count;
    this.r = expand5(color >>> 11);
    this.g = expand6((color >>> 5) & 63);
    this.b = expand5(color & 31);
  }

  channel(i: number): number {
    return i === 0 ? this.r : (i === 1 ? this.g : this.b);
  }
}

class BinSpan {
  channel: number = 0;
  span: number = 0;
}

function binSpan(bins: ColorBin[]): BinSpan {
  const out = new BinSpan();
  for (let ch = 0; ch < 3; ch++) {
    let lo: number = 255;
    let hi: number = 0;
    for (let i = 0; i < bins.length; i++) {
      const v: number = bins[i].channel(ch);
      lo = Math.min(lo, v);
      hi = Math.max(hi, v);
    }
    if (hi - lo > out.span) {
      out.span = hi - lo;
      out.channel = ch;
    }
  }
  return out;
}

function binWeight(bins: ColorBin[]): number {
  let w: number = 0;
  for (let i = 0; i < bins.length; i++) {
    w += bins[i].count;
  }
  return w;
}

/** 撤销 / 重做：每笔画开始前存一份快照 */
export class PixelHistory {
  private undoStack: PixelCanvas[] = [];
  private redoStack: PixelCanvas[] = [];
  private limit: number;

  constructor(limit: number = 100) {
    this.limit = limit;
  }

  push(before: PixelCanvas): void {
    this.undoStack.push(before.copy());
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    this.redoStack = [];
  }

  /** 去掉最后一份快照（这一笔什么都没改时） */
  drop(): void {
    this.undoStack.pop();
  }

  canUndo(): boolean {
    return this.undoStack.length > 0;
  }

  canRedo(): boolean {
    return this.redoStack.length > 0;
  }

  undo(current: PixelCanvas): PixelCanvas | null {
    const prev: PixelCanvas | undefined = this.undoStack.pop();
    if (prev === undefined) {
      return null;
    }
    this.redoStack.push(current.copy());
    return prev;
  }

  redo(current: PixelCanvas): PixelCanvas | null {
    const next: PixelCanvas | undefined = this.redoStack.pop();
    if (next === undefined) {
      return null;
    }
    this.undoStack.push(current.copy());
    return next;
  }
}

/** 手绘调色板（RGB 0xRRGGBB），按色相排好，LED 上显示效果比较好的颜色 */
export const PAINT_COLORS: number[] = [
  0x000000, 0x404040, 0x808080, 0xc0c0c0, 0xffffff,
  0x7a1f1f, 0xe02020, 0xff6a5a, 0xff9e9e,
  0x7a3d00, 0xff7a00, 0xffad5a,
  0x806a00, 0xffd000, 0xfff27a,
  0x1f6b1f, 0x20c040, 0x7ae87a,
  0x00706b, 0x00d0c0, 0x8af0e8,
  0x0b2a7a, 0x2060ff, 0x6aa8ff, 0xaed4ff,
  0x4a1f80, 0x9040ff, 0xc8a0ff,
  0x80104a, 0xff3fa0, 0xffa8d4,
  0x5a3a20, 0xa06a40, 0xe8c090
];
