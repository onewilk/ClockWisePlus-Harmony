import { tr } from '../common/I18n';

/**
 * 自定义表盘文件（.cwf）：编解码、照片量化、时间排版与动画渲染。
 *
 * 移植自时钟固件自带编辑器（topyuan.top/clock/custom-clockface-v1.js），
 * 渲染用的整数运算、RGB565 混色与固件一致，预览即时钟上的实际效果。
 *
 * 文件结构（多字节字段均为小端）：
 *   0   'C' 'W' 'F' 版本('4'/'5')  布局  字体  动画  底板样式
 *   8   调色板 256 × RGB565
 *   520 像素 64 × 64 调色板索引
 *   4616 时间中心 x、y，文字颜色、底板颜色（RGB565）
 *   4622 动画颜色（仅 v5）
 *   末尾 CRC32
 */

export const SIDE: number = 64;
const PALETTE_OFFSET: number = 8;
const PIXELS_OFFSET: number = PALETTE_OFFSET + 512;
const APPEARANCE_OFFSET: number = PIXELS_OFFSET + SIDE * SIDE;
const ANIMATION_COLOR_OFFSET: number = APPEARANCE_OFFSET + 6;
export const CWF4_SIZE: number = ANIMATION_COLOR_OFFSET + 4;
export const CWF5_SIZE: number = ANIMATION_COLOR_OFFSET + 6;
/** 时钟导入页接受的文件大小 */
export const PACKAGE_SIZES: number[] = [4620, 4624, 4626, 4628];

export const LAYOUT_ONE_ROW: number = 0;
export const LAYOUT_TWO_ROWS: number = 2;
export const BACKING_LARGE: number = 1;
export const BACKING_SMALL: number = 3;
export const BACKING_OFF: number = 0;

export const EFFECT_NONE: number = 0;
const EFFECT_STARS: number = 1;
const EFFECT_SNOW: number = 2;
const EFFECT_BORDER: number = 3;
const EFFECT_METEOR: number = 5;
const EFFECT_RIPPLE: number = 6;
const EFFECT_AURORA: number = 7;
const EFFECT_HEART: number = 8;
export const DEFAULT_EFFECT_COLORS: number[] = [0, 0xffff, 0xe7ff, 0x66ff, 0, 0x76df, 0x669f, 0x6754, 0xfc35];

export const SAMPLE_TIMES: string[] = ['08:08', '23:59'];
const NEXT_SAMPLE_TIMES: string[] = ['08:09', '00:00'];
const ANIMATION_CYCLE: number = 3600;
const ROLL_DURATION: number = 420;
const EMPTY_BACKGROUND: number = 0x1923;

export class NamedValue {
  name: string;
  value: number;

  constructor(name: string, value: number) {
    this.name = name;
    this.value = value;
  }
}

export function layoutOptions(): NamedValue[] {
  return [new NamedValue(tr('face_layout_one'), LAYOUT_ONE_ROW), new NamedValue(tr('face_layout_two'), LAYOUT_TWO_ROWS)];
}
export function backingOptions(): NamedValue[] {
  return [
    new NamedValue(tr('face_backing_large'), BACKING_LARGE), new NamedValue(tr('face_backing_small'), BACKING_SMALL), new NamedValue(tr('common_off'), BACKING_OFF)
  ];
}
export function effectOptions(): NamedValue[] {
  return [
    new NamedValue(tr('face_effect_none'), EFFECT_NONE), new NamedValue(tr('face_effect_stars'), EFFECT_STARS), new NamedValue(tr('face_effect_snow'), EFFECT_SNOW),
    new NamedValue(tr('face_effect_border'), EFFECT_BORDER), new NamedValue(tr('face_effect_meteor'), EFFECT_METEOR), new NamedValue(tr('face_effect_ripple'), EFFECT_RIPPLE),
    new NamedValue(tr('face_effect_aurora'), EFFECT_AURORA), new NamedValue(tr('face_effect_heart'), EFFECT_HEART)
  ];
}
/** 字体名，下标即固件字体编号 */
export function fontNames(): string[] {
  return [tr('face_font_picopixel'), tr('face_font_freesans_bold'), tr('face_font_atari'), tr('face_font_pixel8'), tr('face_font_pixel7'),
    tr('face_font_transformer'), tr('face_font_freesans_bold_italic'), tr('face_font_classic')];
}
/** 预设颜色（与时钟编辑器一致） */
export function presetColors(): NamedValue[] {
  return [
    new NamedValue(tr('color_white'), 0xffffff), new NamedValue(tr('color_black'), 0x000000), new NamedValue(tr('color_yellow'), 0xffde59),
    new NamedValue(tr('color_orange'), 0xff893b), new NamedValue(tr('color_red'), 0xff5768), new NamedValue(tr('color_pink'), 0xff86d2),
    new NamedValue(tr('color_mint'), 0x59e6a2), new NamedValue(tr('color_cyan'), 0x4de8ff), new NamedValue(tr('color_blue'), 0x6491ff),
    new NamedValue(tr('color_lavender'), 0xb595ff)
  ];
}

export class Glyph {
  w: number;
  off: number;
  rows: number[];

  constructor(w: number, off: number, rows: number[]) {
    this.w = w;
    this.off = off;
    this.rows = rows;
  }
}

function g(w: number, off: number, rows: number[]): Glyph {
  return new Glyph(w, off, rows);
}

/** 8 种时间字体的数字字形（ASCII 0~9 和冒号），按固件字体编号排列：宽度、基线偏移、每行位图 */
export const GLYPHS: Array<Array<Glyph | null>> = [
  [
    g(3, -4, [2,5,5,5,2]),
    g(2, -4, [1,3,1,1,1]),
    g(3, -4, [6,1,2,4,7]),
    g(3, -4, [6,1,2,1,6]),
    g(3, -4, [4,5,7,1,1]),
    g(3, -4, [7,4,6,1,6]),
    g(3, -4, [2,4,6,5,2]),
    g(3, -4, [7,1,2,4,4]),
    g(3, -4, [2,5,2,5,2]),
    g(3, -4, [2,5,3,1,2]),
    g(1, -3, [1,0,1])
  ],
  [
    g(9, -12, [124,254,238,455,455,455,455,455,455,455,238,254,124]),
    g(5, -12, [1,3,31,31,7,7,7,7,7,7,7,7,7]),
    g(9, -12, [124,254,455,455,7,7,14,28,56,112,224,255,255]),
    g(8, -12, [60,127,231,231,7,12,14,7,7,231,231,126,60]),
    g(8, -12, [14,30,30,46,46,78,78,142,255,255,14,14,14]),
    g(9, -12, [254,254,128,384,444,510,463,7,7,7,399,510,248]),
    g(9, -12, [124,254,231,448,476,510,495,455,455,455,239,254,124]),
    g(9, -12, [511,511,7,14,12,28,24,56,56,48,112,112,112]),
    g(10, -12, [252,510,911,903,911,252,510,975,903,903,975,510,252]),
    g(9, -12, [124,254,494,455,455,455,495,255,119,7,462,254,120]),
    g(3, -8, [7,7,0,0,0,0,0,7,7])
  ],
  [
    g(7, -6, [127,127,127,127,99,99,127,127,127,127,127]),
    g(7, -6, [28,28,124,124,28,28,28,28,127,127,127]),
    g(7, -6, [127,127,3,3,127,127,120,120,127,127,127]),
    g(7, -6, [127,127,15,15,127,127,15,15,127,127,127]),
    g(7, -6, [99,99,127,127,127,127,3,3,3,3,3]),
    g(7, -6, [127,127,120,120,127,127,3,3,127,127,127]),
    g(7, -6, [127,127,96,96,127,127,127,103,103,127,127]),
    g(7, -6, [127,127,127,127,3,3,3,3,3,3,3]),
    g(7, -7, [0,127,127,99,99,127,127,99,99,127,127,127]),
    g(7, -6, [127,127,115,115,127,127,127,3,3,127,127,0]),
    g(2, -4, [3,3,0,0,0,3,3])
  ],
  [
    g(10, -13, [252,510,903,771,783,799,827,883,995,963,771,903,510,252]),
    g(6, -13, [12,28,60,60,12,12,12,12,12,12,12,12,63,63]),
    g(10, -13, [252,510,903,771,3,7,254,508,896,768,768,768,1023,1023]),
    g(10, -13, [252,510,775,771,3,7,62,62,7,3,771,775,510,252]),
    g(10, -13, [12,28,60,124,236,460,908,780,1023,1023,12,12,12,12]),
    g(10, -13, [1023,1023,768,768,1020,1022,7,3,3,3,771,903,510,252]),
    g(10, -13, [252,510,903,771,768,768,1020,1022,775,771,771,903,510,252]),
    g(10, -13, [1023,1023,3,3,7,14,28,56,48,48,48,48,48,48]),
    g(10, -13, [252,510,903,771,771,903,510,510,903,771,771,903,510,252]),
    g(10, -13, [252,510,903,771,771,899,511,255,3,3,771,903,510,252]),
    g(2, -10, [3,3,0,0,0,0,0,3,3])
  ],
  [
    g(5, -8, [14,17,17,17,17,17,17,17,14]),
    g(3, -8, [2,6,2,2,2,2,2,2,7]),
    g(5, -8, [14,17,1,1,2,4,8,16,31]),
    g(5, -8, [14,17,1,6,1,1,1,17,14]),
    g(4, -8, [1,9,9,9,9,15,1,1,1]),
    g(5, -8, [15,16,16,30,1,1,1,17,14]),
    g(5, -8, [14,17,16,30,17,17,17,17,14]),
    g(5, -8, [30,1,1,1,2,4,4,4,4]),
    g(5, -8, [14,17,17,17,14,17,17,17,14]),
    g(5, -8, [14,17,17,17,15,1,1,17,14]),
    g(1, -5, [1,0,0,0,0,1])
  ],
  [
    g(6, -7, [30,51,55,59,51,51,30]),
    g(6, -7, [12,28,12,12,12,12,63]),
    g(6, -7, [30,51,3,14,24,51,63]),
    g(6, -7, [30,51,3,14,3,51,30]),
    g(6, -7, [14,30,54,54,63,63,6]),
    g(6, -7, [63,48,62,3,3,51,30]),
    g(6, -7, [30,51,48,62,51,51,30]),
    g(6, -7, [63,51,3,6,12,12,12]),
    g(6, -7, [30,51,51,30,51,51,30]),
    g(6, -7, [30,51,51,31,3,51,30]),
    null
  ],
  [
    g(10, -12, [60,126,231,455,455,455,903,910,910,910,924,1016,240]),
    g(7, -12, [2,14,126,126,14,12,12,28,28,28,24,24,56]),
    g(11, -12, [124,511,455,903,7,14,30,56,240,448,896,2044,2044]),
    g(11, -12, [126,511,455,903,14,60,126,14,14,1806,1820,2040,496]),
    g(10, -11, [15,14,22,46,78,206,396,1022,1022,28,24,24]),
    g(11, -12, [127,255,192,192,444,510,910,14,14,1804,1820,2040,496]),
    g(10, -12, [60,126,231,448,508,510,974,910,910,908,924,504,240]),
    g(10, -12, [511,511,6,12,24,56,112,96,224,192,448,384,384]),
    g(11, -12, [124,255,455,455,462,252,508,910,1806,1806,1820,2044,496]),
    g(11, -12, [124,254,455,903,903,903,911,1022,494,12,1820,2040,992]),
    g(4, -8, [7,7,0,0,0,0,0,14,14])
  ],
  [
    g(6, 0, [28,34,38,42,50,34,28,0]),
    g(6, 0, [8,24,8,8,8,8,28,0]),
    g(6, 0, [28,34,2,28,32,32,62,0]),
    g(6, 0, [62,2,4,12,2,34,28,0]),
    g(6, 0, [4,12,20,36,62,4,4,0]),
    g(6, 0, [62,32,60,2,2,34,28,0]),
    g(6, 0, [14,16,32,60,34,34,28,0]),
    g(6, 0, [62,2,2,4,8,16,32,0]),
    g(6, 0, [28,34,34,28,34,34,28,0]),
    g(6, 0, [28,34,34,30,2,4,56,0]),
    g(6, 0, [0,0,8,0,8,0,0,0])
  ]
];

class BlankEdges {
  top: number;
  right: number;
  bottom: number;

  constructor(top: number, right: number, bottom: number) {
    this.top = top;
    this.right = right;
    this.bottom = bottom;
  }
}

const NO_BLANK: BlankEdges = new BlankEdges(0, 0, 0);

/** 部分字体字形四周自带空白，开底板时扣掉 */
function fontBlankEdges(fontId: number): BlankEdges | undefined {
  if (fontId === 2) {
    return new BlankEdges(1, 0, 1); // Atari
  }
  if (fontId === 7) {
    return new BlankEdges(0, 1, 1); // Classic LED
  }
  return undefined;
}

class FontMetrics {
  top: number = 0;
  height: number = 0;
  digitWidth: number = 0;
  colonWidth: number = 1;
}

const FONT_METRICS: FontMetrics[] = GLYPHS.map((table: Array<Glyph | null>) => {
  const m = new FontMetrics();
  let top: number = 0;
  let bottom: number = 0;
  for (let i = 0; i < table.length; i++) {
    const gl: Glyph | null = table[i];
    if (gl !== null) {
      top = Math.min(top, gl.off);
      bottom = Math.max(bottom, gl.off + gl.rows.length);
    }
  }
  let digit: number = 0;
  for (let i = 0; i < 10; i++) {
    const gl: Glyph | null = table[i];
    if (gl !== null) {
      digit = Math.max(digit, gl.w);
    }
  }
  m.top = top;
  m.height = bottom - top;
  m.digitWidth = digit;
  const colon: Glyph | null = table[10];
  m.colonWidth = colon !== null ? colon.w : 1;
  return m;
});

/** 字体选项的顺序：按字高、字宽从小到大（与时钟编辑器一致），第一个是默认字体 */
export const FONT_ORDER: number[] = FONT_METRICS.map((m: FontMetrics, i: number) => i).sort((a: number, b: number) =>
  FONT_METRICS[a].height - FONT_METRICS[b].height || FONT_METRICS[a].digitWidth - FONT_METRICS[b].digitWidth);

// ---- 颜色 ----

export function pack565(r: number, gr: number, b: number): number {
  return ((r >> 3) << 11) | ((gr >> 2) << 5) | (b >> 3);
}

function expand5(v: number): number {
  return (v << 3) | (v >> 2);
}

function expand6(v: number): number {
  return (v << 2) | (v >> 4);
}

/** 0xRRGGBB -> RGB565 */
export function rgbTo565(rgb: number): number {
  return pack565((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255);
}

/** RGB565 -> 0xRRGGBB（按固件的位扩展） */
export function c565ToRgb(v: number): number {
  return (expand5(v >> 11) << 16) | (expand6((v >> 5) & 63) << 8) | expand5(v & 31);
}

export function c565ToCss(v: number): string {
  const hex: string = c565ToRgb(v).toString(16);
  return '#' + '000000'.substring(hex.length) + hex;
}

/** 自动对比的底板颜色：亮字配黑底、暗字配白底 */
export function contrastColor(ink: number): number {
  const r: number = Math.floor((ink >> 11) * 255 / 31);
  const gr: number = Math.floor(((ink >> 5) & 63) * 255 / 63);
  const b: number = Math.floor((ink & 31) * 255 / 31);
  return r * 299 + gr * 587 + b * 114 >= 128000 ? 0 : 0xffff;
}

function blendColor(a: number, b: number, alpha: number): number {
  const mix = (start: number, end: number): number => Math.round((start * (255 - alpha) + end * alpha) / 255);
  return (mix(a >>> 11, b >>> 11) << 11) | (mix((a >>> 5) & 63, (b >>> 5) & 63) << 5) | mix(a & 31, b & 31);
}

// ---- 表盘数据 ----

/** 背景照片：256 色调色板 + 64×64 索引 */
export class FaceBackground {
  palette: Uint16Array = new Uint16Array(256);
  pixels: Uint8Array = new Uint8Array(SIDE * SIDE);
}

/** 表盘设计。颜色用 RGB565；*Default / backingAuto 为 true 时用默认色 */
export class FaceDesign {
  background: FaceBackground | null = null;
  layoutId: number = LAYOUT_ONE_ROW;
  fontId: number = FONT_ORDER[0];
  ink: number = 0xffff;
  inkDefault: boolean = true;
  backingStyle: number = BACKING_SMALL;
  backingInk: number = 0;
  backingAuto: boolean = true;
  effect: number = EFFECT_NONE;
  effectInk: number = 0;
  effectDefault: boolean = true;
  /** 时间区域中心，排版时会被夹到屏幕内 */
  x: number = SIDE / 2;
  y: number = SIDE / 2;

  inkValue(): number {
    return this.inkDefault ? 0xffff : this.ink;
  }

  backingValue(): number {
    return this.backingAuto ? contrastColor(this.inkValue()) : this.backingInk;
  }

  effectValue(): number {
    return this.effect !== EFFECT_NONE && !this.effectDefault ? this.effectInk : DEFAULT_EFFECT_COLORS[this.effect];
  }

  /** 是否要用 v5 格式（新动画或自定义动画颜色） */
  needsCwf5(): boolean {
    return this.effect > EFFECT_BORDER || this.effectValue() !== DEFAULT_EFFECT_COLORS[this.effect];
  }
}

// ---- CRC32 ----

export function crc32(bytes: Uint8Array, length: number): number {
  let crc: number = 0xffffffff;
  for (let i = 0; i < length; i++) {
    crc ^= bytes[i];
    for (let bit = 0; bit < 8; bit++) {
      crc = (crc >>> 1) ^ ((crc & 1) !== 0 ? 0xedb88320 : 0);
    }
  }
  return (~crc) >>> 0;
}

// ---- 编码 / 解码 ----

/** 生成 .cwf。调用前要先 layoutTime() 一次，保证时间位置已经夹到屏幕内 */
export function encodeFace(d: FaceDesign): Uint8Array {
  const bg: FaceBackground = d.background !== null ? d.background : new FaceBackground();
  const v5: boolean = d.needsCwf5();
  const bytes = new Uint8Array(v5 ? CWF5_SIZE : CWF4_SIZE);
  const view = new DataView(bytes.buffer);
  bytes.set([67, 87, 70, v5 ? 53 : 52, d.layoutId, d.fontId, d.effect, d.backingStyle]);
  for (let i = 0; i < 256; i++) {
    view.setUint16(PALETTE_OFFSET + i * 2, bg.palette[i], true);
  }
  bytes.set(bg.pixels, PIXELS_OFFSET);
  bytes[APPEARANCE_OFFSET] = d.x;
  bytes[APPEARANCE_OFFSET + 1] = d.y;
  view.setUint16(APPEARANCE_OFFSET + 2, d.inkValue(), true);
  view.setUint16(APPEARANCE_OFFSET + 4, d.backingValue(), true);
  if (v5) {
    view.setUint16(ANIMATION_COLOR_OFFSET, d.effectValue(), true);
  }
  const at: number = bytes.length - 4;
  view.setUint32(at, crc32(bytes, at), true);
  return bytes;
}

export class DecodedFace {
  /** 原始文件，导入时原样上传 */
  raw: Uint8Array = new Uint8Array(0);
  design: FaceDesign = new FaceDesign();
  version: number = 0;
  /** v4/v5 才能解析出时间样式；旧格式（CWF1–3）和旧版 8 号字体只预览照片，与时钟编辑器一致 */
  hasAppearance: boolean = false;
}

/** 解析 .cwf；不合法时抛出给用户看的原因 */
export function decodeFace(raw: Uint8Array): DecodedFace {
  if (PACKAGE_SIZES.indexOf(raw.length) < 0) {
    throw new Error(tr('err_face_bad_size'));
  }
  if (raw[0] !== 67 || raw[1] !== 87 || raw[2] !== 70) {
    throw new Error(tr('err_face_invalid'));
  }
  const view = new DataView(raw.buffer, raw.byteOffset, raw.byteLength);
  const at: number = raw.length - 4;
  if (view.getUint32(at, true) !== crc32(raw, at)) {
    throw new Error(tr('err_face_corrupt'));
  }
  const out = new DecodedFace();
  out.raw = raw;
  out.version = raw[3] - 48;
  const bg = new FaceBackground();
  for (let i = 0; i < 256; i++) {
    bg.palette[i] = view.getUint16(PALETTE_OFFSET + i * 2, true);
  }
  bg.pixels.set(raw.subarray(PIXELS_OFFSET, PIXELS_OFFSET + SIDE * SIDE));
  const d: FaceDesign = out.design;
  d.background = bg;
  if (((out.version === 4 && raw.length === CWF4_SIZE) || (out.version === 5 && raw.length === CWF5_SIZE)) &&
    raw[5] < GLYPHS.length) {
    out.hasAppearance = true;
    d.layoutId = raw[4] === LAYOUT_TWO_ROWS ? LAYOUT_TWO_ROWS : LAYOUT_ONE_ROW;
    d.fontId = raw[5];
    d.effect = raw[6] < DEFAULT_EFFECT_COLORS.length ? raw[6] : EFFECT_NONE;
    d.backingStyle = [BACKING_LARGE, BACKING_SMALL, BACKING_OFF].indexOf(raw[7]) >= 0 ? raw[7] : BACKING_SMALL;
    d.x = raw[APPEARANCE_OFFSET];
    d.y = raw[APPEARANCE_OFFSET + 1];
    const ink: number = view.getUint16(APPEARANCE_OFFSET + 2, true);
    const backing: number = view.getUint16(APPEARANCE_OFFSET + 4, true);
    d.inkDefault = ink === 0xffff;
    d.ink = ink;
    d.backingAuto = backing === contrastColor(ink);
    d.backingInk = backing;
    const effectInk: number = out.version === 5 ? view.getUint16(ANIMATION_COLOR_OFFSET, true) :
      DEFAULT_EFFECT_COLORS[d.effect];
    d.effectDefault = effectInk === DEFAULT_EFFECT_COLORS[d.effect];
    d.effectInk = effectInk;
  }
  return out;
}

// ---- 照片量化：中位切分到 256 色 ----

class ColorEntry {
  key: number;
  count: number = 1;
  rgb: number[];

  constructor(key: number) {
    this.key = key;
    this.rgb = [expand5(key >>> 11), expand6((key >>> 5) & 63), expand5(key & 31)];
  }
}

class ColorBox {
  colors: ColorEntry[];
  weight: number = 0;
  channel: number = 0;
  score: number = 0;

  constructor(colors: ColorEntry[]) {
    this.colors = colors;
    const min: number[] = [255, 255, 255];
    const max: number[] = [0, 0, 0];
    for (let i = 0; i < colors.length; i++) {
      const c: ColorEntry = colors[i];
      this.weight += c.count;
      for (let ch = 0; ch < 3; ch++) {
        min[ch] = Math.min(min[ch], c.rgb[ch]);
        max[ch] = Math.max(max[ch], c.rgb[ch]);
      }
    }
    let range: number = -1;
    for (let ch = 0; ch < 3; ch++) {
      const r: number = max[ch] - min[ch];
      if (r > range) {
        range = r;
        this.channel = ch;
      }
    }
    this.score = colors.length > 1 ? range * Math.sqrt(this.weight) : 0;
  }
}

/** rgba：64×64×4 字节 */
export function quantize(rgba: Uint8ClampedArray | Uint8Array): FaceBackground {
  const histogram = new Map<number, ColorEntry>();
  const keys = new Uint16Array(SIDE * SIDE);
  for (let i = 0; i < keys.length; i++) {
    const o: number = i * 4;
    const key: number = pack565(rgba[o], rgba[o + 1], rgba[o + 2]);
    keys[i] = key;
    const hit: ColorEntry | undefined = histogram.get(key);
    if (hit !== undefined) {
      hit.count++;
    } else {
      histogram.set(key, new ColorEntry(key));
    }
  }
  const boxes: ColorBox[] = [new ColorBox(Array.from(histogram.values()))];
  // 每次把颜色最分散的一组按加权中位数切开，直到放进调色板
  while (boxes.length < 256) {
    let best: number = 0;
    for (let i = 1; i < boxes.length; i++) {
      if (boxes[i].score > boxes[best].score) {
        best = i;
      }
    }
    const box: ColorBox = boxes[best];
    if (box.score === 0) {
      break;
    }
    const ch: number = box.channel;
    box.colors.sort((a: ColorEntry, b: ColorEntry) => a.rgb[ch] - b.rgb[ch]);
    let acc: number = 0;
    let split: number = 1;
    while (split < box.colors.length - 1) {
      acc += box.colors[split - 1].count;
      if (acc >= box.weight / 2) {
        break;
      }
      split++;
    }
    boxes[best] = new ColorBox(box.colors.slice(0, split));
    boxes.push(new ColorBox(box.colors.slice(split)));
  }
  const out = new FaceBackground();
  const indexes = new Map<number, number>();
  for (let index = 0; index < boxes.length; index++) {
    const box: ColorBox = boxes[index];
    const sum: number[] = [0, 0, 0];
    for (let i = 0; i < box.colors.length; i++) {
      const c: ColorEntry = box.colors[i];
      indexes.set(c.key, index);
      for (let ch = 0; ch < 3; ch++) {
        sum[ch] += c.rgb[ch] * c.count;
      }
    }
    out.palette[index] = pack565(Math.round(sum[0] / box.weight), Math.round(sum[1] / box.weight),
      Math.round(sum[2] / box.weight));
  }
  for (let i = 0; i < keys.length; i++) {
    const idx: number | undefined = indexes.get(keys[i]);
    out.pixels[i] = idx === undefined ? 0 : idx;
  }
  return out;
}

// ---- 时间排版 ----

export class TimeLayout {
  left: number = 0;
  top: number = 0;
  width: number = 0;
  height: number = 0;
  digitWidth: number = 1;
  colonWidth: number = 1;
  gap: number = 1;
  rowGap: number = 0;
  blank: BlankEdges = NO_BLANK;
  /** 时间（含底板）占用的区域，拖动时用来判断是不是按在时间上 */
  boundsLeft: number = 0;
  boundsTop: number = 0;
  boundsRight: number = 0;
  boundsBottom: number = 0;

  contains(x: number, y: number): boolean {
    return x >= this.boundsLeft && x < this.boundsRight && y >= this.boundsTop && y < this.boundsBottom;
  }
}

function clamp(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

function scaleTo(pixels: number, sourceHeight: number, targetHeight: number): number {
  return Math.round(pixels * targetHeight / sourceHeight);
}

/** 计算时间的大小和位置，并把 d.x / d.y 夹到屏幕内（与固件一致） */
export function layoutTime(d: FaceDesign): TimeLayout {
  const t = new TimeLayout();
  const stacked: boolean = d.layoutId === LAYOUT_TWO_ROWS;
  const m: FontMetrics = FONT_METRICS[d.fontId];
  const small: boolean = d.backingStyle === BACKING_SMALL;
  const marginX: number = small ? 1 : (d.backingStyle !== BACKING_OFF ? 3 : 0);
  const marginY: number = small ? 1 : (d.backingStyle !== BACKING_OFF ? 2 : 0);
  const available: number = SIDE - 2 * marginY;
  const maxHeight: number = stacked ? Math.floor(available / 2) : available;
  let height: number = Math.min(m.height, maxHeight);
  let width: number = 0;
  for (; height > 0; height--) {
    t.digitWidth = Math.max(1, scaleTo(m.digitWidth, m.height, height));
    t.colonWidth = Math.max(1, scaleTo(m.colonWidth, m.height, height));
    t.gap = Math.max(1, scaleTo(1, m.height, height));
    width = stacked ? 2 * t.digitWidth + t.gap : 4 * t.digitWidth + t.colonWidth + 4 * t.gap;
    t.rowGap = stacked ? height + Math.max(1, Math.round(height / 5)) : 0;
    if (width + 2 * marginX <= SIDE && height + t.rowGap <= available) {
      break;
    }
  }
  const groupHeight: number = height + t.rowGap;
  const fb: BlankEdges | undefined = d.backingStyle !== BACKING_OFF ? fontBlankEdges(d.fontId) : undefined;
  t.blank = fb !== undefined ? fb : NO_BLANK;
  const rightMargin: number = marginX - t.blank.right;
  const topMargin: number = marginY - t.blank.top;
  const bottomMargin: number = marginY - t.blank.bottom;
  const left: number = clamp(d.x - Math.floor(width / 2), marginX, SIDE - width - rightMargin);
  const top: number = clamp(d.y - Math.floor(groupHeight / 2), topMargin, SIDE - groupHeight - bottomMargin);
  d.x = left + Math.floor(width / 2);
  d.y = top + Math.floor(groupHeight / 2);
  t.left = left;
  t.top = top;
  t.width = width;
  t.height = height;
  t.boundsLeft = left - marginX;
  t.boundsTop = top - topMargin;
  t.boundsRight = left + width + rightMargin;
  t.boundsBottom = top + groupHeight + bottomMargin;
  return t;
}

// ---- 渲染到 64×64 RGB565 帧 ----

const SINE: number[] = [
  0, 12, 25, 37, 49, 60, 71, 81, 90, 98, 106, 112, 117, 122, 125, 126,
  127, 126, 125, 122, 117, 112, 106, 98, 90, 81, 71, 60, 49, 37, 25, 12,
  0, -12, -25, -37, -49, -60, -71, -81, -90, -98, -106, -112, -117, -122, -125, -126,
  -127, -126, -125, -122, -117, -112, -106, -98, -90, -81, -71, -60, -49, -37, -25, -12
];
const METEOR_STARTS: number[][] = [[0, 6, 6], [1620, 43, 2], [720, 0, 43], [2664, 42, 43]];
const RIPPLE_CENTERS: number[][] = [[0, 18, 48], [1764, 46, 54]];
const HEART_STARTS: number[][] = [[0, 5, 53], [1548, 54, 52], [2592, 13, 61], [828, 46, 62]];
const HEART_ROWS: number[] = [0b01010, 0b11111, 0b11111, 0b01110, 0b00100];

function particleSeed(index: number): number {
  const seed: number = Math.imul(index + 1, 2654435761);
  return (seed ^ (seed >>> 16)) >>> 0;
}

class Frame {
  px: Uint16Array = new Uint16Array(SIDE * SIDE);
  bg: FaceBackground | null = null;
  color: number = 0;

  background(i: number): number {
    return this.bg !== null ? this.bg.palette[this.bg.pixels[i]] : EMPTY_BACKGROUND;
  }

  fillRect(x: number, y: number, w: number, h: number): void {
    const x0: number = Math.max(0, x);
    const y0: number = Math.max(0, y);
    const x1: number = Math.min(SIDE, x + w);
    const y1: number = Math.min(SIDE, y + h);
    for (let yy = y0; yy < y1; yy++) {
      for (let xx = x0; xx < x1; xx++) {
        this.px[yy * SIDE + xx] = this.color;
      }
    }
  }
}

function drawOverlay(f: Frame, t: TimeLayout, effect: number, ink: number, elapsed: number): void {
  const cycleTime: number = Math.floor(elapsed % ANIMATION_CYCLE);
  const pixel = (x: number, y: number, alpha: number): void => {
    if (alpha === 0 || x < 0 || x >= SIDE || y < 0 || y >= SIDE || t.contains(x, y)) {
      return;
    }
    f.px[y * SIDE + x] = blendColor(f.background(y * SIDE + x), ink, alpha);
  };
  if (effect === EFFECT_STARS) {
    for (let i = 0; i < 16; i++) {
      const seed: number = particleSeed(i);
      const x: number = seed & 63;
      const y: number = (seed >>> 6) & 63;
      const phase: number = (Math.floor(elapsed / 110) + (seed >>> 12)) % 24;
      const glow: number = 12 - Math.abs(phase - 12);
      pixel(x, y, glow * 17);
      if (glow >= 10 && i % 4 === 0) {
        pixel(x - 1, y, glow * 7);
        pixel(x + 1, y, glow * 7);
        pixel(x, y - 1, glow * 7);
        pixel(x, y + 1, glow * 7);
      }
    }
  } else if (effect === EFFECT_SNOW) {
    for (let i = 0; i < 20; i++) {
      const seed: number = particleSeed(i);
      const phase: number = (Math.floor(elapsed / 350) + (seed >>> 12)) % 8;
      const drift: number = 2 - Math.abs(phase - 4);
      const x: number = ((seed & 63) + SIDE + drift) % SIDE;
      const y: number = ((seed >>> 6) + Math.floor(elapsed / (82 + (i % 4) * 23))) % SIDE;
      pixel(x, y, 112 + (i % 5) * 22);
      if (i % 7 === 0) {
        pixel(x + 1, y, 82);
      }
    }
  } else if (effect === EFFECT_BORDER) {
    const edge: number = SIDE - 1;
    const loop: number = 4 * edge;
    const head: number = Math.floor(elapsed / 32) % loop;
    for (let tail = 17; tail >= 0; tail--) {
      const step: number = (head + loop - tail) % loop;
      const offset: number = step % edge;
      const side: number = Math.floor(step / edge);
      const x: number = [offset, edge, edge - offset, 0][side];
      const y: number = [0, offset, edge, edge - offset][side];
      const alpha: number = 238 - tail * 12;
      pixel(x, y, alpha);
      pixel(clamp(x, 1, edge - 1), clamp(y, 1, edge - 1), Math.floor(alpha * 2 / 3));
    }
  } else if (effect === EFFECT_METEOR) {
    const duration: number = 1120;
    for (let k = 0; k < METEOR_STARTS.length; k++) {
      const start: number = METEOR_STARTS[k][0];
      const age: number = (cycleTime + ANIMATION_CYCLE - start) % ANIMATION_CYCLE;
      if (age >= duration) {
        continue;
      }
      const headX: number = METEOR_STARTS[k][1] + Math.round(age * 26 / duration);
      const headY: number = METEOR_STARTS[k][2] + Math.round(age * 16 / duration);
      const glow: number = Math.min(255, (duration - age) * 2);
      for (let tail = 8; tail >= 0; tail--) {
        pixel(headX - tail, headY - Math.floor((tail * 8 + 6) / 13), Math.floor(glow * (10 - tail) / 10));
      }
    }
  } else if (effect === EFFECT_RIPPLE) {
    for (let k = 0; k < RIPPLE_CENTERS.length; k++) {
      const start: number = RIPPLE_CENTERS[k][0];
      const cx: number = RIPPLE_CENTERS[k][1];
      const cy: number = RIPPLE_CENTERS[k][2];
      const delays: number[] = [0, 792];
      for (let dIdx = 0; dIdx < delays.length; dIdx++) {
        const age: number = (cycleTime + ANIMATION_CYCLE - start - delays[dIdx]) % ANIMATION_CYCLE;
        const alpha: number = Math.floor((ANIMATION_CYCLE - age) * 230 / ANIMATION_CYCLE);
        let x: number = 2 + Math.floor(age * 17 / ANIMATION_CYCLE);
        let y: number = 0;
        let error: number = 1 - x;
        while (y <= x) {
          const flatX: number = Math.floor((3 * x + 4) / 8);
          const flatY: number = Math.floor((3 * y + 4) / 8);
          const signs: number[] = [-1, 1];
          for (let a = 0; a < 2; a++) {
            for (let b = 0; b < 2; b++) {
              pixel(cx + signs[a] * x, cy + signs[b] * flatY, alpha);
              pixel(cx + signs[a] * y, cy + signs[b] * flatX, alpha);
            }
          }
          y++;
          if (error < 0) {
            error += 2 * y + 1;
          } else {
            x--;
            error += 2 * (y - x) + 1;
          }
        }
      }
    }
  } else if (effect === EFFECT_AURORA) {
    const phase: number = Math.floor(cycleTime * 64 / ANIMATION_CYCLE);
    for (let x = 0; x < SIDE; x++) {
      const wave: number = SINE[(x + phase) & 63];
      const y: number = 14 + Math.trunc((3 * wave + 2 * SINE[(2 * x + 64 - phase) & 63]) / 127);
      const glow: number = 122 + Math.trunc(96 * wave / 127);
      for (let row = -5; row <= 3; row++) {
        pixel(x, y + row, Math.floor(glow * (6 - Math.abs(row)) / 6));
      }
    }
  } else if (effect === EFFECT_HEART) {
    const duration: number = 2664;
    for (let k = 0; k < HEART_STARTS.length; k++) {
      const start: number = HEART_STARTS[k][0];
      const age: number = (cycleTime + ANIMATION_CYCLE - start) % ANIMATION_CYCLE;
      if (age >= duration) {
        continue;
      }
      const x: number = HEART_STARTS[k][1] + Math.floor((2 * SINE[Math.floor(age * 32 / duration)] + 63) / 127);
      const y: number = HEART_STARTS[k][2] - Math.floor(age * 16 / duration);
      const alpha: number = Math.min(255, Math.floor(age * 1275 / duration), Math.floor((duration - age) * 1020 / duration));
      for (let row = 0; row < 5; row++) {
        for (let col = 0; col < 5; col++) {
          if ((HEART_ROWS[row] & (16 >> col)) !== 0) {
            pixel(x + col, y + row, alpha);
          }
        }
      }
    }
  }
}

function drawGlyph(f: Frame, gl: Glyph | null, m: FontMetrics, cellX: number, lineY: number, cellWidth: number,
  lineHeight: number, blank: BlankEdges, slide: number): void {
  if (gl === null) {
    f.fillRect(cellX, lineY + Math.floor(lineHeight / 3), cellWidth, cellWidth);
    f.fillRect(cellX, lineY + Math.floor(2 * lineHeight / 3), cellWidth, cellWidth);
    return;
  }
  const glyphTop: number = gl.off - m.top;
  const top: number = scaleTo(glyphTop, m.height, lineHeight);
  const outH: number = Math.max(1, scaleTo(glyphTop + gl.rows.length, m.height, lineHeight) - top);
  const outW: number = Math.max(1, scaleTo(gl.w, m.height, lineHeight));
  const left: number = cellX + Math.floor((cellWidth - outW) / 2);
  for (let row = 0; row < outH; row++) {
    const y: number = top + row + slide;
    if (y < blank.top || y >= lineHeight - blank.bottom) {
      continue;
    }
    const sy: number = Math.floor((2 * row + 1) * gl.rows.length / (2 * outH));
    for (let col = 0; col < outW; col++) {
      const sx: number = Math.floor((2 * col + 1) * gl.w / (2 * outW));
      if ((gl.rows[sy] & (1 << (gl.w - 1 - sx))) !== 0) {
        f.fillRect(left + col, lineY + y, 1, 1);
      }
    }
  }
}

function drawTime(f: Frame, d: FaceDesign, t: TimeLayout, text: string, previous: string | null, slide: number,
  rollHeight: number): void {
  const stacked: boolean = d.layoutId === LAYOUT_TWO_ROWS;
  const m: FontMetrics = FONT_METRICS[d.fontId];
  const glyphs: Array<Glyph | null> = GLYPHS[d.fontId];
  f.color = d.inkValue();
  for (let row = 0; row < (stacked ? 2 : 1); row++) {
    const lineY: number = t.top + row * t.rowGap;
    let x: number = t.left;
    for (let col = 0; col < (stacked ? 2 : 5); col++) {
      const index: number = row * 3 + col;
      const symbol: string = text.charAt(index);
      const cellWidth: number = symbol === ':' ? t.colonWidth : t.digitWidth;
      const gl: Glyph | null = glyphs[text.charCodeAt(index) - 48];
      if (previous !== null && previous.charAt(index) !== symbol) {
        drawGlyph(f, glyphs[previous.charCodeAt(index) - 48], m, x, lineY, cellWidth, t.height, t.blank, -slide);
        drawGlyph(f, gl, m, x, lineY, cellWidth, t.height, t.blank, rollHeight - slide);
      } else {
        drawGlyph(f, gl, m, x, lineY, cellWidth, t.height, t.blank, 0);
      }
      x += cellWidth + t.gap;
    }
  }
}

/** 渲染结果：RGB565 帧 + 时间区域 */
export class RenderResult {
  frame: Uint16Array = new Uint16Array(SIDE * SIDE);
  layout: TimeLayout = new TimeLayout();
}

/**
 * 渲染一帧。elapsed 为预览开始后的毫秒数，用来驱动动画和每 3.5 秒一次的翻页。
 */
export function renderFace(d: FaceDesign, sampleIndex: number, elapsed: number): RenderResult {
  const f = new Frame();
  f.bg = d.background;
  for (let i = 0; i < SIDE * SIDE; i++) {
    f.px[i] = f.background(i);
  }
  const t: TimeLayout = layoutTime(d);
  const roll: number = elapsed % 3500 - 600;
  const text: string = roll < 0 ? SAMPLE_TIMES[sampleIndex] : NEXT_SAMPLE_TIMES[sampleIndex];
  const previous: string | null = roll >= 0 && roll < ROLL_DURATION ? SAMPLE_TIMES[sampleIndex] : null;
  drawOverlay(f, t, d.effect, d.effectValue(), elapsed);
  if (d.backingStyle !== BACKING_OFF) {
    f.color = d.backingValue();
    f.fillRect(t.boundsLeft, t.boundsTop, t.boundsRight - t.boundsLeft, t.boundsBottom - t.boundsTop);
  }
  const rollHeight: number = t.height - t.blank.top - t.blank.bottom;
  const slide: number = previous !== null ? Math.round(roll * rollHeight / ROLL_DURATION) : 0;
  drawTime(f, d, t, text, previous, slide, rollHeight);
  const out = new RenderResult();
  out.frame = f.px;
  out.layout = t;
  return out;
}

/** 背景转成 RGB565 帧；没有背景时和 renderFace 一样用默认底色 */
export function backgroundFrame(bg: FaceBackground | null): Uint16Array {
  const out = new Uint16Array(SIDE * SIDE);
  for (let i = 0; i < SIDE * SIDE; i++) {
    out[i] = bg !== null ? bg.palette[bg.pixels[i]] : EMPTY_BACKGROUND;
  }
  return out;
}

/**
 * 在一帧画面上叠时间（底板 + 数字，不画附加动画）。外部显示时时钟按 X-Display-Clock 自己叠时间，
 * 手机上的预览用这个画出同样的效果。text 是「HH:MM」。会把 d.x / d.y 夹到屏幕内。
 */
export function renderTimeOver(base: Uint16Array, d: FaceDesign, text: string): Uint16Array {
  const f = new Frame();
  f.px.set(base);
  const t: TimeLayout = layoutTime(d);
  if (d.backingStyle !== BACKING_OFF) {
    f.color = d.backingValue();
    f.fillRect(t.boundsLeft, t.boundsTop, t.boundsRight - t.boundsLeft, t.boundsBottom - t.boundsTop);
  }
  drawTime(f, d, t, text, null, 0, t.height - t.blank.top - t.blank.bottom);
  return f.px;
}

/** RGB565 帧 -> RGBA（写进 ImageData.data） */
export function frameToRgba(frame: Uint16Array, out: Uint8ClampedArray): void {
  for (let i = 0; i < SIDE * SIDE; i++) {
    const v: number = frame[i];
    const o: number = i * 4;
    out[o] = expand5(v >>> 11);
    out[o + 1] = expand6((v >>> 5) & 63);
    out[o + 2] = expand5(v & 31);
    out[o + 3] = 255;
  }
}

/** 拷贝成独立、等长的 ArrayBuffer（.buffer 在新版类型里是 ArrayBufferLike，且 subarray 会带上整块缓冲） */
export function toArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  const buf = new ArrayBuffer(bytes.length);
  new Uint8Array(buf).set(bytes);
  return buf;
}
