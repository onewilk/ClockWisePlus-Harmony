import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ClockService } from '../service/ClockService';
import { DeviceStore, SavedDevice } from '../service/DeviceStore';
import { ClockConfig } from '../model/ClockConfig';
import { firmwareAtLeast } from '../service/CustomFaceService';
import { DISPLAY_FRAME_BYTES, DISPLAY_MIN_VERSION, DisplayResult, DisplayService } from '../service/DisplayService';

/**
 * 调试包专用：在真机上测外部显示（固件 v4.5）每秒能推几帧。结果写进 hilog（tag ClockSkill，前缀 fps）。
 *   hdc shell "aa start -b wilk.cp.next -a EntryAbility --ps skillFn __fps --ps skillArgs '[]'"
 * 动画帧可选：files/display_frames.bin（连续的 8192 字节 RGB565 小端帧），有就再播 10 秒。
 * 测完退出外部显示，时钟恢复原表盘；中途出错也会退出。
 */
const TAG: string = 'ClockSkill';
const CLOCK_OVERLAY: string = '32,54,1,0,3,65535,0';

class Stat {
  label: string = '';
  n: number = 0;
  ok: number = 0;
  codes: string = '';
  totalMs: number = 0;
  fps: number = 0;
  minMs: number = 0;
  avgMs: number = 0;
  p50Ms: number = 0;
  maxMs: number = 0;
  errors: string = '';
}

function log(msg: string): void {
  hilog.info(0x0001, TAG, 'fps %{public}s', msg);
}

function summarize(label: string, results: DisplayResult[], wallMs: number): Stat {
  const s: Stat = new Stat();
  s.label = label;
  s.n = results.length;
  s.totalMs = wallMs;
  const ms: number[] = [];
  const codes: Map<number, number> = new Map<number, number>();
  const errors: string[] = [];
  for (let i = 0; i < results.length; i++) {
    const r: DisplayResult = results[i];
    ms.push(r.ms);
    codes.set(r.code, (codes.get(r.code) ?? 0) + 1);
    if (r.ok()) {
      s.ok++;
    } else if (r.error.length > 0 && errors.indexOf(r.error) < 0) {
      errors.push(r.error);
    }
  }
  const parts: string[] = [];
  codes.forEach((v: number, k: number) => {
    parts.push(`${k}x${v}`);
  });
  s.codes = parts.join(' ');
  s.errors = errors.join(' | ');
  if (ms.length > 0) {
    const sorted: number[] = ms.slice().sort((a: number, b: number) => a - b);
    s.minMs = sorted[0];
    s.maxMs = sorted[sorted.length - 1];
    s.p50Ms = sorted[Math.floor(sorted.length / 2)];
    let sum: number = 0;
    for (let i = 0; i < ms.length; i++) {
      sum += ms[i];
    }
    s.avgMs = Math.round(sum / ms.length);
  }
  s.fps = wallMs > 0 ? Math.round(s.ok * 100000 / wallMs) / 100 : 0;
  return s;
}

/** 测试图案：深色底，一条彩色竖条随帧号右移，左上角一个色块按帧号变色 */
function patternFrame(k: number): ArrayBuffer {
  const px: Uint16Array = new Uint16Array(64 * 64);
  const colors: number[] = [0xF800, 0x07E0, 0x001F, 0xFFE0, 0xF81F, 0x07FF, 0xFFFF];
  const bar: number = (k * 4) % 64;
  const c: number = colors[k % colors.length];
  for (let y = 0; y < 64; y++) {
    for (let x = 0; x < 64; x++) {
      let v: number = 0x0841;
      if (x >= bar && x < bar + 6) {
        v = c;
      } else if (x < 10 && y < 10) {
        v = colors[(k + 3) % colors.length];
      }
      px[y * 64 + x] = v;
    }
  }
  return DisplayService.pack(px);
}

async function sequential(ip: string, label: string, frames: ArrayBuffer[], count: number, clock: string):
  Promise<Stat> {
  const results: DisplayResult[] = [];
  const t0: number = Date.now();
  for (let i = 0; i < count; i++) {
    results.push(await DisplayService.putFrame(ip, frames[i % frames.length], clock));
  }
  const s: Stat = summarize(label, results, Date.now() - t0);
  log(JSON.stringify(s));
  return s;
}

async function playFor(ip: string, label: string, frames: ArrayBuffer[], durationMs: number, clock: string):
  Promise<Stat> {
  const results: DisplayResult[] = [];
  const t0: number = Date.now();
  let i: number = 0;
  while (Date.now() - t0 < durationMs) {
    results.push(await DisplayService.putFrame(ip, frames[i % frames.length], clock));
    i++;
  }
  const s: Stat = summarize(label, results, Date.now() - t0);
  log(JSON.stringify(s));
  return s;
}

/** 读 files/display_frames.bin，按 8192 字节切成帧；没有就返回空 */
function loadAnimation(ctx: common.UIAbilityContext): ArrayBuffer[] {
  const path: string = ctx.filesDir + '/display_frames.bin';
  const frames: ArrayBuffer[] = [];
  try {
    if (!fileIo.accessSync(path)) {
      return frames;
    }
    const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    try {
      const size: number = fileIo.statSync(path).size;
      const all: ArrayBuffer = new ArrayBuffer(size);
      fileIo.readSync(file.fd, all);
      for (let off = 0; off + DISPLAY_FRAME_BYTES <= size; off += DISPLAY_FRAME_BYTES) {
        frames.push(all.slice(off, off + DISPLAY_FRAME_BYTES));
      }
    } finally {
      fileIo.closeSync(file);
    }
  } catch (e) {
    log(`animation load failed ${JSON.stringify(e)}`);
  }
  return frames;
}

export async function runDisplayProbe(ctx: common.UIAbilityContext, args: string[]): Promise<void> {
  await DeviceStore.init(ctx);
  const dev: SavedDevice | null = await DeviceStore.latest(ctx);
  if (dev === null) {
    log('no clock saved');
    return;
  }
  const ip: string = dev.ip;
  let cfg: ClockConfig;
  try {
    cfg = await ClockService.fetchConfig(ip);
  } catch (e) {
    log(`fetchConfig failed ${JSON.stringify(e)}`);
    return;
  }
  log(`start firmware=${cfg.version} face=${cfg.clockFace} night=${cfg.nightMode}`);
  if (!firmwareAtLeast(cfg.version, DISPLAY_MIN_VERSION)) {
    log(`firmware ${cfg.version} < ${DISPLAY_MIN_VERSION}, stop`);
    return;
  }
  const count: number = args.length > 0 && Number.parseInt(args[0]) > 0 ? Number.parseInt(args[0]) : 30;
  const pattern: ArrayBuffer[] = [];
  for (let k = 0; k < 16; k++) {
    pattern.push(patternFrame(k));
  }
  try {
    const first: DisplayResult = await DisplayService.putFrame(ip, pattern[0]);
    log(`first frame code=${first.code} ms=${first.ms} err=${first.error}`);
    if (!first.ok()) {
      return;
    }
    await sequential(ip, 'seq_plain', pattern, count, '');
    await sequential(ip, 'seq_clock_overlay', pattern, Math.max(10, Math.floor(count * 2 / 3)), CLOCK_OVERLAY);

    const hb: DisplayResult[] = [];
    const tHb: number = Date.now();
    for (let i = 0; i < 5; i++) {
      hb.push(await DisplayService.heartbeat(ip));
    }
    log(JSON.stringify(summarize('heartbeat', hb, Date.now() - tHb)));

    // 两路并发：看时钟能不能同时处理两个请求
    const par: DisplayResult[] = [];
    const tPar: number = Date.now();
    const lane = async (offset: number): Promise<void> => {
      for (let i = 0; i < 10; i++) {
        par.push(await DisplayService.putFrame(ip, pattern[(i * 2 + offset) % pattern.length]));
      }
    };
    await Promise.all([lane(0), lane(1)]);
    log(JSON.stringify(summarize('parallel_2', par, Date.now() - tPar)));

    // 长度不对的帧：看错误码
    const bad: DisplayResult = await DisplayService.putFrame(ip, new ArrayBuffer(100));
    log(`short_frame code=${bad.code} ms=${bad.ms} err=${bad.error}`);

    const anim: ArrayBuffer[] = loadAnimation(ctx);
    if (anim.length > 0) {
      await playFor(ip, `animation_${anim.length}frames`, anim, 10000, '');
      await playFor(ip, `animation_${anim.length}frames_clock_overlay`, anim, 10000, CLOCK_OVERLAY);
      // 再测一次不叠时间的测试图案：Wi-Fi 一直有流量时延迟会不会变低
      await sequential(ip, 'seq_plain_warm', pattern, count, '');
    } else {
      log('animation skipped (no files/display_frames.bin)');
    }
    // 不推帧，只发心跳续期：画面应保持不变
    const hb2: DisplayResult = await DisplayService.heartbeat(ip);
    log(`heartbeat_keep code=${hb2.code} ms=${hb2.ms} err=${hb2.error}`);
  } finally {
    const stop: DisplayResult = await DisplayService.stop(ip);
    log(`stop code=${stop.code} ms=${stop.ms} err=${stop.error}`);
    const after: DisplayResult = await DisplayService.heartbeat(ip);
    log(`heartbeat_after_stop code=${after.code} ms=${after.ms} err=${after.error}`);
    log('done');
  }
}
