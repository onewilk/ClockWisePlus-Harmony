import { ClockConfig } from './model/ClockConfig';
import { ConfigDiff } from './service/ConfigDiff';
import { ClockService } from './service/ClockService';
import {
  parseTime, parseOnOff, parsePercent, matchBuiltInFace, parseFaceList, parseTimezone, parseColor, hexColor, applyStyle,
  describeStyle, fontIdOf, effectIdOf, brightnessFromPercent, percentFromBrightness, parsePixelArt, parseFillBackground, timeArea
} from './model/SkillArgs';
import { PixelCanvas, PixelHistory } from './model/PixelArt';
import {
  FaceDesign, FaceBackground, LAYOUT_TWO_ROWS, BACKING_LARGE, BACKING_OFF, BACKING_SMALL, encodeFace, decodeFace, rgbTo565, layoutTime,
  backgroundFrame, renderTimeOver
} from './model/CustomFace';
import {
  FRAME_BYTES, clockHeader, packFrame, frameHash, rgbaTo565, reduceFrames, normalizeDelay, findLoop, playOrder, Timeline
} from './model/DisplayFrame';

let fail = 0;
function eq(a: any, b: any, msg: string) {
  const ok = JSON.stringify(a) === JSON.stringify(b);
  if (!ok) { fail++; console.log('FAIL', msg, 'got', JSON.stringify(a), 'want', JSON.stringify(b)); }
}

// 偏移 <-> 文本
eq(ClockConfig.parseOffset('+8:00'), 480, 'parse +8:00');
eq(ClockConfig.parseOffset('+08:00'), 480, 'parse +08:00');
eq(ClockConfig.parseOffset('-3:30'), -210, 'parse -3:30');
eq(ClockConfig.parseOffset('+15:00'), null, 'parse out of range');
eq(ClockConfig.parseOffset('8:00'), null, 'parse no sign');
eq(ClockConfig.formatOffset(480), '+8:00', 'fmt 480');
eq(ClockConfig.formatOffset(-210), '-3:30', 'fmt -210');
eq(ClockConfig.formatOffset(0), '+0:00', 'fmt 0');
eq(ClockConfig.formatOffset(345), '+5:45', 'fmt 345');

// posix 生成 + 文档正则校验
const cases: [number, string][] = [[480, '<+8>-8'], [-210, '<-0330>3:30'], [330, '<+0530>-5:30'], [0, '<+0>0'],
  [840, '<+14>-14'], [-720, '<-12>12'], [345, '<+0545>-5:45'], [765, '<+1245>-12:45']];
for (const [m, p] of cases) {
  eq(ClockConfig.posixForOffset(m), p, 'posix ' + m);
  eq(ClockConfig.isValidPosix(ClockConfig.posixForOffset(m)), true, 'posix valid ' + m);
}
for (const p of ['EST5EDT,M3.2.0,M11.1.0', 'PST8PDT,M3.2.0,M11.1.0', 'GMT0BST,M3.5.0/1,M10.5.0', 'CET-1CEST,M3.5.0,M10.5.0/3', 'AEST-10AEDT,M10.1.0,M4.1.0/3', 'CST6CDT,M3.2.0,M11.1.0']) {
  eq(ClockConfig.isValidPosix(p), true, 'preset ' + p);
}
eq(ClockConfig.isValidPosix('<+5:30>-5:30'), false, 'colon in name invalid (old bug)');

// 默认值与固件文档一致：+8:00 / <+8>-8
const d = new ClockConfig();
eq(ClockConfig.posixForOffset(ClockConfig.parseOffset(d.sqtext) as number), d.posix, 'default consistent');

// 校验
const v = new ClockConfig();
eq(v.validate(), '', 'default valid');
v.ntpServer = ''; eq(v.validate().length > 0, true, 'empty ntp');
v.ntpServer = 'a b'; eq(v.validate().length > 0, true, 'space ntp');
v.ntpServer = 'ntp2.aliyun.com'; v.timemode = 1; v.posix = 'bad'; eq(v.validate().length > 0, true, 'bad posix');
v.posix = 'EST5EDT,M3.2.0,M11.1.0'; eq(v.validate(), '', 'good posix');
v.autoInterval = 25; eq(v.validate().length > 0, true, 'bad interval');
v.autoInterval = 30; eq(v.validate(), '', 'good interval');

// 差量：autoBright 补零、时区三件套成组
const a = new ClockConfig(); const b = a.copy();
b.autoBrightMin = 5; b.displayBright = 100;
eq(ConfigDiff.build(a, b).map(f => `${f.key}=${f.value}`), ['displayBright=100', 'autoBright=0005,2000'], 'diff autoBright');
const c = a.copy(); c.sqtext = '+5:30'; c.posix = '<+0530>-5:30';
eq(ConfigDiff.build(a, c).map(f => f.key), ['timemode', 'sqtext', 'posix'], 'diff tz group');
eq(ConfigDiff.build(a, a.copy()).length, 0, 'no diff');

// RGB565 往返（超大时钟颜色的勾选判断）
for (const hex of ['#FFA840', '#FFFFFF', '#FF5A4E', '#4ADE80', '#5AC8FA', '#B388FF']) {
  const q = ClockConfig.rgb565ToHex(ClockConfig.hexToRgb565(hex));
  eq(ClockConfig.rgb565ToHex(ClockConfig.hexToRgb565(q)), q, 'rgb565 stable ' + hex);
}
eq(ClockConfig.rgb565ToHex(ClockConfig.hexToRgb565('#FFA840')) === '#FFA840', false, 'old check would never match');

// 地址校验
eq(ClockService.isValidHost('192.168.1.23'), true, 'ip');
eq(ClockService.isValidHost('192.168.1.23:8080'), true, 'ip port');
eq(ClockService.isValidHost('192.168.1.256'), false, 'ip >255');
eq(ClockService.isValidHost('clock.local'), true, 'host');
eq(ClockService.isValidHost('http://x'), false, 'scheme');
eq(ClockService.isValidHost('a b'), false, 'space');

// ---- 小艺 Skill 参数解析 ----
eq(parseTime('22:30'), [22, 30], 'time 22:30');
eq(parseTime('7点'), [7, 0], 'time 7点');
eq(parseTime('7点半'), [7, 30], 'time 7点半');
eq(parseTime('7点15分'), [7, 15], 'time 7点15分');
eq(parseTime('24:00'), null, 'time 24');
eq(parseTime('abc'), null, 'time bad');
eq(parseOnOff('开'), 1, 'on 开');
eq(parseOnOff('OFF'), 0, 'off');
eq(parseOnOff('maybe'), -1, 'onoff bad');
eq(parsePercent('30%'), 30, 'pct 30%');
eq(parsePercent('0'), null, 'pct 0');
eq(parsePercent('101'), null, 'pct 101');
eq(parsePercent('abc'), null, 'pct bad');
eq(brightnessFromPercent(100), 255, 'bright 100');
eq(brightnessFromPercent(1), 3, 'bright 1');
eq(percentFromBrightness(22), 9, 'pct of 22');
eq(matchBuiltInFace('马里奥'), 1, 'face alias');
eq(matchBuiltInFace('Pikachu'), 14, 'face name');
eq(matchBuiltInFace('pac-man'), 2, 'face name norm');
eq(matchBuiltInFace('第14号表盘'), 14, 'face 第14号');
eq(matchBuiltInFace('29'), -1, 'face 29');
eq(matchBuiltInFace('月亮'), -1, 'face unknown');
const fl = parseFaceList('马里奥、吃豆人, Pikachu 和 卡比/月亮');
eq(fl.ids, [1, 2, 14, 17], 'face list ids');
eq(fl.unknown, ['月亮'], 'face list unknown');

const tz = (s: string) => { const z = parseTimezone(s); return z === null ? null : [z.timemode, z.sqtext, z.posix]; };
eq(tz('北京'), [0, '+8:00', '<+8>-8'], 'tz 北京');
eq(tz('东京时间'), [0, '+9:00', '<+9>-9'], 'tz 东京');
eq(tz('东八区'), [0, '+8:00', '<+8>-8'], 'tz 东八区');
eq(tz('西五区'), [0, '-5:00', '<-5>5'], 'tz 西五区');
eq(tz('UTC+5:30'), [0, '+5:30', '<+0530>-5:30'], 'tz utc+5:30');
eq(tz('GMT-3'), [0, '-3:00', '<-3>3'], 'tz gmt-3');
eq(tz('+0545'), [0, '+5:45', '<+0545>-5:45'], 'tz +0545');
eq(tz('8'), [0, '+8:00', '<+8>-8'], 'tz bare 8');
eq(tz('UTC'), [0, '+0:00', '<+0>0'], 'tz utc');
eq(tz('纽约'), [1, '', 'EST5EDT,M3.2.0,M11.1.0'], 'tz 纽约');
eq(tz('America/New_York'), [1, '', 'EST5EDT,M3.2.0,M11.1.0'], 'tz iana');
eq(tz('伦敦'), [1, '', 'GMT0BST,M3.5.0/1,M10.5.0'], 'tz 伦敦');
eq(tz('CST6CDT,M3.2.0,M11.1.0'), [1, '', 'CST6CDT,M3.2.0,M11.1.0'], 'tz posix');
eq(tz('+15'), null, 'tz out of range');
eq(tz('火星'), null, 'tz unknown');
for (const s of ['北京', '东京', 'UTC+5:30', '西五区', 'GMT-3', '+0545']) {
  const z = parseTimezone(s);
  eq(z !== null && ClockConfig.isValidPosix(z.posix), true, 'tz posix valid ' + s);
}

eq(parseColor('#FF8800'), 0xff8800, 'color hex');
eq(parseColor('f80'), 0xff8800, 'color short hex');
eq(parseColor('红色'), 0xff5768, 'color 红色');
eq(parseColor('琥珀'), 0xffa840, 'color 琥珀');
eq(parseColor('Sky Blue'), 0x5ac8fa, 'color sky blue');
eq(parseColor('彩虹'), -1, 'color unknown');
eq(hexColor(0x0a0b0c), '#0A0B0C', 'hex pad');
eq(fontIdOf('街机'), 2, 'font 街机');
eq(fontIdOf('经典点阵'), 7, 'font 经典点阵');
eq(fontIdOf('8'), -1, 'font 8 legacy not offered');
eq(effectIdOf('飘雪'), 2, 'effect 飘雪');
eq(effectIdOf('4'), -1, 'effect 4 legacy');
eq(effectIdOf('像素爱心'), 8, 'effect heart');

// 样式修改：改完能编码、解码回来一致
const fd = new FaceDesign();
const done = applyStyle(fd, 'font=街机;color=红色;layout=两行;backing=大;animation=飘雪;animationColor=#00FF00;position=上');
eq(done.length, 7, 'style changes');
eq([fd.fontId, fd.layoutId, fd.backingStyle, fd.effect, fd.inkDefault, fd.effectDefault], [2, LAYOUT_TWO_ROWS, BACKING_LARGE, 2, false, false], 'style fields');
const back = decodeFace(encodeFace(fd));
eq(back.hasAppearance, true, 'style roundtrip appearance');
eq(describeStyle(back.design), describeStyle(fd), 'style roundtrip describe');
eq(describeStyle(fd)['animation'], '飘雪', 'describe animation');
const fd2 = new FaceDesign();
applyStyle(fd2, 'animation=流星');
eq(fd2.effectDefault, true, 'effect default color kept');
applyStyle(fd2, 'backing=关闭;color=default');
eq([fd2.backingStyle, fd2.inkDefault], [BACKING_OFF, true], 'backing off + default color');
let threw = '';
try { applyStyle(new FaceDesign(), 'foo=1'); } catch (e) { threw = (e as Error).message; }
eq(threw.indexOf('不能改') >= 0, true, 'style unknown key');
threw = '';
try { applyStyle(new FaceDesign(), 'font=宋体'); } catch (e) { threw = (e as Error).message; }
eq(threw.indexOf('没有') >= 0, true, 'style unknown font');
// 8 号旧字体按旧格式处理
const legacy = encodeFace(new FaceDesign());
legacy[5] = 8;
const crcAt = legacy.length - 4;
let crc = 0xffffffff;
for (let i = 0; i < crcAt; i++) { crc ^= legacy[i]; for (let b = 0; b < 8; b++) { crc = (crc >>> 1) ^ ((crc & 1) !== 0 ? 0xedb88320 : 0); } }
new DataView(legacy.buffer).setUint32(crcAt, (~crc) >>> 0, true);
eq(decodeFace(legacy).hasAppearance, false, 'font 8 is legacy');

// ---- 手绘像素画 ----
const pc = PixelCanvas.filled(0);
pc.line(0, 0, 63, 63, 0xffff);
eq([pc.get(0, 0), pc.get(31, 31), pc.get(63, 63), pc.get(1, 0)], [0xffff, 0xffff, 0xffff, 0], 'line diagonal');
pc.rect(10, 10, 20, 15, 0xf800, false);
eq([pc.get(10, 10), pc.get(20, 15), pc.get(15, 12)], [0xf800, 0xf800, 0], 'rect outline');
pc.rect(10, 10, 20, 15, 0x07e0, true);
eq(pc.get(15, 12), 0x07e0, 'rect filled');
const fc = PixelCanvas.filled(0);
fc.rect(0, 0, 9, 9, 0xffff, false);
fc.fill(5, 5, 0x001f);
eq([fc.get(5, 5), fc.get(0, 0), fc.get(20, 20)], [0x001f, 0xffff, 0], 'fill stays inside border');
fc.fill(20, 20, 0xf800);
eq([fc.get(20, 20), fc.get(5, 5), fc.get(63, 63)], [0xf800, 0x001f, 0xf800], 'fill outside region');
const ec = PixelCanvas.filled(0);
ec.ellipse(0, 0, 10, 10, 0xffff, true);
eq([ec.get(5, 5), ec.get(0, 0), ec.get(5, 0)], [0xffff, 0, 0xffff], 'ellipse filled');
const dc = PixelCanvas.filled(0);
dc.dot(5, 5, 0xffff, 3);
eq([dc.get(4, 4), dc.get(6, 6), dc.get(7, 7)], [0xffff, 0xffff, 0], 'dot size 3');
eq(PixelCanvas.mirrorX(0), 63, 'mirror x');
const hist = new PixelHistory();
const hc = PixelCanvas.filled(0);
hist.push(hc);
const after = hc.copy();
after.set(1, 1, 0xffff);
const undone = hist.undo(after) as PixelCanvas;
eq([undone.get(1, 1), hist.canRedo()], [0, true], 'undo');
const fwd = hist.redo(undone) as PixelCanvas;
eq(fwd.get(1, 1), 0xffff, 'redo');
// 转背景：少于 256 色原样保留
const few = PixelCanvas.filled(0x1234);
few.set(3, 3, 0xabcd);
const fbg = few.toBackground();
eq(PixelCanvas.fromBackground(fbg).equals(few), true, 'toBackground exact');
eq(few.colorCount(), 2, 'color count');
// 超过 256 色时量化，结果不超过 256 色
const many = new PixelCanvas();
for (let i = 0; i < 4096; i++) { many.px[i] = (i * 37) & 0xffff; }
eq(many.colorCount() > 256, true, 'many colors');
eq(PixelCanvas.fromBackground(many.toBackground()).colorCount() <= 256, true, 'quantized to 256');


// ---- 像素文本、纯色、渐变 ----
const art = parsePixelArt(JSON.stringify({ palette: ['#000000', '#FF0000'], rows: ['10000000', '00000000', '00000000', '00000000', '00000000', '00000000', '00000000', '0000000.'] }));
eq([art.get(0, 0), art.get(7, 7), art.get(8, 8), art.get(63, 63)], [rgbTo565(0xff0000), rgbTo565(0xff0000), 0, 0], 'pixel art 8x8 scaled');
threw = '';
try { parsePixelArt('{"palette":["#000000"],"rows":["00","00","00"]}'); } catch (e) { threw = (e as Error).message; }
eq(threw.indexOf('8、16、32 或 64') >= 0, true, 'pixel art bad rows');
threw = '';
try { parsePixelArt('{"palette":["#zzzzzz"],"rows":["00000000","00000000","00000000","00000000","00000000","00000000","00000000","00000000"]}'); } catch (e) { threw = (e as Error).message; }
eq(threw.indexOf('不认识') >= 0, true, 'pixel art bad color');
threw = '';
try { parsePixelArt('not json'); } catch (e) { threw = (e as Error).message; }
eq(threw.indexOf('JSON') >= 0, true, 'pixel art not json');
const solid = parseFillBackground('solid:#FF0000') as PixelCanvas;
eq([solid.get(0, 0), solid.colorCount()], [rgbTo565(0xff0000), 1], 'solid');
const grad = parseFillBackground('gradient:#000000,#FFFFFF') as PixelCanvas;
eq([grad.get(5, 0), grad.get(5, 63), grad.get(0, 32) === grad.get(63, 32)], [0, 0xffff, true], 'vertical gradient');
const gradH = parseFillBackground('gradient:#000000,#FFFFFF,horizontal') as PixelCanvas;
eq([gradH.get(0, 5), gradH.get(63, 5)], [0, 0xffff], 'horizontal gradient');
eq(parseFillBackground('image:xxx'), null, 'not a fill');
const ta = new FaceDesign();
applyStyle(ta, 'position=下');
const area = timeArea(ta);
eq((area['bottom'] as number) <= 63 && (area['top'] as number) > 32, true, 'time area bottom');

// 整色替换、减少颜色
const rc = PixelCanvas.filled(0x1111);
rc.set(2, 2, 0x2222);
eq(rc.replaceColor(0x1111, 0x3333), 4095, 'replace color count');
eq([rc.get(0, 0), rc.get(2, 2)], [0x3333, 0x2222], 'replace color result');
const red = new PixelCanvas();
for (let i = 0; i < 4096; i++) { red.px[i] = rgbTo565(((i % 64) * 4) << 16 | (Math.floor(i / 64) * 4) << 8 | 0x40); }
const before = red.colorCount();
red.reduceColors(16);
eq(before > 16 && red.colorCount() <= 16 && red.colorCount() >= 8, true, 'reduce colors to 16');
const two = PixelCanvas.filled(0);
two.set(0, 0, 0xffff);
two.reduceColors(16);
eq(two.colorCount(), 2, 'reduce keeps few colors');

// 橡皮擦回原图
const orig = PixelCanvas.filled(0x1234);
orig.set(5, 5, 0x4321);
const work = orig.copy();
work.line(0, 5, 10, 5, 0xffff);
work.restoreDot(5, 5, orig);
eq([work.get(5, 5), work.get(4, 5)], [0x4321, 0xffff], 'restore dot');
work.restoreLine(0, 5, 10, 5, orig);
eq(work.equals(orig), true, 'restore line back to original');
eq([PixelCanvas.filled(0).isAll(0), orig.isAll(0x1234)], [true, false], 'isAll');


// ---- 外部显示（固件 v4.5） ----
// X-Display-Clock：x,y,font,layout,backing,color,backingColor；文档示例 32,54,1,0,3,65535,0
const hd = new FaceDesign();
hd.x = 32; hd.y = 54; hd.fontId = 1; hd.layoutId = 0; hd.backingStyle = BACKING_SMALL; hd.inkDefault = true;
hd.backingAuto = false; hd.backingInk = 0;
const hv = clockHeader(hd).split(',').map((v: string) => Number(v));
eq(hv.length, 7, 'clock header 7 fields');
eq([hv[0], hv[2], hv[3], hv[4], hv[5], hv[6]], [32, 1, 0, 3, 65535, 0], 'clock header fields');
eq(hv[1] <= 63 && hv[1] >= 40, true, 'clock header y clamped near bottom');
const far = new FaceDesign();
far.x = 200; far.y = -50;
const fv = clockHeader(far).split(',').map((v: string) => Number(v));
eq(fv[0] < 64 && fv[1] >= 0, true, 'clock header clamps position');
// 打包：小端 uint16，8192 字节
const px = new Uint16Array(4096);
px[0] = 0xF800; px[1] = 0x07E0; px[4095] = 0x001F;
const buf = new Uint8Array(packFrame(px));
eq(buf.length, FRAME_BYTES, 'pack length 8192');
eq([buf[0], buf[1], buf[2], buf[3], buf[8190], buf[8191]], [0x00, 0xF8, 0xE0, 0x07, 0x1F, 0x00], 'pack little endian');
eq(frameHash(px) === frameHash(px.slice()), true, 'hash stable');
const px2 = px.slice(); px2[100] = 1;
eq(frameHash(px) !== frameHash(px2), true, 'hash changes');
eq(Array.from(rgbaTo565(new Uint8Array([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255]))),
  [0xF800, 0x07E0, 0x001F, 0xFFFF], 'rgba to 565');
// 背景转帧、叠时间
const fb = new FaceBackground();
fb.palette[0] = 0x1234; fb.palette[1] = 0x4321; fb.pixels[10] = 1;
const bgf = backgroundFrame(fb);
eq([bgf[0], bgf[10]], [0x1234, 0x4321], 'background frame');
eq(backgroundFrame(null)[0], 0x1923, 'empty background color');
const td = new FaceDesign();
td.backingStyle = BACKING_OFF; td.inkDefault = false; td.ink = 0xF800;
const over = renderTimeOver(new Uint16Array(4096), td, '12:34');
let lit = 0;
for (let i = 0; i < 4096; i++) { if (over[i] === 0xF800) { lit++; } }
eq(lit > 20, true, 'time drawn over frame');
// 多帧共用颜色：精简后所有帧的颜色总数不超过目标，且同一种颜色在各帧映射一致
const fr: Uint16Array[] = [];
for (let f = 0; f < 4; f++) {
  const a = new Uint16Array(4096);
  for (let i = 0; i < 4096; i++) { a[i] = rgbTo565(((i + f * 7) % 64) * 4 << 16 | (Math.floor(i / 64) * 4) << 8 | 0x30); }
  fr.push(a);
}
const shared = fr[0][500];
const sameIn1 = fr[1].indexOf(shared);
reduceFrames(fr, 16);
const allColors = new Set<number>();
for (const f of fr) { for (let i = 0; i < 4096; i++) { allColors.add(f[i]); } }
eq(allColors.size <= 16 && allColors.size >= 8, true, 'reduce frames shared palette');
eq(sameIn1 >= 0 ? fr[0][500] === fr[1][sameIn1] : true, true, 'same color maps the same in every frame');
// GIF 帧间隔
eq([normalizeDelay(0), normalizeDelay(10), normalizeDelay(40), normalizeDelay(NaN)], [100, 100, 40, 100], 'normalize delay');
// 自动找循环点：宽条每帧右移 2 像素（相邻帧大部分重叠，和真实画面一样），第 13 帧和第 3 帧一样
function barFrame(x0: number, width: number, period: number): Uint16Array {
  const a = new Uint16Array(4096);
  for (let i = 0; i < 4096; i++) {
    const x = i % 64;
    const inBar = period > 0 ? (x < period && ((x - x0) % period + period) % period < width) : (x >= x0 && x < x0 + width);
    a[i] = inBar ? 0xFFFF : 0;
  }
  return a;
}
const loopFrames: Uint16Array[] = [];
for (let f = 0; f < 16; f++) {
  loopFrames.push(barFrame((f === 13 ? 3 : f) * 2, 16, 0));
}
const lp = findLoop(loopFrames, 5);
eq(lp !== null ? [lp.start, lp.end] : null, [3, 12], 'find loop start/end');
eq(lp !== null && lp.seam === 0 && lp.smooth(), true, 'find loop seam');
eq(findLoop(loopFrames.slice(0, 3), 5), null, 'find loop too short');
// 整段本来就循环：宽条在 48 像素宽的环上每帧挪 4 像素，12 帧一圈，第 11 帧的下一步就是第 0 帧
const cyc: Uint16Array[] = [];
for (let f = 0; f < 12; f++) {
  cyc.push(barFrame(f * 4, 16, 48));
}
const whole = findLoop(cyc, 5);
eq(whole !== null ? [whole.start, whole.end] : null, [0, 11], 'whole clip already loops');
// 播放顺序、时间轴
eq(playOrder(2, 5, false), [2, 3, 4, 5], 'play order');
eq(playOrder(2, 5, true), [2, 3, 4, 5, 4, 3], 'play order pingpong');
eq(playOrder(0, 1, true), [0, 1], 'pingpong of two frames');
const tl = new Timeline([100, 50, 200]);
eq([tl.at(0), tl.at(99), tl.at(100), tl.at(149), tl.at(150), tl.at(349), tl.at(350), tl.at(-1)], [0, 0, 1, 1, 2, 2, 0, 2], 'timeline at');
eq([tl.startOf(0), tl.startOf(1), tl.startOf(2)], [0, 100, 150], 'timeline start');
eq(new Timeline([]).at(123), 0, 'empty timeline');
console.log(fail === 0 ? 'ALL PASS' : `${fail} FAILED`);
if (fail > 0) { throw new Error(`${fail} FAILED`); }
