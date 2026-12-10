import { ClockConfig } from '../../../src/main/ets/model/ClockConfig';
import { FACES, FaceInfo } from '../../../src/main/ets/model/Faces';
import {
  BACKING_LARGE, BACKING_OFF, BACKING_SMALL, DEFAULT_EFFECT_COLORS, EFFECT_NONE, FaceDesign, GLYPHS, LAYOUT_ONE_ROW,
  LAYOUT_TWO_ROWS, SIDE, TimeLayout, c565ToRgb, layoutTime, rgbTo565
} from '../../../src/main/ets/model/CustomFace';
import { PixelCanvas } from '../../../src/main/ets/model/PixelArt';

/**
 * 小艺 Skill 的参数解析（纯函数，tools/logic_test 里有测试）。
 * Skill 的参数都是字符串，用户说法五花八门，这里统一成时钟能用的值；解析不了返回 null 或抛出给用户看的中文原因。
 * Skill 只在中国境内的小艺上用，所以提示文字直接写中文，不走资源文件。
 */

/** 去掉空白和常见分隔符、转小写，用来比较名字 */
export function norm(s: string): string {
  return s.trim().toLowerCase().replace(/[\s\-_·・.]/g, '');
}

export function two(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

/** 'HH:MM' / 'H:MM' / '22' / '22点' / '7点半' → [时, 分]，不合法返回 null */
export function parseTime(s: string): number[] | null {
  const t: string = s.trim().replace(/点半$/, ':30').replace(/[点时]$/, '').replace(/[点时]/, ':').replace(/分$/, '');
  const m = t.match(/^(\d{1,2})(?:[:：](\d{1,2}))?$/);
  if (m === null) {
    return null;
  }
  const h: number = Number.parseInt(m[1], 10);
  const mm: number = m[2] !== undefined ? Number.parseInt(m[2], 10) : 0;
  if (h < 0 || h > 23 || mm < 0 || mm > 59) {
    return null;
  }
  return [h, mm];
}

/** 开关：返回 1 开、0 关、-1 认不出 */
export function parseOnOff(s: string): number {
  const v: string = norm(s);
  if (['1', 'on', 'true', 'yes', 'enable', 'enabled', '开', '打开', '开启', '启用', '是'].indexOf(v) >= 0) {
    return 1;
  }
  if (['0', 'off', 'false', 'no', 'disable', 'disabled', '关', '关闭', '停用', '禁用', '否'].indexOf(v) >= 0) {
    return 0;
  }
  return -1;
}

/** 百分比 1–100（可带 %），不合法返回 null */
export function parsePercent(s: string): number | null {
  const raw: string = s.trim().replace(/[%％]/g, '');
  if (!/^\d+(\.\d+)?$/.test(raw)) {
    return null;
  }
  const v: number = Number.parseFloat(raw);
  return v >= 1 && v <= 100 ? v : null;
}

/** 亮度 0–255 ↔ 百分比 */
export function brightnessFromPercent(pct: number): number {
  return Math.max(1, Math.min(255, Math.round(pct * 255 / 100)));
}

export function percentFromBrightness(v: number): number {
  return Math.round(v * 100 / 255);
}

// ---- 表盘名 ----

/** 自带表盘的常见中文叫法 → 表盘编号 */
const FACE_ALIASES: Record<string, number> = {
  '马里奥': 1, '超级马里奥': 1, '超级玛丽': 1, '吃豆人': 2, '世界地图': 3, '地图': 3, '文字时钟': 4, '英文时钟': 4,
  '钟楼': 5, '宝可梦图鉴': 6, '图鉴': 6, '复古电脑': 7, '电脑': 7, '史努比': 8, '彩虹猫': 9, '变形金刚': 10,
  '我的世界火把': 11, '火把': 11, '咖啡': 12, '百事': 13, '百事可乐': 13, '皮卡丘': 14, '沙皮狗': 15, '女孩': 16,
  '卡比': 17, '星之卡比': 17, '拉布布': 18, '凯蒂猫': 19, 'kt猫': 19, '小星星': 20, '疯狂动物城': 21,
  '我的世界村庄': 22, '村庄': 22, '代码': 23, '雨窗': 24, '下雨': 24, 'gta': 25, '侠盗猎车': 25, '塞尔达': 26,
  '日出': 26, '粒子': 27, '粒子时钟': 27, '自定义': 28, '自定义表盘': 28
};

/** 自带表盘：编号、英文名、常见中文叫法；找不到返回 -1 */
export function matchBuiltInFace(query: string): number {
  const q: string = norm(query).replace(/^(?:表盘)?(?:第)?(\d+)(?:号)?(?:表盘)?$/, '$1');
  const n: number = Number.parseInt(q, 10);
  if (`${n}` === q && n >= 1 && n <= FACES.length) {
    return n;
  }
  const byName: FaceInfo | undefined = FACES.find((f: FaceInfo): boolean => norm(f.title()) === q);
  if (byName !== undefined) {
    return byName.id;
  }
  const alias: number | undefined = FACE_ALIASES[q];
  if (alias !== undefined) {
    return alias;
  }
  const partial: FaceInfo[] = FACES.filter((f: FaceInfo): boolean => q.length >= 3 && norm(f.title()).includes(q));
  return partial.length === 1 ? partial[0].id : -1;
}

/** 表盘名单：用逗号、顿号、分号、斜杠或「和」分隔。认不出的放进 unknown */
export class FaceList {
  ids: number[] = [];
  unknown: string[] = [];
}

export function parseFaceList(s: string): FaceList {
  const out = new FaceList();
  const parts: string[] = s.split(/[,，、;；/|]|和|以及/);
  for (let i = 0; i < parts.length; i++) {
    const p: string = parts[i].trim();
    if (p.length === 0) {
      continue;
    }
    const id: number = matchBuiltInFace(p);
    if (id < 0) {
      out.unknown.push(p);
    } else if (out.ids.indexOf(id) < 0) {
      out.ids.push(id);
    }
  }
  return out;
}

// ---- 时区 ----

export class ZoneSetting {
  /** 0 固定偏移，1 带夏令时的 POSIX */
  timemode: number = 0;
  sqtext: string = '';
  posix: string = '';
  /** 给用户看的说法 */
  label: string = '';
}

class NamedZone {
  names: string[];
  posix: string;
  label: string;

  constructor(names: string[], posix: string, label: string) {
    this.names = names;
    this.posix = posix;
    this.label = label;
  }
}

/** 带夏令时的地区（与 App 时区设置里的预设一致） */
const DST_ZONES: NamedZone[] = [
  new NamedZone(['美东', '美国东部', '纽约', '华盛顿', '波士顿', '多伦多', 'useast', 'americanewyork', 'est', 'edt'],
    'EST5EDT,M3.2.0,M11.1.0', '美国东部（含夏令时）'),
  new NamedZone(['美西', '美国西部', '洛杉矶', '旧金山', '西雅图', '温哥华', 'uswest', 'americalosangeles', 'pst', 'pdt'],
    'PST8PDT,M3.2.0,M11.1.0', '美国西部（含夏令时）'),
  new NamedZone(['英国', '伦敦', 'uk', 'europelondon', 'bst'], 'GMT0BST,M3.5.0/1,M10.5.0', '英国（含夏令时）'),
  new NamedZone(['中欧', '欧洲中部', '巴黎', '柏林', '罗马', '马德里', '阿姆斯特丹', 'cet', 'cest', 'europeparis', 'europeberlin'],
    'CET-1CEST,M3.5.0,M10.5.0/3', '欧洲中部（含夏令时）'),
  new NamedZone(['澳东', '澳洲东部', '悉尼', '墨尔本', 'aueast', 'australiasydney', 'aest'],
    'AEST-10AEDT,M10.1.0,M4.1.0/3', '澳洲东部（含夏令时）')
];

class FixedZone {
  names: string[];
  minutes: number;

  constructor(names: string[], minutes: number) {
    this.names = names;
    this.minutes = minutes;
  }
}

/** 不实行夏令时的常见地区 */
const FIXED_ZONES: FixedZone[] = [
  new FixedZone(['北京', '北京时间', '中国', '上海', '香港', '澳门', '台北', '新加坡', '马来西亚', 'asiashanghai', 'cst'], 480),
  new FixedZone(['日本', '东京', '韩国', '首尔', 'asiatokyo', 'jst'], 540),
  new FixedZone(['印度', '新德里', 'ist', 'asiakolkata'], 330),
  new FixedZone(['尼泊尔', 'asiakathmandu'], 345),
  new FixedZone(['泰国', '曼谷', '越南', '河内', '胡志明', '雅加达'], 420),
  new FixedZone(['迪拜', '阿联酋'], 240),
  new FixedZone(['莫斯科', '俄罗斯'], 180),
  new FixedZone(['utc', 'gmt', '格林尼治', '世界时'], 0)
];

const CN_DIGITS: Record<string, number> = {
  '零': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9, '十': 10,
  '十一': 11, '十二': 12, '十三': 13, '十四': 14
};

function fixedZone(minutes: number): ZoneSetting | null {
  if (minutes < ClockConfig.MIN_OFFSET || minutes > ClockConfig.MAX_OFFSET) {
    return null;
  }
  const z = new ZoneSetting();
  z.timemode = 0;
  z.sqtext = ClockConfig.formatOffset(minutes);
  z.posix = ClockConfig.posixForOffset(minutes);
  z.label = 'UTC' + z.sqtext;
  return z;
}

/**
 * 时区：地名（北京、东京、纽约…）、UTC 偏移（+8、UTC+5:30、GMT-3、东八区、西五区），
 * 或者直接给 POSIX 字符串（如 EST5EDT,M3.2.0,M11.1.0）。认不出返回 null。
 */
export function parseTimezone(s: string): ZoneSetting | null {
  const raw: string = s.trim();
  const q: string = norm(raw).replace(/\//g, '').replace(/时间$|时区$/, '');
  for (let i = 0; i < DST_ZONES.length; i++) {
    if (DST_ZONES[i].names.indexOf(q) >= 0) {
      const z = new ZoneSetting();
      z.timemode = 1;
      z.posix = DST_ZONES[i].posix;
      z.label = DST_ZONES[i].label;
      return z;
    }
  }
  for (let i = 0; i < FIXED_ZONES.length; i++) {
    if (FIXED_ZONES[i].names.indexOf(q) >= 0) {
      return fixedZone(FIXED_ZONES[i].minutes);
    }
  }
  // 东八区 / 西五区 / 东8区
  const cn = q.match(/^([东西])(\d{1,2}|[零一二两三四五六七八九十]{1,2})区$/);
  if (cn !== null) {
    const n: number | undefined = /^\d+$/.test(cn[2]) ? Number.parseInt(cn[2], 10) : CN_DIGITS[cn[2]];
    if (n === undefined) {
      return null;
    }
    return fixedZone((cn[1] === '东' ? 1 : -1) * n * 60);
  }
  // +8 / UTC+5:30 / GMT-3 / +0800 / 8
  const off = raw.replace(/\s/g, '').replace(/−/g, '-').match(/^(?:UTC|GMT)?([+-])?(\d{1,2})(?:[:：.]?(\d{2}))?$/i);
  if (off !== null && (off[1] !== undefined || /^(utc|gmt)/i.test(raw.trim()) || /^\d{1,2}$/.test(raw.trim()))) {
    const h: number = Number.parseInt(off[2], 10);
    const mm: number = off[3] !== undefined ? Number.parseInt(off[3], 10) : 0;
    if (mm > 59) {
      return null;
    }
    return fixedZone((off[1] === '-' ? -1 : 1) * (h * 60 + mm));
  }
  if (/[a-z]/i.test(raw) && ClockConfig.isValidPosix(raw)) {
    const z = new ZoneSetting();
    z.timemode = 1;
    z.posix = raw;
    z.label = raw;
    return z;
  }
  return null;
}

/** 当前时区设置给用户看的说法 */
export function describeZone(cfg: ClockConfig): string {
  if (cfg.timemode === 1) {
    for (let i = 0; i < DST_ZONES.length; i++) {
      if (DST_ZONES[i].posix === cfg.posix) {
        return DST_ZONES[i].label;
      }
    }
    return cfg.posix;
  }
  return 'UTC' + cfg.sqtext;
}

// ---- 颜色 ----

class NamedColor {
  names: string[];
  rgb: number;

  constructor(names: string[], rgb: number) {
    this.names = names;
    this.rgb = rgb;
  }
}

/** 颜色名 → 0xRRGGBB，取 App 里表盘编辑器和超大时钟的预设色 */
const COLORS: NamedColor[] = [
  new NamedColor(['白', '正白', 'white'], 0xffffff),
  new NamedColor(['黑', 'black'], 0x000000),
  new NamedColor(['红', '暖红', 'red'], 0xff5768),
  new NamedColor(['橙', '橘', '橘黄', 'orange'], 0xff893b),
  new NamedColor(['琥珀', 'amber'], 0xffa840),
  new NamedColor(['黄', '金', '金黄', 'yellow', 'gold'], 0xffde59),
  new NamedColor(['绿', '青绿', 'green'], 0x4ade80),
  new NamedColor(['薄荷', '薄荷绿', 'mint'], 0x59e6a2),
  new NamedColor(['青', 'cyan'], 0x4de8ff),
  new NamedColor(['天蓝', '浅蓝', 'sky', 'skyblue'], 0x5ac8fa),
  new NamedColor(['蓝', 'blue'], 0x6491ff),
  new NamedColor(['紫', 'purple'], 0xb388ff),
  new NamedColor(['淡紫', '薰衣草', 'lavender'], 0xb595ff),
  new NamedColor(['粉', '粉红', 'pink'], 0xff86d2),
  new NamedColor(['灰', 'gray', 'grey'], 0x808080)
];

/** '#FF8800' / 'ff8800' / '#f80' / '红色' / 'red' → 0xRRGGBB，认不出返回 -1 */
export function parseColor(s: string): number {
  const v: string = s.trim().toLowerCase();
  const hex = v.match(/^#?([0-9a-f]{6}|[0-9a-f]{3})$/);
  if (hex !== null) {
    let h: string = hex[1];
    if (h.length === 3) {
      h = h.charAt(0) + h.charAt(0) + h.charAt(1) + h.charAt(1) + h.charAt(2) + h.charAt(2);
    }
    return Number.parseInt(h, 16);
  }
  const name: string = norm(v).replace(/色$/, '');
  for (let i = 0; i < COLORS.length; i++) {
    if (COLORS[i].names.indexOf(name) >= 0) {
      return COLORS[i].rgb;
    }
  }
  return -1;
}

/** 颜色名和对应的 #RRGGBB，给 Agent 看可选的颜色 */
export function namedColors(): Array<Record<string, Object>> {
  return COLORS.map((c: NamedColor): Record<string, Object> => {
    const r: Record<string, Object> = { 'name': c.names[0], 'hex': hexColor(c.rgb) };
    return r;
  });
}

export function hexColor(rgb: number): string {
  const s: string = (rgb & 0xffffff).toString(16).toUpperCase();
  return '#' + '000000'.substring(s.length) + s;
}

// ---- 自定义表盘样式 ----

/** 字体编号 0–7 的中文名（与 App 里一致） */
export const FONT_NAMES_ZH: string[] = ['Picopixel 像素', 'FreeSans 粗体', 'Atari 街机', '像素 8 pt', '像素 7 pt',
  '变形金刚数字', 'FreeSans 粗斜体', '经典点阵'];
const FONT_ALIASES: string[][] = [
  ['picopixel', '像素', '小像素'], ['freesans粗体', 'freesansbold', '粗体', 'bold'], ['atari', '街机', 'arcade'],
  ['像素8pt', '像素8', 'pixel8', 'pixel8pt'], ['像素7pt', '像素7', 'pixel7', 'pixel7pt'],
  ['变形金刚', 'transformer', '变形金刚数字'], ['freesans粗斜体', 'freesansbolditalic', '粗斜体', 'italic', '斜体'],
  ['经典点阵', '点阵', 'classic', 'dotmatrix']
];

/** 动画编号 → 中文名；4 是旧版选项，不提供 */
export const EFFECT_NAMES_ZH: string[] = ['无', '星光', '飘雪', '边缘流光', '', '流星', '水波', '极光', '像素爱心'];
const EFFECT_ALIASES: string[][] = [
  ['无', '没有', '关闭', '关', 'none', 'off'], ['星光', '星星', 'stars', 'star'], ['飘雪', '雪', '下雪', 'snow'],
  ['边缘流光', '流光', '边框', 'border', 'glowingedge'], [], ['流星', 'meteor', 'meteors'], ['水波', '水纹', '波纹', 'ripple', 'ripples'],
  ['极光', 'aurora'], ['像素爱心', '爱心', '心', 'heart', 'hearts', 'pixelhearts']
];

function findAlias(table: string[][], value: string): number {
  const q: string = norm(value);
  const n: number = Number.parseInt(q, 10);
  if (`${n}` === q && n >= 0 && n < table.length && table[n].length > 0) {
    return n;
  }
  for (let i = 0; i < table.length; i++) {
    if (table[i].indexOf(q) >= 0) {
      return i;
    }
  }
  return -1;
}

export function fontIdOf(value: string): number {
  const id: number = findAlias(FONT_ALIASES, value);
  if (id >= 0) {
    return id;
  }
  const q: string = norm(value);
  for (let i = 0; i < FONT_NAMES_ZH.length; i++) {
    if (norm(FONT_NAMES_ZH[i]) === q) {
      return i;
    }
  }
  return -1;
}

export function effectIdOf(value: string): number {
  return findAlias(EFFECT_ALIASES, value);
}

function layoutName(id: number): string {
  return id === LAYOUT_TWO_ROWS ? '两行' : '一行';
}

function backingName(style: number): string {
  if (style === BACKING_LARGE) {
    return '大底板';
  }
  return style === BACKING_SMALL ? '小底板' : '关闭';
}

/** 表盘样式给用户和 Agent 看的描述 */
export function describeStyle(d: FaceDesign): Record<string, Object> {
  const out: Record<string, Object> = {
    'font': FONT_NAMES_ZH[d.fontId] ?? `${d.fontId}`,
    'color': d.inkDefault ? '默认白色' : hexColor(c565ToRgb(d.inkValue())),
    'layout': layoutName(d.layoutId),
    'backing': backingName(d.backingStyle),
    'backingColor': d.backingStyle === BACKING_OFF ? '' : (d.backingAuto ? '自动' : hexColor(c565ToRgb(d.backingValue()))),
    'animation': EFFECT_NAMES_ZH[d.effect] ?? `${d.effect}`,
    'animationColor': d.effect === EFFECT_NONE ? '' : (d.effectDefault ? '默认' : hexColor(c565ToRgb(d.effectValue()))),
    'position': `${d.x},${d.y}`
  };
  return out;
}

/** 位置：'x,y'（0–63）或 上/中/下/左/右 的组合 */
function parsePosition(value: string, d: FaceDesign): boolean {
  const v: string = value.trim();
  const xy = v.match(/^(\d{1,2})\s*[,，xX×]\s*(\d{1,2})$/);
  if (xy !== null) {
    const x: number = Number.parseInt(xy[1], 10);
    const y: number = Number.parseInt(xy[2], 10);
    if (x >= SIDE || y >= SIDE) {
      return false;
    }
    d.x = x;
    d.y = y;
    return true;
  }
  const q: string = norm(v).replace(/(方|边|部|面|角)/g, '');
  const words: Record<string, number[]> = {
    '上': [-1, 12], '顶': [-1, 12], 'top': [-1, 12], '中': [32, 32], '中间': [32, 32], '居中': [32, 32], 'center': [32, 32],
    'middle': [32, 32], '下': [-1, 52], '底': [-1, 52], 'bottom': [-1, 52], '左': [16, -1], 'left': [16, -1],
    '右': [48, -1], 'right': [48, -1], '左上': [16, 12], '右上': [48, 12], '左下': [16, 52], '右下': [48, 52]
  };
  const p: number[] | undefined = words[q];
  if (p === undefined) {
    return false;
  }
  if (p[0] >= 0) {
    d.x = p[0];
  }
  if (p[1] >= 0) {
    d.y = p[1];
  }
  return true;
}

/**
 * 按 'key=value;key=value' 改表盘样式（背景照片不变）。返回改了哪些（给用户看），不合法时抛出中文原因。
 * key：font 字体、color 时间颜色、layout 布局、backing 底板、backingColor 底板颜色、
 *      animation 动画、animationColor 动画颜色、position 位置
 */
export function applyStyle(d: FaceDesign, changes: string): string[] {
  const done: string[] = [];
  const items: string[] = changes.split(/[;；\n]/);
  // 同一次里给了动画颜色，换动画时就不要把颜色重置成默认
  const hasEffectColor: boolean = /animationcolor|动画颜色/.test(norm(changes));
  for (let i = 0; i < items.length; i++) {
    const item: string = items[i].trim();
    if (item.length === 0) {
      continue;
    }
    const eq: number = item.search(/[=:：]/);
    if (eq <= 0) {
      throw new Error(`没看懂「${item}」，要写成 名称=值`);
    }
    const key: string = norm(item.substring(0, eq));
    const value: string = item.substring(eq + 1).trim();
    if (key === 'font' || key === '字体') {
      const id: number = fontIdOf(value);
      if (id < 0 || id >= GLYPHS.length) {
        throw new Error(`没有「${value}」这种字体，可选：${FONT_NAMES_ZH.join('、')}`);
      }
      d.fontId = id;
      done.push(`字体改为${FONT_NAMES_ZH[id]}`);
    } else if (key === 'color' || key === '颜色' || key === '时间颜色' || key === '文字颜色') {
      if (['默认', 'default', '白', '白色', 'white'].indexOf(norm(value)) >= 0) {
        d.inkDefault = true;
        done.push('时间颜色改为默认白色');
      } else {
        const rgb: number = parseColor(value);
        if (rgb < 0) {
          throw new Error(`没看懂颜色「${value}」，可以说颜色名或 #RRGGBB`);
        }
        d.inkDefault = false;
        d.ink = rgbTo565(rgb);
        done.push(`时间颜色改为${hexColor(rgb)}`);
      }
    } else if (key === 'layout' || key === '布局' || key === '排列') {
      const q: string = norm(value);
      if (['一行', '单行', '1', 'one', 'oneline', 'single'].indexOf(q) >= 0) {
        d.layoutId = LAYOUT_ONE_ROW;
      } else if (['两行', '二行', '双行', '2', 'two', 'twolines', 'stacked'].indexOf(q) >= 0) {
        d.layoutId = LAYOUT_TWO_ROWS;
      } else {
        throw new Error(`布局只有一行和两行，「${value}」不认识`);
      }
      done.push(`布局改为${layoutName(d.layoutId)}`);
    } else if (key === 'backing' || key === '底板') {
      const q: string = norm(value);
      if (['大', '大底板', 'large', 'big'].indexOf(q) >= 0) {
        d.backingStyle = BACKING_LARGE;
      } else if (['小', '小底板', 'small'].indexOf(q) >= 0) {
        d.backingStyle = BACKING_SMALL;
      } else if (parseOnOff(q) === 0 || ['无', '不要', 'none'].indexOf(q) >= 0) {
        d.backingStyle = BACKING_OFF;
      } else {
        throw new Error(`底板可以是大底板、小底板或关闭，「${value}」不认识`);
      }
      done.push(`底板改为${backingName(d.backingStyle)}`);
    } else if (key === 'backingcolor' || key === '底板颜色') {
      if (['自动', 'auto', '默认', 'default'].indexOf(norm(value)) >= 0) {
        d.backingAuto = true;
        done.push('底板颜色改为自动');
      } else {
        const rgb: number = parseColor(value);
        if (rgb < 0) {
          throw new Error(`没看懂底板颜色「${value}」`);
        }
        d.backingAuto = false;
        d.backingInk = rgbTo565(rgb);
        done.push(`底板颜色改为${hexColor(rgb)}`);
      }
    } else if (key === 'animation' || key === '动画' || key === '特效') {
      const id: number = effectIdOf(value);
      if (id < 0) {
        throw new Error(`没有「${value}」这种动画，可选：${EFFECT_NAMES_ZH.filter((n: string): boolean => n.length > 0).join('、')}`);
      }
      d.effect = id;
      if (!hasEffectColor) {
        d.effectDefault = true;
        d.effectInk = DEFAULT_EFFECT_COLORS[id];
      }
      done.push(`动画改为${EFFECT_NAMES_ZH[id]}`);
    } else if (key === 'animationcolor' || key === '动画颜色') {
      if (['默认', 'default'].indexOf(norm(value)) >= 0) {
        d.effectDefault = true;
        done.push('动画颜色改为默认');
      } else {
        const rgb: number = parseColor(value);
        if (rgb < 0) {
          throw new Error(`没看懂动画颜色「${value}」`);
        }
        d.effectDefault = false;
        d.effectInk = rgbTo565(rgb);
        done.push(`动画颜色改为${hexColor(rgb)}`);
      }
    } else if (key === 'position' || key === '位置') {
      if (!parsePosition(value, d)) {
        throw new Error(`没看懂位置「${value}」，可以说上、中、下、左上、右下，或 x,y（0–63）`);
      }
      done.push('时间位置已调整');
    } else {
      throw new Error(`不能改「${item.substring(0, eq)}」，可以改：字体、颜色、布局、底板、底板颜色、动画、动画颜色、位置`);
    }
  }
  if (done.length === 0) {
    throw new Error('没有要改的样式');
  }
  if (d.effect !== EFFECT_NONE && d.effectDefault) {
    d.effectInk = DEFAULT_EFFECT_COLORS[d.effect];
  }
  // 夹到屏幕内，和编辑器保存前一样
  layoutTime(d);
  return done;
}

// ---- 背景：像素文本、纯色、渐变 ----

/** 像素文本里一个字符对应调色板的第几种颜色：0-9、A-Z、a-z，最多 62 种；「.」等于第 0 种 */
const PIXEL_CHARS: string = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
export const PIXEL_GRID_SIZES: number[] = [8, 16, 32, 64];

/**
 * 像素文本：{"palette": ["#000000", "#FFD000", ...], "rows": ["0011..", ...]}。
 * rows 是 N 行、每行 N 个字符的方阵，N 为 8/16/32/64，放大到 64×64（每格 64/N 像素）。
 * 不合法时抛出中文原因。
 */
export function parsePixelArt(text: string): PixelCanvas {
  let obj: Record<string, Object>;
  try {
    obj = JSON.parse(text) as Record<string, Object>;
  } catch (e) {
    throw new Error('像素图不是合法的 JSON，要写成 {"palette":[...],"rows":[...]}');
  }
  const paletteRaw = obj['palette'];
  const rowsRaw = obj['rows'];
  if (!Array.isArray(paletteRaw) || !Array.isArray(rowsRaw)) {
    throw new Error('像素图要有 palette（颜色数组）和 rows（每行一个字符串）');
  }
  const palette: number[] = [];
  const pal = paletteRaw as Array<Object>;
  if (pal.length === 0 || pal.length > PIXEL_CHARS.length) {
    throw new Error(`palette 要有 1 到 ${PIXEL_CHARS.length} 种颜色`);
  }
  for (let i = 0; i < pal.length; i++) {
    const rgb: number = parseColor(String(pal[i]));
    if (rgb < 0) {
      throw new Error(`palette 第 ${i + 1} 个颜色「${String(pal[i])}」不认识，要写成 #RRGGBB`);
    }
    palette.push(rgbTo565(rgb));
  }
  const rows: string[] = (rowsRaw as Array<Object>).map((r: Object): string => String(r).replace(/\s/g, ''));
  const n: number = rows.length;
  if (PIXEL_GRID_SIZES.indexOf(n) < 0) {
    throw new Error(`rows 要有 8、16、32 或 64 行，现在是 ${n} 行`);
  }
  const scale: number = SIDE / n;
  const c = new PixelCanvas();
  for (let y = 0; y < n; y++) {
    const row: string = rows[y];
    if (row.length !== n) {
      throw new Error(`第 ${y + 1} 行有 ${row.length} 个字符，要和行数一样是 ${n} 个`);
    }
    for (let x = 0; x < n; x++) {
      const ch: string = row.charAt(x);
      const k: number = ch === '.' ? 0 : PIXEL_CHARS.indexOf(ch);
      if (k < 0 || k >= palette.length) {
        throw new Error(`第 ${y + 1} 行第 ${x + 1} 个字符「${ch}」不在调色板里`);
      }
      for (let dy = 0; dy < scale; dy++) {
        for (let dx = 0; dx < scale; dx++) {
          c.set(x * scale + dx, y * scale + dy, palette[k]);
        }
      }
    }
  }
  return c;
}

/** 纯色「solid:#RRGGBB」或渐变「gradient:#上,#下」（加「,horizontal」为左到右）；不是这两种写法返回 null */
export function parseFillBackground(spec: string): PixelCanvas | null {
  const s: string = spec.trim();
  const solid = s.match(/^solid:(.+)$/i);
  if (solid !== null) {
    const rgb: number = parseColor(solid[1]);
    if (rgb < 0) {
      throw new Error(`纯色背景的颜色「${solid[1]}」不认识`);
    }
    return PixelCanvas.filled(rgbTo565(rgb));
  }
  const grad = s.match(/^gradient:(.+)$/i);
  if (grad === null) {
    return null;
  }
  const parts: string[] = grad[1].split(/[,，]/).map((p: string): string => p.trim()).filter((p: string): boolean => p.length > 0);
  const horizontal: boolean = parts.length > 0 && ['horizontal', 'h', '横向', '水平'].indexOf(parts[parts.length - 1].toLowerCase()) >= 0;
  const colorsText: string[] = horizontal ? parts.slice(0, parts.length - 1) : parts;
  if (colorsText.length < 2) {
    throw new Error('渐变至少要两个颜色，比如 gradient:#102040,#FF8040');
  }
  const stops: number[] = colorsText.map((t: string): number => parseColor(t));
  const bad: number = stops.indexOf(-1);
  if (bad >= 0) {
    throw new Error(`渐变的颜色「${colorsText[bad]}」不认识`);
  }
  const c = new PixelCanvas();
  for (let i = 0; i < SIDE; i++) {
    const t: number = i / (SIDE - 1) * (stops.length - 1);
    const k: number = Math.min(stops.length - 2, Math.floor(t));
    const f: number = t - k;
    const a: number = stops[k];
    const b: number = stops[k + 1];
    const ch = (shift: number): number => Math.round(((a >> shift) & 255) * (1 - f) + ((b >> shift) & 255) * f);
    const color: number = rgbTo565((ch(16) << 16) | (ch(8) << 8) | ch(0));
    for (let j = 0; j < SIDE; j++) {
      if (horizontal) {
        c.set(i, j, color);
      } else {
        c.set(j, i, color);
      }
    }
  }
  return c;
}

/** 时间（含底板）占用的区域，给 Agent 规划背景构图用 */
export function timeArea(d: FaceDesign): Record<string, Object> {
  const t: TimeLayout = layoutTime(d);
  const r: Record<string, Object> = {
    'left': Math.max(0, t.boundsLeft),
    'top': Math.max(0, t.boundsTop),
    'right': Math.min(SIDE - 1, t.boundsRight - 1),
    'bottom': Math.min(SIDE - 1, t.boundsBottom - 1)
  };
  return r;
}
