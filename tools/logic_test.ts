import { ClockConfig } from './model/ClockConfig';
import { ConfigDiff } from './service/ConfigDiff';
import { ClockService } from './service/ClockService';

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

console.log(fail === 0 ? 'ALL PASS' : `${fail} FAILED`);
if (fail > 0) { throw new Error(`${fail} FAILED`); }
