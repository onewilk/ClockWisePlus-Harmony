import { ClockConfig } from './model/ClockConfig';
import { ConfigDiff } from './service/ConfigDiff';
import { ClockService } from './service/ClockService';
import {
  parseTime, parseOnOff, parsePercent, matchBuiltInFace, parseFaceList, parseTimezone, parseColor, hexColor, applyStyle,
  describeStyle, fontIdOf, effectIdOf, brightnessFromPercent, percentFromBrightness
} from './model/SkillArgs';
import { FaceDesign, LAYOUT_TWO_ROWS, BACKING_LARGE, BACKING_OFF, encodeFace, decodeFace } from './model/CustomFace';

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

console.log(fail === 0 ? 'ALL PASS' : `${fail} FAILED`);
if (fail > 0) { throw new Error(`${fail} FAILED`); }
