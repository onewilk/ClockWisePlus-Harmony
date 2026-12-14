import { ClockService } from './ClockService';
import { ClockConfig } from '../model/ClockConfig';
import { firmwareAtLeast } from './CustomFaceService';
import { DISPLAY_MIN_VERSION, DisplayResult, DisplayService } from './DisplayService';
import { frameHash, packFrame } from '../model/DisplayFrame';
import { tr } from '../common/I18n';

/** 没开 */
export const LIVE_OFF: number = 0;
/** 正在确认时钟固件 */
export const LIVE_CHECKING: number = 1;
/** 已开：推上去的画面正在时钟上显示（或等第一帧） */
export const LIVE_ON: number = 2;
/** 出错：连不上、固件太旧、时钟拒绝；info 里是原因 */
export const LIVE_ERROR: number = 3;

/** 不推帧时多久发一次心跳（时钟 120 秒不续期就恢复表盘） */
const HEARTBEAT_MS: number = 45000;
const CHECK_MS: number = 15000;
/** 推帧连续失败几次就停下报错 */
const MAX_FAILURES: number = 3;

/**
 * 一次外部显示：实时预览（表盘编辑器、手绘）和「在时钟上看看」都用它。
 *   start() 确认时钟固件支持（v4.5），push() 推画面，stop() 退出并恢复表盘。
 * 推帧只保留最新的一帧：上一帧还没推完时又来了新画面，只推最新的，不排队；和上次一样的画面不重复推。
 * 开着时每 45 秒没推帧就发一次心跳续期；时钟已经过期（心跳 409）时把最后一帧再推一次。
 * 画面只在时钟内存里，不写闪存；时钟同一时间只有一个外部画面，后推的覆盖先推的。
 */
export class LiveDisplay {
  ip: string;
  state: number = LIVE_OFF;
  info: string = '';
  /** 状态变了就回调，页面据此刷新开关和说明 */
  onChange: (state: number, info: string) => void = () => {
  };

  private pending: Uint16Array | null = null;
  private pendingClock: string = '';
  private lastPx: Uint16Array | null = null;
  private lastClock: string = '';
  private lastHash: number = -1;
  private sending: boolean = false;
  /** 时钟上正显示着我们推的画面（退出时要发 DELETE） */
  private shown: boolean = false;
  private lastSent: number = 0;
  private failures: number = 0;
  private timer: number = -1;
  /** 每次 start/stop 自增，丢掉过期的异步结果 */
  private session: number = 0;

  /** 本次运行里查到的各时钟固件版本，避免每次打开都再问一遍 */
  private static versions: Map<string, string> = new Map<string, string>();

  constructor(ip: string) {
    this.ip = ip;
  }

  /** 已知的固件版本（App 其他页面读过配置时记下） */
  static remember(ip: string, version: string): void {
    if (ip.length > 0 && version.length > 0) {
      LiveDisplay.versions.set(ip, version);
    }
  }

  /** 固件是否支持外部显示；版本号解析不了时按支持处理 */
  static supports(version: string): boolean {
    return version.length > 0 && firmwareAtLeast(version, DISPLAY_MIN_VERSION);
  }

  /** 不支持时的说明，支持时为空 */
  static reason(ip: string, version: string): string {
    if (ip.length === 0) {
      return tr('live_no_clock');
    }
    if (version.length > 0 && !LiveDisplay.supports(version)) {
      return tr('live_need_fw', String(version), String(DISPLAY_MIN_VERSION));
    }
    return '';
  }

  static knownVersion(ip: string): string {
    return LiveDisplay.versions.get(ip) ?? '';
  }

  active(): boolean {
    return this.state === LIVE_CHECKING || this.state === LIVE_ON;
  }

  private set(state: number, info: string): void {
    this.state = state;
    this.info = info;
    this.onChange(state, info);
  }

  /** 打开：先确认固件版本。返回是否可以推画面 */
  async start(): Promise<boolean> {
    if (this.active()) {
      return true;
    }
    const session: number = ++this.session;
    this.failures = 0;
    if (this.ip.length === 0) {
      this.set(LIVE_ERROR, tr('live_no_clock'));
      return false;
    }
    this.set(LIVE_CHECKING, '');
    let version: string = LiveDisplay.knownVersion(this.ip);
    if (version.length === 0) {
      try {
        const c: ClockConfig = await ClockService.fetchConfig(this.ip);
        version = c.version;
        LiveDisplay.remember(this.ip, version);
      } catch (e) {
        if (session === this.session) {
          this.set(LIVE_ERROR, tr('live_offline'));
        }
        return false;
      }
    }
    if (session !== this.session) {
      return false;
    }
    if (!LiveDisplay.supports(version)) {
      this.set(LIVE_ERROR, tr('live_need_fw', String(version), String(DISPLAY_MIN_VERSION)));
      return false;
    }
    this.set(LIVE_ON, '');
    this.startTimer();
    if (this.pending !== null) {
      this.pump();
    }
    return true;
  }

  /**
   * 推一帧（64×64 RGB565）。clock 是 X-Display-Clock 的值，空串不叠时间。
   * 没开时只记下来，开了以后推最新的一帧。
   */
  push(px: Uint16Array, clock: string): void {
    const hash: number = frameHash(px);
    if (this.pending === null && hash === this.lastHash && clock === this.lastClock && this.shown) {
      return;
    }
    this.pending = px.slice();
    this.pendingClock = clock;
    if (this.state === LIVE_ON) {
      this.pump();
    }
  }

  private async pump(): Promise<void> {
    if (this.sending) {
      return;
    }
    this.sending = true;
    const session: number = this.session;
    try {
      while (this.pending !== null && session === this.session && this.state === LIVE_ON) {
        const px: Uint16Array = this.pending;
        const clock: string = this.pendingClock;
        this.pending = null;
        const r: DisplayResult = await DisplayService.putFrame(this.ip, packFrame(px), clock);
        if (session !== this.session) {
          // 推的过程中被关掉了：这一帧可能已经显示，stop() 会负责退出
          if (r.ok()) {
            this.shown = true;
          }
          return;
        }
        if (r.ok()) {
          this.shown = true;
          this.failures = 0;
          this.lastSent = Date.now();
          this.lastPx = px;
          this.lastClock = clock;
          this.lastHash = frameHash(px);
          if (this.info.length > 0) {
            this.set(LIVE_ON, '');
          }
        } else if (++this.failures >= MAX_FAILURES) {
          this.stopTimer();
          this.set(LIVE_ERROR, r.code === 0 ? tr('live_offline') : tr('live_rejected', String(r.code)));
          return;
        } else if (this.pending === null) {
          // 偶尔失败：这一帧稍后重推
          this.pending = px;
          this.pendingClock = clock;
        }
      }
    } finally {
      this.sending = false;
    }
  }

  private startTimer(): void {
    this.stopTimer();
    this.timer = setInterval(() => {
      this.keepAlive();
    }, CHECK_MS);
  }

  private stopTimer(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  /** 一段时间没推帧就发心跳；时钟已经过期（409）就把最后一帧再推一次 */
  private async keepAlive(): Promise<void> {
    if (this.state !== LIVE_ON || this.sending || !this.shown || Date.now() - this.lastSent < HEARTBEAT_MS) {
      return;
    }
    const session: number = this.session;
    const r: DisplayResult = await DisplayService.heartbeat(this.ip);
    if (session !== this.session) {
      return;
    }
    if (r.ok()) {
      this.lastSent = Date.now();
    } else if (r.code === 409 && this.lastPx !== null) {
      this.lastHash = -1;
      this.push(this.lastPx, this.lastClock);
    }
  }

  /** 关掉：退出外部显示，时钟恢复原表盘 */
  async stop(): Promise<void> {
    this.session++;
    this.stopTimer();
    this.pending = null;
    const wasShown: boolean = this.shown || this.sending;
    this.shown = false;
    this.lastHash = -1;
    if (this.state !== LIVE_OFF) {
      this.set(LIVE_OFF, '');
    }
    if (wasShown && this.ip.length > 0) {
      // 正在推的那一帧先推完，否则时钟可能先收到退出、再收到这一帧，又显示 2 分钟
      const t0: number = Date.now();
      while (this.sending && Date.now() - t0 < 3000) {
        await sleep(50);
      }
      await DisplayService.stop(this.ip);
    }
  }
}

export function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(resolve, ms);
  });
}
