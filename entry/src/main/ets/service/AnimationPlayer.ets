import { DisplayResult, DisplayService } from './DisplayService';
import { Timeline } from '../model/DisplayFrame';
import { sleep } from './LiveDisplay';
import { tr } from '../common/I18n';

/** 停着 */
export const PLAYER_STOPPED: number = 0;
/** 正在推帧 */
export const PLAYER_PLAYING: number = 1;
/** 暂停：时钟停在当前这一帧，只发心跳 */
export const PLAYER_PAUSED: number = 2;
/** 出错停下（连不上、时钟拒绝），error 里是原因 */
export const PLAYER_ERROR: number = 3;

const HEARTBEAT_MS: number = 45000;
const MAX_FAILURES: number = 5;
/** 实际帧率按最近 3 秒统计 */
const FPS_WINDOW_MS: number = 3000;

/**
 * 时钟动画的播放器：只负责按时间把处理好的帧推给时钟（固件 v4.5 外部显示）。
 *   - 按每帧的停留时间排出时间轴，推的时候看「现在该显示哪一帧」，来不及就跳过中间的，动作快慢不变；
 *   - 同一时间只发一个请求（时钟一次只处理一个，并发没有好处）；
 *   - 换内容（改了取景、颜色、循环）时不中断，下一帧就用新的；
 *   - 暂停时只发心跳，时钟停在当前帧；停止时退出外部显示，时钟恢复原表盘。
 * 帧都是打包好的 8192 字节请求体，播放时不做任何图像处理。
 */
export class AnimationPlayer {
  ip: string;
  state: number = PLAYER_STOPPED;
  error: string = '';
  /** 最近 3 秒实际每秒推了几帧 */
  fps: number = 0;
  onChange: () => void = () => {
  };

  private frames: ArrayBuffer[] = [];
  private order: number[] = [];
  private timeline: Timeline = new Timeline([]);
  private clock: string = '';
  private rev: number = 0;
  private sentRev: number = -1;
  private lastIndex: number = -1;
  private t0: number = 0;
  private sending: boolean = false;
  private shown: boolean = false;
  private session: number = 0;
  private failures: number = 0;
  private sentTimes: number[] = [];
  private lastSent: number = 0;
  private timer: number = -1;

  constructor(ip: string) {
    this.ip = ip;
  }

  /**
   * 换内容：frames 是每个源帧打包好的请求体，order 是播放顺序（源帧下标），durations 是 order 每项停留的毫秒数，
   * clock 是 X-Display-Clock（空串不叠时间）。正在播放时保持进度接着播。
   */
  setContent(frames: ArrayBuffer[], order: number[], durations: number[], clock: string): void {
    this.frames = frames;
    this.order = order;
    this.timeline = new Timeline(durations);
    this.clock = clock;
    this.rev++;
  }

  hasContent(): boolean {
    return this.order.length > 0 && this.frames.length > 0;
  }

  /** 播放到哪一项（order 下标），给手机上的预览对齐用 */
  position(): number {
    if (this.state !== PLAYER_PLAYING && this.state !== PLAYER_PAUSED) {
      return -1;
    }
    return this.lastIndex;
  }

  private set(state: number, error: string = ''): void {
    this.state = state;
    this.error = error;
    this.onChange();
  }

  play(): void {
    if (!this.hasContent() || this.state === PLAYER_PLAYING) {
      return;
    }
    const resume: boolean = this.state === PLAYER_PAUSED;
    const session: number = ++this.session;
    this.failures = 0;
    this.sentTimes = [];
    // 暂停后继续：从暂停的那一帧接着播
    const at: number = resume && this.lastIndex >= 0 ? this.timeline.startOf(this.lastIndex) : 0;
    this.t0 = Date.now() - at;
    this.lastIndex = -1;
    this.set(PLAYER_PLAYING);
    this.startTimer();
    this.loop(session);
  }

  pause(): void {
    if (this.state !== PLAYER_PLAYING) {
      return;
    }
    this.session++;
    this.fps = 0;
    this.set(PLAYER_PAUSED);
  }

  private async loop(session: number): Promise<void> {
    while (session === this.session && this.state === PLAYER_PLAYING) {
      const index: number = this.timeline.at(Date.now() - this.t0);
      if (index === this.lastIndex && this.sentRev === this.rev) {
        await sleep(12);
        continue;
      }
      const rev: number = this.rev;
      const frame: ArrayBuffer | undefined = this.frames[this.order[index]];
      if (frame === undefined) {
        await sleep(30);
        continue;
      }
      this.sending = true;
      const r: DisplayResult = await DisplayService.putFrame(this.ip, frame, this.clock);
      this.sending = false;
      if (session !== this.session) {
        if (r.ok()) {
          this.shown = true;
        }
        return;
      }
      if (r.ok()) {
        this.shown = true;
        this.failures = 0;
        this.lastIndex = index;
        this.sentRev = rev;
        const now: number = Date.now();
        this.lastSent = now;
        this.sentTimes.push(now);
        while (this.sentTimes.length > 0 && now - this.sentTimes[0] > FPS_WINDOW_MS) {
          this.sentTimes.shift();
        }
        const fps: number = this.sentTimes.length > 1 ?
          Math.round((this.sentTimes.length - 1) * 10000 / Math.max(1, now - this.sentTimes[0])) / 10 : 0;
        if (Math.abs(fps - this.fps) >= 0.1) {
          this.fps = fps;
          this.onChange();
        }
      } else if (++this.failures >= MAX_FAILURES) {
        this.session++;
        this.stopTimer();
        this.fps = 0;
        this.set(PLAYER_ERROR, r.code === 0 ? tr('live_offline') : tr('live_rejected', String(r.code)));
        return;
      } else {
        await sleep(200);
      }
    }
  }

  private startTimer(): void {
    if (this.timer >= 0) {
      return;
    }
    this.timer = setInterval(() => {
      this.keepAlive();
    }, 15000);
  }

  private stopTimer(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  /** 暂停时续期，过期了就把当前帧再推一次 */
  private async keepAlive(): Promise<void> {
    if (this.state !== PLAYER_PAUSED || !this.shown || Date.now() - this.lastSent < HEARTBEAT_MS) {
      return;
    }
    const r: DisplayResult = await DisplayService.heartbeat(this.ip);
    if (r.ok()) {
      this.lastSent = Date.now();
    } else if (r.code === 409 && this.lastIndex >= 0) {
      const frame: ArrayBuffer | undefined = this.frames[this.order[this.lastIndex]];
      if (frame !== undefined && (await DisplayService.putFrame(this.ip, frame, this.clock)).ok()) {
        this.lastSent = Date.now();
      }
    }
  }

  /** 停止并退出外部显示，时钟恢复原表盘 */
  async stop(): Promise<void> {
    this.session++;
    this.stopTimer();
    this.fps = 0;
    const wasShown: boolean = this.shown || this.sending;
    this.shown = false;
    this.lastIndex = -1;
    if (this.state !== PLAYER_STOPPED) {
      this.set(PLAYER_STOPPED);
    }
    if (wasShown && this.ip.length > 0) {
      const t0: number = Date.now();
      while (this.sending && Date.now() - t0 < 3000) {
        await sleep(50);
      }
      await DisplayService.stop(this.ip);
    }
  }
}
