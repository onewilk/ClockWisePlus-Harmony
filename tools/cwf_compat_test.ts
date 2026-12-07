import * as N from './CustomFace';
declare const require: any; declare const process: any;
const O = require('./orig.js');
let fail = 0;
function eqArr(a: ArrayLike<number>, b: ArrayLike<number>): boolean {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
  return true;
}
let seed = 12345;
const rnd = (n: number) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed % n; };
// 1. 字体顺序
if (!eqArr(N.FONT_ORDER, O.fontIds)) { fail++; console.log('FONT_ORDER', N.FONT_ORDER, O.fontIds); }
// 2. 量化：随机照片（带渐变和色块）
for (let k = 0; k < 6; k++) {
  const rgba = new Uint8Array(64 * 64 * 4);
  for (let i = 0; i < 4096; i++) {
    const x = i % 64, y = Math.floor(i / 64);
    rgba[i*4] = (x * 4 + rnd(30) + k * 20) & 255; rgba[i*4+1] = (y * 4 + rnd(50)) & 255; rgba[i*4+2] = ((x ^ y) * 3 + rnd(80)) & 255; rgba[i*4+3] = 255;
  }
  const a = N.quantize(rgba); const b = O.quantize(rgba);
  if (!eqArr(a.palette, b.palette) || !eqArr(a.pixels, b.pixels)) { fail++; console.log('quantize mismatch', k); }
}
// 3. 渲染 + 编码：随机设计
const layouts = [0, 2], backings = [1, 3, 0], effects = [0, 1, 2, 3, 5, 6, 7, 8];
const bgRgba = new Uint8Array(64 * 64 * 4).map((_, i) => (i * 37) & 255);
const bgN = N.quantize(bgRgba); const bgO = O.quantize(bgRgba);
let frames = 0;
for (let k = 0; k < 400; k++) {
  const d = new N.FaceDesign();
  d.background = k % 5 === 0 ? null : bgN;
  d.layoutId = layouts[rnd(2)]; d.fontId = rnd(8); d.backingStyle = backings[rnd(3)]; d.effect = effects[rnd(8)];
  d.inkDefault = rnd(3) === 0; d.ink = rnd(65536); d.backingAuto = rnd(2) === 0; d.backingInk = rnd(65536);
  d.effectDefault = rnd(2) === 0; d.effectInk = rnd(65536);
  d.x = rnd(80) - 8; d.y = rnd(80) - 8;
  const settings = { layoutId: d.layoutId, fontId: d.fontId, ink: d.inkValue(), backingStyle: d.backingStyle,
    backingInk: d.backingValue(), effect: d.effect, effectInk: d.effectValue() };
  O.setBackground(d.background === null ? null : bgO);
  O.setPosition({ x: d.x, y: d.y });
  const sample = rnd(2);
  for (const elapsed of [0, 650, 800, 1000 + rnd(3000), 3550, 7000 + rnd(9000)]) {
    const ex = d.x, ey = d.y;
    const r = N.renderFace(d, sample, elapsed);
    O.setPosition({ x: ex, y: ey });
    const o = O.origRender(settings, sample, elapsed);
    frames++;
    if (!eqArr(r.frame, o)) { fail++; if (fail < 5) console.log('frame mismatch', k, elapsed, JSON.stringify(settings)); break; }
    const p = O.getPosition();
    if (p.x !== d.x || p.y !== d.y) { fail++; console.log('position mismatch', k); break; }
    const bo = O.getBounds();
    if (bo.left !== r.layout.boundsLeft || bo.top !== r.layout.boundsTop || bo.right !== r.layout.boundsRight || bo.bottom !== r.layout.boundsBottom) { fail++; console.log('bounds mismatch', k); break; }
  }
  const bgForEncode = d.background === null ? new N.FaceBackground() : bgN;
  const savedBg = d.background; d.background = bgForEncode;
  const mine = N.encodeFace(d);
  O.setPosition({ x: d.x, y: d.y });
  const theirs = O.encodeFace(d.background === bgN ? bgO : { palette: new Uint16Array(256), pixels: new Uint8Array(4096) }, settings);
  d.background = savedBg;
  if (!eqArr(mine, theirs)) { fail++; console.log('encode mismatch', k, mine.length, theirs.length); }
  // 解码回来应得到同样的外观
  const dec = N.decodeFace(mine);
  const re = N.encodeFace(dec.design);
  if (!eqArr(re, mine)) { fail++; console.log('decode/encode roundtrip mismatch', k); }
}
// 4. 损坏文件应被拒绝
const good = N.encodeFace(new N.FaceDesign());
const bad = good.slice(); bad[100] ^= 1;
try { N.decodeFace(bad); fail++; console.log('corrupt accepted'); } catch (e) { /* ok */ }
try { N.decodeFace(good.slice(0, 4000)); fail++; console.log('short accepted'); } catch (e) { /* ok */ }
console.log(fail === 0 ? `ALL MATCH (${frames} frames, 400 encodes)` : `${fail} FAILED`);
process.exit(fail ? 1 : 0);
