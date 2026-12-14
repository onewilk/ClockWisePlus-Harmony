import { window } from '@kit.ArkUI';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { picker } from '@kit.CoreFileKit';
import { T, Card, AppBar, Segmented, GhostButton, PrimaryButton, Chip, ToggleRow, SliderRow } from '../components/UI';
import { ColorRow } from '../components/ColorRow';
import { Ui } from '../common/Ui';
import { CwfFiles } from '../common/CwfFiles';
import { CwfPainter } from '../common/CwfPainter';
import {
  AnimSource, PickedMedia, VideoInfo, KIND_ANIMATED, KIND_VIDEO, KIND_MOVING, KIND_STILL, MAX_CLIP_MS, classifyFile,
  classifyPhoto, cleanMovingCache, exportMovingVideo, loadImageAnimation, loadVideoFrames, probeVideo
} from '../common/AnimationSource';
import { AnimationProcessor, FrameCrop } from '../common/AnimationProcessor';
import {
  FaceDesign, FONT_ORDER, SIDE, backingOptions, fontNames, NamedValue, encodeFace, layoutTime, renderTimeOver
} from '../model/CustomFace';
import { LoopPick, Timeline, clockHeader, findLoop, packFrame, playOrder, reduceFrames } from '../model/DisplayFrame';
import { PixelCanvas } from '../model/PixelArt';
import { FaceFileParam, IpParam } from '../model/Route';
import { ClockService } from '../service/ClockService';
import { ClockConfig } from '../model/ClockConfig';
import { LiveDisplay, sleep } from '../service/LiveDisplay';
import { AnimationPlayer, PLAYER_ERROR, PLAYER_PAUSED, PLAYER_PLAYING, PLAYER_STOPPED } from '../service/AnimationPlayer';
import { tr } from '../common/I18n';

const PREVIEW_MS: number = 40;
const MIN_ZOOM: number = 1;
const MAX_ZOOM: number = 4;
/** 颜色精简的选项，0 为原色（外部显示支持完整的 RGB565，不限 256 色） */
const COLOR_OPTIONS: number[] = [0, 64, 32, 16, 8];
const SPEEDS: number[] = [0.5, 1, 2];
/** 叠加时间的位置：上、中、下（时间中心的 y，排版时会夹到屏幕内） */
const TIME_Y: number[] = [8, 32, 56];
/** 自动找循环点：循环段至少 1 秒 */
const MIN_LOOP_MS: number = 1000;
/** 处理时每批多少帧，批与批之间让出主线程，界面不卡 */
const BATCH: number = 12;

class Finger {
  x: number;
  y: number;

  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}

/**
 * 时钟动画（固件 v4.5 外部显示）：把 GIF、视频或动态照片在时钟上循环播放。
 *   1. 解码 / 抽帧（AnimationSource）：只在换素材、改视频截取段时做；
 *   2. 处理：按取景缩到 64×64、所有帧共用一套颜色精简、按循环设置排出播放顺序和每帧时长；
 *      改设置只重做这一步，结果整组交给播放器，时钟上马上换成新效果；
 *   3. 播放（AnimationPlayer）：按时间推帧，来不及就跳帧；时间由时钟自己叠（X-Display-Clock）。
 * 动画存不进时钟（28 号表盘只能存一张静态图）：要 App 开着、和时钟在同一个网络，
 * 离开本页就停止并恢复原表盘；可以把当前这一帧存成自定义表盘。
 */
@Entry
@Component
struct ClockAnimationPage {
  @State ip: string = '';
  @State version: string = '';
  @State wide: boolean = false;
  @State canvasSize: number = 320;
  // 素材
  @State hasSource: boolean = false;
  @State kind: number = KIND_ANIMATED;
  @State sourceInfo: string = '';
  @State loading: boolean = false;
  @State loadingText: string = '';
  @State processing: boolean = false;
  // 视频截取（秒）
  @State clipStart: number = 0;
  @State clipLength: number = 10;
  @State videoSeconds: number = 0;
  // 取景
  @State fit: boolean = false;
  @State zoom: number = 1;
  // 颜色、循环、速度
  @State colors: number = 0;
  @State pingpong: boolean = false;
  @State loopStart: number = -1;
  @State loopEnd: number = -1;
  @State loopNote: string = '';
  @State speed: number = 1;
  // 叠加时间
  @State timeOn: boolean = false;
  @State timePos: number = 2;
  @State fontId: number = FONT_ORDER[0];
  @State inkDefault: boolean = true;
  @State inkValue: number = 0xffff;
  @State backingStyle: number = 3;
  // 播放
  @State playState: number = PLAYER_STOPPED;
  @State fps: number = 0;
  @State playError: string = '';

  private source: AnimSource | null = null;
  private videoInfo: VideoInfo | null = null;
  private crop: FrameCrop = new FrameCrop();
  private processor: AnimationProcessor = new AnimationProcessor();
  private cropped: Uint16Array[] = [];
  private colored: Uint16Array[] = [];
  private packed: ArrayBuffer[] = [];
  private order: number[] = [];
  private timeline: Timeline = new Timeline([]);
  private design: FaceDesign = new FaceDesign();
  private player: AnimationPlayer = new AnimationPlayer('');
  private painter: CwfPainter = new CwfPainter();
  private ctx: CanvasRenderingContext2D = CwfPainter.newPxContext();
  private ready: boolean = false;
  private timer: number = -1;
  private t0: number = Date.now();
  /** 每次重新处理自增，丢掉过时的处理结果 */
  private processRev: number = 0;
  /** 每次换素材自增，抽帧中途换了素材就停下 */
  private loadRev: number = 0;
  /** 拖动、缩放时只预览当前帧，松手后再整组处理 */
  private gesturing: boolean = false;
  private fingers: Map<number, Finger> = new Map<number, Finger>();
  private g0x: number = 0;
  private g0y: number = 0;
  private startX: number = 0;
  private startY: number = 0;
  private startDist: number = 1;
  private startZoom: number = 1;
  private keepOn: boolean = false;

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg, 2500);
  }

  aboutToAppear(): void {
    const p = Ui.params(this.getUIContext()) as IpParam;
    if (p !== undefined && p.ip !== undefined) {
      this.ip = p.ip;
    }
    this.player = new AnimationPlayer(this.ip);
    this.player.onChange = () => {
      this.playState = this.player.state;
      this.fps = this.player.fps;
      this.playError = this.player.error;
      this.setKeepScreenOn(this.player.state === PLAYER_PLAYING);
    };
    this.design.backingStyle = this.backingStyle;
    this.version = LiveDisplay.knownVersion(this.ip);
    if (this.ip.length > 0 && this.version.length === 0) {
      this.checkVersion();
    }
    cleanMovingCache(Ui.abilityContext(this.getUIContext()));
  }

  private async checkVersion(): Promise<void> {
    try {
      const c: ClockConfig = await ClockService.fetchConfig(this.ip);
      LiveDisplay.remember(this.ip, c.version);
      this.version = c.version;
    } catch (e) {
      // 连不上：播放时再报错
    }
  }

  onPageShow(): void {
    this.startPreview();
  }

  onPageHide(): void {
    // 离开本页（包括切到后台、去编辑器）就停止，时钟恢复原表盘
    this.stopPreview();
    this.player.stop();
  }

  aboutToDisappear(): void {
    this.stopPreview();
    this.player.stop();
    this.setKeepScreenOn(false);
    this.loadRev++;
    this.processRev++;
    if (this.source !== null) {
      this.source.release();
      this.source = null;
    }
    this.painter.release();
  }

  private setKeepScreenOn(on: boolean): void {
    if (on === this.keepOn) {
      return;
    }
    this.keepOn = on;
    window.getLastWindow(Ui.abilityContext(this.getUIContext())).then((w: window.Window) => {
      w.setWindowKeepScreenOn(on).catch(() => {
      });
    }).catch(() => {
    });
  }

  /** 不能在时钟上播放的原因；能播放时为空 */
  private playBlock(): string {
    return LiveDisplay.reason(this.ip, this.version);
  }

  // ---- 选素材 ----

  private async pickFromAlbum(): Promise<void> {
    if (this.loading) {
      return;
    }
    let uri: string = '';
    try {
      const opts = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE;
      opts.maxSelectNumber = 1;
      const r = await new photoAccessHelper.PhotoViewPicker().select(opts);
      uri = r.photoUris.length > 0 ? r.photoUris[0] : '';
    } catch (e) {
      uri = '';
    }
    if (uri.length > 0) {
      const media: PickedMedia = await classifyPhoto(Ui.abilityContext(this.getUIContext()), uri);
      await this.open(media);
    }
  }

  private async pickFromFiles(): Promise<void> {
    if (this.loading) {
      return;
    }
    let uri: string = '';
    try {
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      const uris: string[] = await new picker.DocumentViewPicker(Ui.abilityContext(this.getUIContext())).select(opts);
      uri = uris.length > 0 ? uris[0] : '';
    } catch (e) {
      uri = '';
    }
    if (uri.length > 0) {
      await this.open(classifyFile(uri));
    }
  }

  private async open(media: PickedMedia): Promise<void> {
    const rev: number = ++this.loadRev;
    await this.player.stop();
    this.loading = true;
    this.loadingText = tr('anim_loading');
    try {
      let src: AnimSource;
      if (media.kind === KIND_VIDEO || media.kind === KIND_MOVING) {
        let path: string = media.uri;
        if (media.kind === KIND_MOVING) {
          this.loadingText = tr('anim_loading_moving');
          try {
            path = await exportMovingVideo(Ui.abilityContext(this.getUIContext()), media.uri);
          } catch (e) {
            // 取不出动态照片里的视频：先按普通照片显示
            this.toast(tr('anim_moving_failed'));
            const still: AnimSource = await loadImageAnimation(media.uri);
            if (rev !== this.loadRev) {
              still.release();
              return;
            }
            still.name = media.name;
            this.videoInfo = null;
            this.useSource(still, true);
            return;
          }
        }
        const info: VideoInfo = await probeVideo(path);
        if (rev !== this.loadRev) {
          return;
        }
        this.videoInfo = info;
        this.videoSeconds = Math.max(0.1, info.durationMs / 1000);
        this.clipStart = 0;
        this.clipLength = Math.min(MAX_CLIP_MS, info.durationMs) / 1000;
        src = await this.extract(path, info, 0, Math.min(MAX_CLIP_MS, info.durationMs), rev);
        src.kind = media.kind;
      } else {
        src = await loadImageAnimation(media.uri);
        this.videoInfo = null;
      }
      if (rev !== this.loadRev) {
        src.release();
        return;
      }
      if (src.frames.length === 0) {
        throw new Error('no frames');
      }
      src.name = media.name;
      this.useSource(src, true);
    } catch (e) {
      if (rev === this.loadRev) {
        this.toast(tr('anim_load_failed'));
      }
    } finally {
      if (rev === this.loadRev) {
        this.loading = false;
      }
    }
  }

  private async extract(path: string, info: VideoInfo, startMs: number, lengthMs: number, rev: number): Promise<AnimSource> {
    return loadVideoFrames(path, info, startMs, lengthMs, (done: number, total: number) => {
      if (rev === this.loadRev) {
        this.loadingText = tr('anim_extracting', String(done), String(total));
      }
    }, () => rev !== this.loadRev);
  }

  /** 改了视频截取段：重新抽帧，取景和其他设置保留 */
  private async reclip(): Promise<void> {
    if (this.source === null || this.videoInfo === null || this.source.videoPath.length === 0) {
      return;
    }
    const rev: number = ++this.loadRev;
    const path: string = this.source.videoPath;
    const kind: number = this.source.kind;
    const name: string = this.source.name;
    this.loading = true;
    try {
      const src: AnimSource = await this.extract(path, this.videoInfo, Math.round(this.clipStart * 1000),
        Math.round(this.clipLength * 1000), rev);
      if (rev !== this.loadRev) {
        src.release();
        return;
      }
      src.kind = kind;
      src.name = name;
      this.useSource(src, false);
    } catch (e) {
      if (rev === this.loadRev) {
        this.toast(tr('anim_load_failed'));
      }
    } finally {
      if (rev === this.loadRev) {
        this.loading = false;
      }
    }
  }

  private useSource(src: AnimSource, fresh: boolean): void {
    if (this.source !== null) {
      this.source.release();
    }
    this.source = src;
    this.kind = src.kind;
    this.hasSource = true;
    this.loopStart = -1;
    this.loopEnd = -1;
    this.loopNote = '';
    if (fresh) {
      this.crop = new FrameCrop();
      this.fit = false;
      this.zoom = MIN_ZOOM;
      // 动态照片首尾通常接不上，默认来回播放
      this.pingpong = src.kind === KIND_MOVING;
    }
    this.sourceInfo = this.describe(src);
    this.reprocess();
  }

  private describe(src: AnimSource): string {
    const seconds: string = (src.totalMs() / 1000).toFixed(1);
    if (src.kind === KIND_STILL) {
      return tr('anim_info_still', String(src.name));
    }
    if (src.kind === KIND_VIDEO || src.kind === KIND_MOVING) {
      return src.kind === KIND_MOVING ? tr('anim_info_moving', String(src.frames.length), seconds) :
        tr('anim_info_video', String(src.frames.length), seconds);
    }
    return tr('anim_info_gif', String(src.frames.length), seconds);
  }

  // ---- 处理：取景 → 颜色 → 顺序，结果交给播放器 ----

  /** 从取景开始整组重做（分批，界面不卡；有更新的处理开始就丢掉这次的） */
  private async reprocess(): Promise<void> {
    const src: AnimSource | null = this.source;
    if (src === null) {
      return;
    }
    const rev: number = ++this.processRev;
    this.processing = true;
    AnimationProcessor.clamp(this.crop, src.width, src.height);
    const crop: FrameCrop = this.crop.copy();
    const out: Uint16Array[] = [];
    for (let i = 0; i < src.frames.length; i++) {
      out.push(this.processor.crop(src.frames[i], src.width, src.height, crop));
      if ((i + 1) % BATCH === 0) {
        await sleep(0);
        if (rev !== this.processRev || this.source !== src) {
          return;
        }
      }
    }
    this.cropped = out;
    this.recolor(rev);
  }

  /** 从颜色精简开始重做 */
  private recolor(fromRev: number = -1): void {
    if (this.source === null || this.cropped.length === 0) {
      return;
    }
    const rev: number = fromRev >= 0 ? fromRev : ++this.processRev;
    const frames: Uint16Array[] = this.cropped.map((f: Uint16Array) => f.slice());
    if (this.colors > 0) {
      reduceFrames(frames, this.colors);
    }
    if (rev !== this.processRev) {
      return;
    }
    this.colored = frames;
    this.packed = frames.map((f: Uint16Array) => packFrame(f));
    this.processing = false;
    this.reorder();
  }

  private loopRange(): number[] {
    const n: number = this.colored.length;
    if (this.loopStart < 0 || this.loopEnd < this.loopStart || this.loopEnd >= n) {
      return [0, Math.max(0, n - 1)];
    }
    return [this.loopStart, this.loopEnd];
  }

  /** 从播放顺序开始重做：循环段、来回播放、速度、叠加时间 */
  private reorder(): void {
    const src: AnimSource | null = this.source;
    if (src === null || this.packed.length === 0) {
      return;
    }
    const range: number[] = this.loopRange();
    this.order = playOrder(range[0], range[1], this.pingpong);
    const durations: number[] = this.order.map((i: number) => Math.max(10, src.delays[i] / this.speed));
    this.timeline = new Timeline(durations);
    this.player.setContent(this.packed, this.order, durations, this.header());
  }

  private header(): string {
    if (!this.timeOn) {
      return '';
    }
    this.syncDesign();
    return clockHeader(this.design);
  }

  private syncDesign(): void {
    this.design.x = SIDE / 2;
    this.design.y = TIME_Y[this.timePos];
    this.design.fontId = this.fontId;
    this.design.inkDefault = this.inkDefault;
    this.design.ink = this.inkValue;
    this.design.backingStyle = this.backingStyle;
    this.design.backingAuto = true;
  }

  private autoLoop(): void {
    const src: AnimSource | null = this.source;
    if (src === null || this.colored.length < 3) {
      return;
    }
    const avg: number = src.totalMs() / Math.max(1, src.frames.length);
    const pick: LoopPick | null = findLoop(this.colored, Math.max(2, Math.round(MIN_LOOP_MS / Math.max(1, avg))));
    if (pick === null) {
      this.loopNote = tr('anim_loop_too_short');
      return;
    }
    this.pingpong = false;
    if (pick.start === 0 && pick.end === this.colored.length - 1) {
      // 整段本来就首尾相接：按全部帧循环
      this.loopStart = -1;
      this.loopEnd = -1;
      this.loopNote = tr('anim_loop_whole');
    } else {
      this.loopStart = pick.start;
      this.loopEnd = pick.end;
      this.loopNote = pick.smooth() ? tr('anim_loop_smooth') : tr('anim_loop_rough');
    }
    this.reorder();
  }

  private resetLoop(): void {
    this.loopStart = -1;
    this.loopEnd = -1;
    this.loopNote = '';
    this.reorder();
  }

  /** 先读状态变量（processing、循环段、速度）再判断：处理是异步完成的，这样处理完界面会刷新 */
  private loopText(): string {
    const busy: boolean = this.processing;
    const start: number = this.loopStart;
    const end: number = this.loopEnd;
    const speed: number = this.speed;
    const src: AnimSource | null = this.source;
    if (busy || src === null || this.colored.length === 0 || start < -1 || end < -1 || speed <= 0) {
      return '';
    }
    const range: number[] = this.loopRange();
    let ms: number = 0;
    for (let i = range[0]; i <= range[1]; i++) {
      ms += src.delays[i];
    }
    return tr('anim_loop_range', String(range[0] + 1), String(range[1] + 1), String(this.colored.length),
      (ms / 1000 / this.speed).toFixed(1));
  }

  // ---- 手机上的预览 ----

  private startPreview(): void {
    if (this.timer < 0) {
      this.timer = setInterval(() => {
        this.paint();
      }, PREVIEW_MS);
    }
  }

  private stopPreview(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private nowText(): string {
    const d = new Date();
    const two = (n: number): string => n < 10 ? '0' + n : '' + n;
    return `${two(d.getHours())}:${two(d.getMinutes())}`;
  }

  /** 当前该显示的源帧下标：在时钟上播放时跟着时钟走，否则按本地时间轴 */
  private currentIndex(): number {
    if (this.order.length === 0) {
      return -1;
    }
    const pos: number = this.player.position();
    const k: number = pos >= 0 && pos < this.order.length ? pos : this.timeline.at(Date.now() - this.t0);
    return this.order[Math.min(k, this.order.length - 1)];
  }

  private currentFrame(): Uint16Array | null {
    const src: AnimSource | null = this.source;
    const i: number = this.currentIndex();
    if (src === null || i < 0) {
      return null;
    }
    if (this.gesturing || this.colored.length !== src.frames.length) {
      AnimationProcessor.clamp(this.crop, src.width, src.height);
      return this.processor.crop(src.frames[Math.min(i, src.frames.length - 1)], src.width, src.height, this.crop);
    }
    return this.colored[i];
  }

  private paint(): void {
    if (!this.ready) {
      return;
    }
    const frame: Uint16Array | null = this.currentFrame();
    if (frame === null) {
      return;
    }
    if (this.timeOn) {
      this.syncDesign();
      this.painter.paint(this.ctx, renderTimeOver(frame, this.design, this.nowText()));
    } else {
      this.painter.paint(this.ctx, frame);
    }
  }

  private fitCanvas(width: number): void {
    const size: number = Math.max(192, Math.min(this.wide ? 448 : 384, Math.floor(width / SIDE) * SIDE));
    if (size !== this.canvasSize) {
      this.canvasSize = size;
    }
  }

  // ---- 拖动移动画面、双指缩放 ----

  private toGrid(v: number): number {
    return v * SIDE / this.canvasSize;
  }

  private onCanvasTouch(e: TouchEvent): void {
    if (this.source === null) {
      return;
    }
    const before: number = this.fingers.size;
    if (e.type === TouchType.Cancel) {
      this.fingers.clear();
    } else {
      for (let i = 0; i < e.changedTouches.length; i++) {
        const t: TouchObject = e.changedTouches[i];
        if (t.type === TouchType.Down) {
          this.fingers.set(t.id, new Finger(t.x, t.y));
        } else if (t.type === TouchType.Up || t.type === TouchType.Cancel) {
          this.fingers.delete(t.id);
        }
      }
      if (e.type === TouchType.Move) {
        for (let i = 0; i < e.touches.length; i++) {
          const t: TouchObject = e.touches[i];
          if (this.fingers.has(t.id)) {
            this.fingers.set(t.id, new Finger(t.x, t.y));
          }
        }
      }
    }
    const pts: Finger[] = Array.from(this.fingers.values());
    if (this.fingers.size !== before) {
      if (pts.length === 0) {
        this.gesturing = false;
        this.reprocess();
        return;
      }
      this.gesturing = true;
      this.startX = this.crop.offsetX;
      this.startY = this.crop.offsetY;
      this.startZoom = this.zoom;
      if (pts.length >= 2) {
        this.startDist = Math.max(1, Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y));
      } else {
        this.g0x = this.toGrid(pts[0].x);
        this.g0y = this.toGrid(pts[0].y);
      }
    } else if (e.type === TouchType.Move) {
      if (pts.length >= 2) {
        const dist: number = Math.max(1, Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y));
        this.setZoom(this.startZoom * dist / this.startDist, false);
      } else if (pts.length === 1) {
        this.crop.offsetX = this.startX + this.toGrid(pts[0].x) - this.g0x;
        this.crop.offsetY = this.startY + this.toGrid(pts[0].y) - this.g0y;
      }
    }
  }

  private setZoom(z: number, commit: boolean): void {
    const v: number = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, z));
    this.zoom = v;
    this.crop.zoom = v;
    if (commit) {
      this.gesturing = false;
      this.reprocess();
    } else {
      this.gesturing = true;
    }
  }

  // ---- 播放 ----

  private togglePlay(): void {
    if (this.playState === PLAYER_PLAYING) {
      this.player.pause();
      return;
    }
    if (this.playBlock().length > 0 || !this.player.hasContent()) {
      return;
    }
    this.player.play();
  }

  private playStatus(): string {
    if (this.playState === PLAYER_ERROR) {
      return this.playError;
    }
    if (this.playState === PLAYER_PLAYING) {
      return this.fps > 0 ? tr('anim_playing_fps', this.fps.toFixed(1)) : tr('anim_playing');
    }
    if (this.playState === PLAYER_PAUSED) {
      return tr('anim_paused');
    }
    const block: string = this.playBlock();
    return block.length > 0 ? block : tr('anim_play_hint');
  }

  /** 把预览里现在这一帧存成自定义表盘：带到表盘编辑器里，调整后保存 */
  private saveFrameAsFace(): void {
    const frame: Uint16Array | null = this.currentFrame();
    if (frame === null) {
      return;
    }
    try {
      const canvas = new PixelCanvas();
      canvas.px.set(frame);
      const d = new FaceDesign();
      d.background = canvas.toBackground();
      if (this.timeOn) {
        this.syncDesign();
        d.x = this.design.x;
        d.y = this.design.y;
        d.fontId = this.design.fontId;
        d.inkDefault = this.design.inkDefault;
        d.ink = this.design.ink;
        d.backingStyle = this.design.backingStyle;
      }
      layoutTime(d);
      const path: string = CwfFiles.writeCache(Ui.abilityContext(this.getUIContext()), encodeFace(d), 'animation_frame.cwf');
      Ui.push(this.getUIContext(), 'pages/CustomFaceEditorPage', new FaceFileParam(this.ip, path));
    } catch (e) {
      this.toast(tr('face_editor_failed'));
    }
  }

  // ---- 界面 ----

  private optionIndex(opts: NamedValue[], value: number): number {
    for (let i = 0; i < opts.length; i++) {
      if (opts[i].value === value) {
        return i;
      }
    }
    return 0;
  }

  @Builder
  previewCard() {
    Card() {
      Column({ space: 10 }) {
        Stack() {
          Canvas(this.ctx)
            .width(this.canvasSize)
            .height(this.canvasSize)
            .backgroundColor('#000000')
            .onReady(() => {
              this.ready = true;
              this.paint();
            })
            .onTouch((e: TouchEvent) => {
              this.onCanvasTouch(e);
            })
            .gesture(PanGesture({ fingers: 1, distance: 1 }))
          if (!this.hasSource && !this.loading) {
            Text(tr('anim_empty'))
              .fontSize(13)
              .fontColor(T.sub)
              .textAlign(TextAlign.Center)
              .padding(20)
          }
          if (this.loading) {
            Column({ space: 8 }) {
              LoadingProgress().width(36).height(36).color(T.accent)
              Text(this.loadingText).fontSize(12).fontColor(T.sub)
            }
          }
        }
        .width('100%')

        if (this.hasSource) {
          Text(this.sourceInfo).fontSize(11).fontColor(T.dim).lineHeight(16).width('100%')
        }
        Row({ space: 10 }) {
          GhostButton({ text: tr('anim_pick_album'), onTap: () => {
            this.pickFromAlbum();
          } })
            .layoutWeight(1)
          GhostButton({ text: tr('anim_pick_file'), onTap: () => {
            this.pickFromFiles();
          } })
            .layoutWeight(1)
        }
        .width('100%')
        Text(this.hasSource ? tr('anim_drag_hint') : tr('anim_sources_hint'))
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)
          .width('100%')
      }
      .width('100%')
      .onAreaChange((o: Area, n: Area) => {
        this.fitCanvas(Number(n.width));
      })
    }
  }

  @Builder
  playCard() {
    Card({ title: tr('anim_play_title') }) {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          PrimaryButton({
            text: this.playState === PLAYER_PLAYING ? tr('anim_pause') :
              (this.playState === PLAYER_PAUSED ? tr('anim_resume') : tr('anim_play')),
            active: this.hasSource && !this.loading && !this.processing && this.playBlock().length === 0,
            onTap: () => {
              this.togglePlay();
            }
          })
            .layoutWeight(1)
          if (this.playState === PLAYER_PLAYING || this.playState === PLAYER_PAUSED) {
            GhostButton({ text: tr('anim_stop'), onTap: () => {
              this.player.stop();
            } })
              .width(96)
          }
        }
        .width('100%')
        Text(this.playStatus())
          .fontSize(12)
          .fontColor(this.playState === PLAYER_ERROR ? T.accent : (this.playState === PLAYER_PLAYING ? T.green : T.sub))
          .lineHeight(18)
          .width('100%')
        Text(tr('anim_play_note')).fontSize(11).fontColor(T.dim).lineHeight(16).width('100%')
      }
      .width('100%')
    }
  }

  @Builder
  clipCard() {
    Card({ title: tr('anim_clip_title'), subtitle: tr('anim_clip_total', this.videoSeconds.toFixed(1)) }) {
      Column({ space: 4 }) {
        SliderRow({
          label: tr('anim_clip_start'),
          value: this.clipStart,
          min: 0,
          max: Math.max(0.1, this.videoSeconds - 0.5),
          step: 0.1,
          digits: 1,
          onSlide: (v: number) => {
            this.clipStart = v;
          },
          onSlideEnd: () => {
            this.reclip();
          }
        })
        SliderRow({
          label: tr('anim_clip_length'),
          value: this.clipLength,
          min: 1,
          max: Math.max(1, Math.min(MAX_CLIP_MS / 1000, this.videoSeconds)),
          step: 0.5,
          digits: 1,
          onSlide: (v: number) => {
            this.clipLength = v;
          },
          onSlideEnd: () => {
            this.reclip();
          }
        })
        Text(tr('anim_clip_hint')).fontSize(11).fontColor(T.dim).lineHeight(16)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  framingCard() {
    Card({ title: tr('anim_framing') }) {
      Column({ space: 10 }) {
        Segmented({
          options: [tr('anim_fill'), tr('anim_fit')],
          selected: this.fit ? 1 : 0,
          onSelect: (i: number) => {
            this.fit = i === 1;
            this.crop.fit = this.fit;
            this.crop.offsetX = 0;
            this.crop.offsetY = 0;
            this.reprocess();
          }
        })
        Row({ space: 10 }) {
          Text(tr('editor_zoom')).fontSize(13).fontColor(T.sub)
          Slider({ value: this.zoom, min: MIN_ZOOM, max: MAX_ZOOM, step: 0.01 })
            .selectedColor(T.accent)
            .trackColor(T.bgSoft)
            .layoutWeight(1)
            .onChange((v: number, mode: SliderChangeMode) => {
              this.setZoom(v, mode === SliderChangeMode.End || mode === SliderChangeMode.Click);
            })
          Text(`${this.zoom.toFixed(1)}×`).fontSize(12).fontColor(T.text).width(40).textAlign(TextAlign.End)
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  colorCard() {
    Card({ title: tr('anim_colors') }) {
      Column({ space: 10 }) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(COLOR_OPTIONS, (n: number) => {
            Chip({
              label: n === 0 ? tr('anim_colors_original') : tr('anim_colors_n', String(n)),
              selected: this.colors === n,
              onTap: () => {
                this.colors = n;
                this.recolor();
              }
            })
          }, (n: number) => `${n}`)
        }
        Text(tr('anim_colors_hint')).fontSize(11).fontColor(T.dim).lineHeight(16)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  loopCard() {
    Card({ title: tr('anim_loop') }) {
      Column({ space: 10 }) {
        Segmented({
          options: [tr('anim_loop_repeat'), tr('anim_loop_pingpong')],
          selected: this.pingpong ? 1 : 0,
          onSelect: (i: number) => {
            this.pingpong = i === 1;
            this.reorder();
          }
        })
        if (this.kind !== KIND_STILL) {
          Row({ space: 10 }) {
            GhostButton({ text: tr('anim_loop_auto'), onTap: () => {
              this.autoLoop();
            } })
              .layoutWeight(1)
            if (this.loopStart >= 0) {
              GhostButton({ text: tr('anim_loop_all'), onTap: () => {
                this.resetLoop();
              } })
                .layoutWeight(1)
            }
          }
          .width('100%')
          Text(this.loopText()).fontSize(12).fontColor(T.sub).lineHeight(18)
          if (this.loopNote.length > 0) {
            Text(this.loopNote).fontSize(11).fontColor(T.dim).lineHeight(16)
          }
        }
        Text(tr('anim_speed')).fontSize(13).fontColor(T.sub)
        Segmented({
          options: SPEEDS.map((s: number) => `${s}×`),
          selected: SPEEDS.indexOf(this.speed),
          onSelect: (i: number) => {
            this.speed = SPEEDS[i];
            this.reorder();
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  timeCard() {
    Card({ title: tr('cfg_time') }) {
      Column({ space: 10 }) {
        ToggleRow({
          label: tr('anim_time_on'),
          desc: tr('anim_time_desc'),
          checked: this.timeOn,
          onToggle: (v: boolean) => {
            this.timeOn = v;
            this.reorder();
          }
        })
        if (this.timeOn) {
          Text(tr('anim_time_pos')).fontSize(13).fontColor(T.sub)
          Segmented({
            options: [tr('anim_pos_top'), tr('anim_pos_middle'), tr('anim_pos_bottom')],
            selected: this.timePos,
            onSelect: (i: number) => {
              this.timePos = i;
              this.reorder();
            }
          })
          Text(tr('editor_font')).fontSize(13).fontColor(T.sub)
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(FONT_ORDER, (id: number) => {
              Chip({
                label: fontNames()[id],
                selected: this.fontId === id,
                onTap: () => {
                  this.fontId = id;
                  this.reorder();
                }
              })
            }, (id: number) => `${id}`)
          }
          ColorRow({
            wide: this.wide,
            title: tr('editor_text_color'),
            defaultLabel: tr('common_default'),
            isDefault: this.inkDefault,
            current: this.inkValue,
            onDefault: () => {
              this.inkDefault = true;
              this.inkValue = 0xffff;
              this.reorder();
            },
            onPick: (c: number) => {
              this.inkDefault = false;
              this.inkValue = c;
              this.reorder();
            }
          })
          Text(tr('editor_backing')).fontSize(13).fontColor(T.sub)
          Segmented({
            options: backingOptions().map((o: NamedValue) => o.name),
            selected: this.optionIndex(backingOptions(), this.backingStyle),
            onSelect: (i: number) => {
              this.backingStyle = backingOptions()[i].value;
              this.reorder();
            }
          })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  saveCard() {
    Card({ title: tr('anim_save_title') }) {
      Column({ space: 10 }) {
        Text(tr('anim_save_desc')).fontSize(12).fontColor(T.sub).lineHeight(18)
        GhostButton({ text: tr('anim_save_frame'), onTap: () => {
          this.saveFrameAsFace();
        } })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  settings() {
    if (this.hasSource) {
      if (this.kind === KIND_VIDEO || this.kind === KIND_MOVING) {
        this.clipCard()
      }
      this.framingCard()
      this.colorCard()
      this.loopCard()
      this.timeCard()
      this.saveCard()
    }
  }

  build() {
    Column() {
      AppBar({ title: tr('anim_title'), onBack: () => {
        Ui.back(this.getUIContext());
      } })

      if (this.wide) {
        Row({ space: 16 }) {
          Scroll() {
            Column({ space: 14 }) {
              this.previewCard()
              this.playCard()
            }
            .width('100%')
            .padding({ bottom: 28 })
          }
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .width(480)
          .height('100%')

          Scroll() {
            Column({ space: 14 }) {
              this.settings()
            }
            .width('100%')
            .padding({ bottom: 28 })
          }
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .layoutWeight(1)
          .height('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: T.maxWideW })
        .padding({ left: 16, right: 16 })
        .layoutWeight(1)
      } else {
        Scroll() {
          Column({ space: 14 }) {
            this.previewCard()
            this.playCard()
            this.settings()
          }
          .width('100%')
          .constraintSize({ maxWidth: T.maxW })
          .padding({ left: 16, right: 16, bottom: 28 })
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(T.bg)
    .onAreaChange((o: Area, n: Area) => {
      const w: boolean = T.isWide(Number(n.width));
      if (w !== this.wide) {
        this.wide = w;
      }
    })
  }
}
