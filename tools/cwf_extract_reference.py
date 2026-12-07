#!/usr/bin/env python3
"""从时钟编辑器脚本（custom-clockface-v1.js）里抽出纯计算部分，拼成可在 node 里调用的参考实现。

按函数/常量的起止标记截取；标记找不到说明编辑器脚本改版了，需要重新核对 model/CustomFace.ets。
用法：python3 cwf_extract_reference.py <custom-clockface-v1.js> <输出 orig.js>
"""
import sys

src = open(sys.argv[1], encoding='utf-8').read()


def between(start, end):
    a = src.find(start)
    b = src.find(end, a)
    if a < 0 or b < 0:
        sys.exit(f'编辑器脚本已改版：找不到 {start!r} … {end!r}')
    return src[a:b]


parts = [
    between('const SIDE = 64;', 'const english ='),
    'const labels = {fonts: ["a","b","c","d","e","f","g","h"]};',
    between('function crc32(', 'const fontMetrics ='),
    between('const fontMetrics =', 'const options ='),
    between('function contrastColor(', 'function hexColor('),
    between('function blendColor(', 'function render()'),
]
stub = r'''
let position = {x: 32, y: 32};
let timeBounds;
let background = null;
let frame565 = new Uint16Array(64*64);
function backgroundColor(index) { return background ? background.palette[background.pixels[index]] : 0x1923; }
const preview = { _c: 0,
  set fillStyle(s) { const m = s.match(/rgb\((\d+), (\d+), (\d+)\)/); this._c = pack565(+m[1], +m[2], +m[3]); },
  fillRect(x, y, w, h) { for (let yy = Math.max(0,y); yy < Math.min(64,y+h); yy++) for (let xx = Math.max(0,x); xx < Math.min(64,x+w); xx++) frame565[yy*64+xx] = this._c; } };
function origRender(settings, sampleIndex, elapsed) {
  for (let i = 0; i < 4096; i++) frame565[i] = backgroundColor(i);
  const rollElapsed = elapsed % 3500 - 600;
  const time = rollElapsed < 0 ? sampleTimes[sampleIndex] : nextSampleTimes[sampleIndex];
  const previousTime = rollElapsed >= 0 && rollElapsed < rollDuration ? sampleTimes[sampleIndex] : null;
  drawTime(time, settings, elapsed, previousTime, rollElapsed);
  return frame565.slice();
}
module.exports = { origRender, encodeFace, quantize, crc32, fontIds, contrastColor,
  setPosition: p => { position = p; }, getPosition: () => position, setBackground: b => { background = b; },
  getBounds: () => timeBounds };
'''
open(sys.argv[2], 'w', encoding='utf-8').write('\n'.join(parts) + '\n' + stub)
