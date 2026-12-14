import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { T, Card, AppBar, Segmented, GhostButton, Chip } from '../components/UI';
import { ColorRow } from '../components/ColorRow';
import { Ui } from '../common/Ui';
import { CwfFiles } from '../common/CwfFiles';
import { CwfPainter, PhotoCropper, PhotoSource, CropState, loadPhoto } from '../common/CwfPainter';
import {
  FaceBackground, FaceDesign, TimeLayout, FONT_ORDER, fontNames, layoutOptions, backingOptions, effectOptions, NamedValue,
  SAMPLE_TIMES, BACKING_OFF, EFFECT_NONE, SIDE, renderFace, encodeFace, decodeFace, layoutTime, backgroundFrame
} from '../model/CustomFace';
import { CustomFaceService, SlotResult } from '../service/CustomFaceService';
import { FaceLibrary, LibraryFace } from '../service/FaceLibrary';
import { FaceFileParam } from '../model/Route';
import { PAINTED_FACE_KEY } from './PixelPainterPage';
import { tr } from '../common/I18n';
import { LiveRow } from '../components/LiveRow';
import { LiveDisplay, LIVE_ERROR, LIVE_OFF } from '../service/LiveDisplay';
import { clockHeader } from '../model/DisplayFrame';

const FRAME_MS: number = 60;
const MIN_ZOOM: number = 1;
const MAX_ZOOM: number = 6;
const GESTURE_NONE: number = 0;
const GESTURE_TIME: number = 1;
const GESTURE_PHOTO: number = 2;
const GESTURE_PINCH: number = 3;

class TouchPoint {
  x: number;
  y: number;

  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}

/**
 * 自定义表盘编辑器（原生）。
 * 与时钟自带的编辑器功能一致：选照片并拖动 / 缩放裁剪成 64×64，拖动时间位置，
 * 选布局、字体、文字颜色、底板、附加动画；预览与时钟的渲染逐像素一致。
 * 做好后可以直接应用到时钟、通过系统分享发出去、或保存成 .cwf 文件。
 */
@Entry
@Component
struct CustomFaceEditorPage {
  @State ip: string = '';
  @State canvasSize: number = 320;
  @State hasBackground: boolean = false;
  @State hasPhoto: boolean = false;
  @State loadingPhoto: boolean = false;
  @State zoom: number = 1;
  @State sample: number = 0;
  @State applying: boolean = false;
  @State status: string = '';
  @State statusOk: boolean = false;
  // 以下是 this.d 的镜像，供界面绑定
  @State layoutId: number = 0;
  @State fontId: number = 0;
  @State inkDefault: boolean = true;
  @State inkValue: number = 0xffff;
  @State backingStyle: number = 0;
  @State backingAuto: boolean = true;
  @State backingValue: number = 0;
  @State effect: number = 0;
  @State effectDefault: boolean = true;
  @State effectValue: number = 0;

  private d: FaceDesign = new FaceDesign();
  private photo: PhotoSource | null = null;
  private crop: CropState = new CropState();
  private cropper: PhotoCropper = new PhotoCropper();
  private painter: CwfPainter = new CwfPainter();
  private layout: TimeLayout = new TimeLayout();
  private needCrop: boolean = false;
  /** 有没保存到「我的表盘」的改动（标题栏显示「未保存」） */
  @State dirty: boolean = false;
  /** 宽屏（平板横屏、PC）时两栏：左边预览和照片固定，右边样式选项滚动 */
  @State wide: boolean = false;
  /** 正在编辑「我的表盘」里的哪个表盘；新表盘为空，第一次保存后才有 */
  @State faceId: string = '';
  private faceName: string = '';
  private leaving: boolean = false;
  /** 从「手绘新表盘」进来：第一次显示时直接打开手绘 */
  private paintOnShow: boolean = false;
  /** 原图：打开的已保存表盘、或选好的照片裁出来的背景。手绘时橡皮擦回它；空白开始时为 null（黑色） */
  private baseBg: FaceBackground | null = null;
  private timer: number = -1;
  private started: number = Date.now();
  private ready: boolean = false;
  private ctx: CanvasRenderingContext2D = CwfPainter.newPxContext();
  // 触摸：自己跟踪每根手指，单指拖动、双指缩放（见 onCanvasTouch）
  private fingers: Map<number, TouchPoint> = new Map<number, TouchPoint>();
  private touchMode: number = GESTURE_NONE;
  /** 手势起点（单指为按下点，双指为两指中点），网格坐标 */
  private g0x: number = 0;
  private g0y: number = 0;
  private startX: number = 0;
  private startY: number = 0;
  private startDist: number = 1;
  private startZoom: number = 1;
  /** 在时钟上实时预览（固件 v4.5 外部显示）：背景 + 时间推到时钟上，不保存、不覆盖 28 号表盘 */
  @State liveOn: boolean = false;
  @State liveState: number = LIVE_OFF;
  @State liveInfo: string = '';
  private live: LiveDisplay = new LiveDisplay('');

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg, 2500);
  }

  aboutToAppear(): void {
    const p = Ui.params(this.getUIContext()) as FaceFileParam;
    if (p !== undefined) {
      this.ip = p.ip !== undefined ? p.ip : '';
      if (p.faceId !== undefined && p.faceId.length > 0) {
        const f: LibraryFace | null = FaceLibrary.find(p.faceId);
        if (f !== null) {
          this.faceId = f.id;
          this.faceName = f.name;
        }
      }
      if (p.file !== undefined && p.file.length > 0) {
        this.loadDraft(p.file);
      }
      this.paintOnShow = p.paint === true;
    }
    // 上次没取走的手绘结果不算
    AppStorage.setOrCreate<string>(PAINTED_FACE_KEY, '');
    this.pull();
    this.live = new LiveDisplay(this.ip);
    this.live.onChange = (state: number, info: string) => {
      this.liveState = state;
      this.liveInfo = info;
      if (state === LIVE_ERROR) {
        this.liveOn = false;
      }
    };
  }

  onPageShow(): void {
    this.startLoop();
    // 从手绘回来、从后台回来：接着在时钟上预览
    if (this.liveOn) {
      this.live.start().then((ok: boolean) => {
        if (ok) {
          this.pushLive();
        }
      });
    }
    const painted: string | undefined = AppStorage.get<string>(PAINTED_FACE_KEY);
    if (painted !== undefined && painted.length > 0) {
      AppStorage.setOrCreate<string>(PAINTED_FACE_KEY, '');
      this.usePainted(painted);
    }
    if (this.paintOnShow) {
      this.paintOnShow = false;
      setTimeout(() => {
        this.openPainter();
      }, 350);
    }
  }

  // ---- 手绘 ----

  /** 带着当前表盘去手绘：有背景就在上面改，没有就从黑底开始；时间样式用来叠在画布上预览 */
  private openPainter(): void {
    try {
      if (this.needCrop && this.photo !== null) {
        this.needCrop = false;
        this.d.background = this.cropper.crop(this.photo, this.crop);
      }
      // 照片还在裁剪状态时，原图就是现在裁出来的这张
      if (this.photo !== null) {
        this.baseBg = this.d.background;
      }
      layoutTime(this.d);
      const ctx = Ui.abilityContext(this.getUIContext());
      const path: string = CwfFiles.writeCache(ctx, encodeFace(this.d), 'painting.cwf');
      const param = new FaceFileParam(this.ip, path);
      if (this.baseBg !== null) {
        const base = new FaceDesign();
        base.background = this.baseBg;
        param.base = CwfFiles.writeCache(ctx, encodeFace(base), 'painting_base.cwf');
      }
      Ui.push(this.getUIContext(), 'pages/PixelPainterPage', param);
    } catch (e) {
      this.toast(tr('face_editor_failed'));
    }
  }

  /** 手绘页保存回来：换上画好的背景，照片裁剪不再生效 */
  private usePainted(path: string): void {
    try {
      const bg = decodeFace(CwfFiles.read(path)).design.background;
      if (bg === null) {
        return;
      }
      this.d.background = bg;
      if (this.photo !== null) {
        this.photo.release();
        this.photo = null;
      }
      this.hasPhoto = false;
      this.zoom = MIN_ZOOM;
      this.needCrop = false;
      this.hasBackground = true;
      this.dirty = true;
      this.status = '';
      this.tick();
    } catch (e) {
      this.toast(tr('face_read_failed'));
    }
  }

  onPageHide(): void {
    this.stopLoop();
    // 去手绘（那边有自己的实时预览）、退到后台：先让时钟恢复原表盘
    this.live.stop();
  }

  aboutToDisappear(): void {
    this.stopLoop();
    this.live.stop();
    this.painter.release();
    if (this.photo !== null) {
      this.photo.release();
      this.photo = null;
    }
  }

  onBackPress(): boolean {
    if (this.leaving || !this.dirty || !this.hasBackground) {
      return false;
    }
    this.confirmLeave();
    return true;
  }

  private goBack(): void {
    if (this.dirty && this.hasBackground) {
      this.confirmLeave();
      return;
    }
    Ui.back(this.getUIContext());
  }

  /** 点空白处关闭对话框 = 继续编辑 */
  private confirmLeave(): void {
    const leave = (saveAs: boolean): void => {
      this.saveAndApply(saveAs).then((saved: boolean) => {
        if (saved) {
          this.leaving = true;
          Ui.back(this.getUIContext());
        }
      });
    };
    const discard: AlertDialogButtonOptions = {
      value: tr('editor_discard'),
      fontColor: T.red,
      action: () => {
        this.leaving = true;
        Ui.back(this.getUIContext());
      }
    };
    if (this.faceId.length === 0) {
      this.getUIContext().showAlertDialog({
        title: tr('editor_save_new_q'),
        message: tr('editor_save_new_msg'),
        autoCancel: true,
        buttons: [discard, {
          value: tr('common_save'),
          action: () => {
            leave(false);
          }
        }]
      });
      return;
    }
    this.getUIContext().showAlertDialog({
      title: tr('editor_save_changes_q'),
      message: tr('editor_save_changes_msg', String(this.faceName)),
      autoCancel: true,
      buttonDirection: DialogButtonDirection.VERTICAL,
      buttons: [{
        value: tr('editor_overwrite'),
        action: () => {
          leave(false);
        }
      }, {
        value: tr('editor_save_as_new'),
        action: () => {
          leave(true);
        }
      }, discard]
    });
  }

  /** 标题栏「保存」：编辑已有表盘时先问覆盖当前还是另存为，新表盘直接保存 */
  private onSaveTap(): void {
    if (this.faceId.length === 0) {
      this.saveAndApply(false);
      return;
    }
    this.getUIContext().showAlertDialog({
      title: tr('editor_save_title'),
      message: tr('editor_save_choice_msg', String(this.faceName)),
      autoCancel: true,
      buttons: [{
        value: tr('editor_save_as'),
        action: () => {
          this.saveAndApply(true);
        }
      }, {
        value: tr('editor_overwrite'),
        action: () => {
          this.saveAndApply(false);
        }
      }]
    });
  }

  private static newFaceName(): string {
    const d = new Date();
    const two = (n: number): string => n < 10 ? '0' + n : '' + n;
    return tr('face_default_name', `${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}`);
  }

  /**
   * 保存到「我的表盘」：编辑已有表盘时覆盖它（saveAs 为 true 时另存为新的一份，名字加「副本」），
   * 新表盘第一次保存时新增。
   */
  private saveToLibrary(bytes: Uint8Array, saveAs: boolean): boolean {
    try {
      let f: LibraryFace;
      if (this.faceId.length > 0 && !saveAs) {
        f = FaceLibrary.put(this.faceId, bytes, this.faceName);
      } else if (this.faceId.length > 0) {
        f = FaceLibrary.add(bytes, tr('editor_copy_name', String(this.faceName)), false);
      } else {
        f = FaceLibrary.add(bytes, CustomFaceEditorPage.newFaceName());
      }
      this.faceId = f.id;
      this.faceName = f.name;
      this.dirty = false;
      return true;
    } catch (e) {
      this.toast((e as Error).message.length > 0 ? (e as Error).message : tr('common_save_failed'));
      return false;
    }
  }

  private loadDraft(path: string): void {
    try {
      const decoded = decodeFace(CwfFiles.read(path));
      this.d = decoded.design;
      this.baseBg = decoded.design.background;
      this.hasBackground = true;
      if (!decoded.hasAppearance) {
        this.status = tr('editor_legacy_file');
      }
    } catch (e) {
      this.toast((e as Error).message);
    }
  }

  /** 把 this.d 同步到界面状态 */
  private pull(): void {
    this.layoutId = this.d.layoutId;
    this.fontId = this.d.fontId;
    this.inkDefault = this.d.inkDefault;
    this.inkValue = this.d.inkValue();
    this.backingStyle = this.d.backingStyle;
    this.backingAuto = this.d.backingAuto;
    this.backingValue = this.d.backingValue();
    this.effect = this.d.effect;
    this.effectDefault = this.d.effectDefault;
    this.effectValue = this.d.effectValue();
  }

  private change(fn: (d: FaceDesign) => void): void {
    fn(this.d);
    this.dirty = true;
    this.status = '';
    this.pull();
    this.tick();
  }

  // ---- 预览 ----

  private startLoop(): void {
    if (this.timer < 0) {
      this.timer = setInterval(() => {
        this.tick();
      }, FRAME_MS);
    }
  }

  private stopLoop(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private restartPreview(): void {
    this.started = Date.now();
    this.tick();
  }

  private tick(): void {
    if (!this.ready) {
      return;
    }
    if (this.needCrop && this.photo !== null) {
      this.needCrop = false;
      this.d.background = this.cropper.crop(this.photo, this.crop);
    }
    const r = renderFace(this.d, this.sample, Date.now() - this.started);
    this.layout = r.layout;
    this.painter.paint(this.ctx, r.frame);
    if (this.liveOn) {
      this.pushLive();
    }
  }

  // ---- 在时钟上实时预览 ----

  private liveBlock(): string {
    return LiveDisplay.reason(this.ip, LiveDisplay.knownVersion(this.ip));
  }

  private async setLive(on: boolean): Promise<void> {
    this.liveOn = on;
    if (!on) {
      await this.live.stop();
      return;
    }
    if (await this.live.start()) {
      this.pushLive();
    }
  }

  /** 背景 + 时间样式推到时钟上；画面和上次一样时 LiveDisplay 不会重复推 */
  private pushLive(): void {
    if (this.needCrop && this.photo !== null) {
      this.needCrop = false;
      this.d.background = this.cropper.crop(this.photo, this.crop);
    }
    this.live.push(backgroundFrame(this.d.background), clockHeader(this.d));
  }

  private fitCanvas(width: number): void {
    // 取 64 的整数倍，像素格大小均匀
    const size: number = Math.max(192, Math.min(this.wide ? 448 : 384, Math.floor(width / SIDE) * SIDE));
    if (size !== this.canvasSize) {
      this.canvasSize = size;
      this.tick();
    }
  }

  // ---- 照片 ----

  private async pickPhoto(): Promise<void> {
    if (this.loadingPhoto) {
      return;
    }
    let uri: string = '';
    try {
      const opts = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 1;
      const r = await new photoAccessHelper.PhotoViewPicker().select(opts);
      uri = r.photoUris.length > 0 ? r.photoUris[0] : '';
    } catch (e) {
      uri = '';
    }
    if (uri.length === 0) {
      return;
    }
    this.loadingPhoto = true;
    try {
      const p: PhotoSource = await loadPhoto(uri);
      if (this.photo !== null) {
        this.photo.release();
      }
      this.photo = p;
      this.crop = new CropState();
      this.zoom = MIN_ZOOM;
      this.hasPhoto = true;
      // 换了照片：原图改成这张照片（打开手绘时按当时的裁剪算）
      this.baseBg = null;
      this.hasBackground = true;
      this.needCrop = true;
      this.dirty = true;
      this.status = '';
      this.tick();
    } catch (e) {
      this.toast(tr('editor_photo_failed'));
    } finally {
      this.loadingPhoto = false;
    }
  }

  private setZoom(z: number): void {
    const v: number = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, z));
    this.zoom = v;
    this.crop.zoom = v;
    this.needCrop = true;
    this.dirty = true;
  }

  // ---- 触摸：按住时间拖动时间，其余区域拖动照片；双指缩放照片 ----
  // 不用 PinchGesture + PanGesture 组合：两根手指总有先后，先落下的那根一动就被识别成拖动，
  // 缩放永远轮不到。这里直接跟踪触点，手指数变化时重新取起点，画面不会跳。

  private toGrid(v: number): number {
    return v * SIDE / this.canvasSize;
  }

  private onCanvasTouch(e: TouchEvent): void {
    const before: number = this.fingers.size;
    if (e.type === TouchType.Cancel) {
      this.fingers.clear();
    } else {
      for (let i = 0; i < e.changedTouches.length; i++) {
        const t: TouchObject = e.changedTouches[i];
        if (t.type === TouchType.Down) {
          this.fingers.set(t.id, new TouchPoint(t.x, t.y));
        } else if (t.type === TouchType.Up || t.type === TouchType.Cancel) {
          this.fingers.delete(t.id);
        }
      }
      if (e.type === TouchType.Move) {
        for (let i = 0; i < e.touches.length; i++) {
          const t: TouchObject = e.touches[i];
          if (this.fingers.has(t.id)) {
            this.fingers.set(t.id, new TouchPoint(t.x, t.y));
          }
        }
      }
    }
    if (this.fingers.size !== before) {
      this.beginGesture(before);
    } else if (e.type === TouchType.Move) {
      this.moveGesture();
    }
  }

  private points(): TouchPoint[] {
    return Array.from(this.fingers.values());
  }

  /** 手指数变了：按现在的手指重新确定手势和起点 */
  private beginGesture(before: number): void {
    const pts: TouchPoint[] = this.points();
    const previous: number = this.touchMode;
    this.touchMode = GESTURE_NONE;
    if (pts.length >= 2) {
      if (this.photo === null) {
        return;
      }
      this.touchMode = GESTURE_PINCH;
      this.g0x = this.toGrid((pts[0].x + pts[1].x) / 2);
      this.g0y = this.toGrid((pts[0].y + pts[1].y) / 2);
      this.startDist = Math.max(1, Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y));
      this.startZoom = this.zoom;
      this.startX = this.crop.offsetX;
      this.startY = this.crop.offsetY;
      return;
    }
    if (pts.length === 1) {
      this.g0x = this.toGrid(pts[0].x);
      this.g0y = this.toGrid(pts[0].y);
      // 第一根手指按在时间上才拖时间；从双指缩放退回单指时继续拖照片
      const onTime: boolean = before === 0 ? this.layout.contains(this.g0x, this.g0y) : previous === GESTURE_TIME;
      if (onTime) {
        this.touchMode = GESTURE_TIME;
        this.startX = this.d.x;
        this.startY = this.d.y;
      } else if (this.photo !== null) {
        this.touchMode = GESTURE_PHOTO;
        this.startX = this.crop.offsetX;
        this.startY = this.crop.offsetY;
      }
    }
  }

  private moveGesture(): void {
    const pts: TouchPoint[] = this.points();
    if (this.touchMode === GESTURE_TIME && pts.length > 0) {
      this.d.x = Math.round(this.startX + this.toGrid(pts[0].x) - this.g0x);
      this.d.y = Math.round(this.startY + this.toGrid(pts[0].y) - this.g0y);
      this.dirty = true;
    } else if (this.touchMode === GESTURE_PHOTO && pts.length > 0) {
      this.crop.offsetX = this.startX + this.toGrid(pts[0].x) - this.g0x;
      this.crop.offsetY = this.startY + this.toGrid(pts[0].y) - this.g0y;
      this.needCrop = true;
      this.dirty = true;
    } else if (this.touchMode === GESTURE_PINCH && pts.length >= 2) {
      const dist: number = Math.max(1, Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y));
      this.setZoom(this.startZoom * dist / this.startDist);
      // 以两指中点为中心缩放，两指一起移动时照片跟着平移：
      // 起点时中点下的那一处照片，缩放后仍然在现在的中点下。照片中心在网格的 32 + offset 处。
      const k: number = this.zoom / this.startZoom;
      const mx: number = this.toGrid((pts[0].x + pts[1].x) / 2);
      const my: number = this.toGrid((pts[0].y + pts[1].y) / 2);
      const c: number = SIDE / 2;
      this.crop.offsetX = mx - c - (this.g0x - c - this.startX) * k;
      this.crop.offsetY = my - c - (this.g0y - c - this.startY) * k;
      this.needCrop = true;
    }
  }

  // ---- 导出 ----

  private buildPackage(): Uint8Array | null {
    if (this.d.background === null || this.loadingPhoto) {
      return null;
    }
    if (this.needCrop && this.photo !== null) {
      this.needCrop = false;
      this.d.background = this.cropper.crop(this.photo, this.crop);
    }
    layoutTime(this.d);
    return encodeFace(this.d);
  }

  /**
   * 标题栏「保存」：先收进「我的表盘」，再应用到时钟。没连时钟时只保存。
   * 应用失败也保留已保存的表盘。返回是否已保存。
   */
  private async saveAndApply(saveAs: boolean): Promise<boolean> {
    if (this.applying) {
      return false;
    }
    const bytes: Uint8Array | null = this.buildPackage();
    if (bytes === null || !this.saveToLibrary(bytes, saveAs)) {
      return false;
    }
    const saved: string = tr('editor_saved_as', String(this.faceName));
    if (this.ip.length === 0) {
      this.statusOk = true;
      this.status = tr('editor_saved_offline', String(saved));
      this.toast(tr('face_saved_to_library'));
      return true;
    }
    this.applying = true;
    this.statusOk = true;
    this.status = tr('editor_saved_applying', String(saved));
    // 应用前先退出实时预览，时钟才会显示刚保存的表盘
    if (this.liveOn) {
      this.liveOn = false;
      await this.live.stop();
    }
    const r: SlotResult = await CustomFaceService.apply(this.ip, bytes);
    this.applying = false;
    this.statusOk = r.ok;
    if (r.ok) {
      this.status = r.code === 'saved_night' ? tr('editor_saved_night', String(saved)) :
        tr('editor_saved_applied', String(saved));
      this.toast(tr('editor_saved_applied_toast'));
    } else {
      this.status = tr('editor_saved_apply_failed', String(saved), String(r.message()));
      this.toast(tr('editor_saved_apply_failed_toast'));
    }
    return true;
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

  private names(opts: NamedValue[]): string[] {
    return opts.map((o: NamedValue) => o.name);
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
              this.restartPreview();
            })
            .onTouch((e: TouchEvent) => {
              this.onCanvasTouch(e);
            })
            // 只用来占住手势，在预览上拖动时页面不滚动；实际处理在 onTouch 里
            .gesture(PanGesture({ fingers: 1, distance: 1 }))
          if (this.loadingPhoto) {
            LoadingProgress().width(40).height(40).color(T.accent)
          }
        }
        .width('100%')

        Text(this.hasPhoto ? tr('editor_hint_photo') :
          (this.hasBackground ? tr('editor_hint_bg') : tr('editor_hint_empty')))
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)
        LiveRow({
          on: this.liveOn,
          state: this.liveState,
          info: this.liveInfo,
          block: this.liveBlock(),
          onToggle: (v: boolean) => {
            this.setLive(v);
          }
        })
      }
      .width('100%')
      .onAreaChange((o: Area, n: Area) => {
        this.fitCanvas(Number(n.width));
      })
    }
  }

  @Builder
  photoCard() {
    Card({ title: tr('editor_photo') }) {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          GhostButton({ text: this.hasBackground ? tr('editor_change_photo') : tr('editor_pick_photo'), onTap: () => {
            this.pickPhoto();
          } })
            .layoutWeight(1)
          GhostButton({ text: this.hasBackground ? tr('editor_edit_pixels') : tr('editor_draw'), onTap: () => {
            this.openPainter();
          } })
            .layoutWeight(1)
        }
        .width('100%')
        if (this.hasPhoto) {
          Row({ space: 10 }) {
            Text(tr('editor_zoom')).fontSize(13).fontColor(T.sub)
            Slider({ value: this.zoom, min: MIN_ZOOM, max: MAX_ZOOM, step: 0.01 })
              .selectedColor(T.accent)
              .trackColor(T.bgSoft)
              .layoutWeight(1)
              .onChange((v: number) => {
                this.setZoom(v);
              })
            Text(`${this.zoom.toFixed(1)}×`).fontSize(12).fontColor(T.text).width(40).textAlign(TextAlign.End)
          }
          .width('100%')
        }
        Text(tr('editor_photo_tip'))
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)
      }
      .width('100%')
    }
  }

  @Builder
  timeCard() {
    Card({ title: tr('cfg_time') }) {
      Column({ space: 10 }) {
        Text(tr('editor_layout')).fontSize(13).fontColor(T.sub)
        Segmented({
          options: this.names(layoutOptions()),
          selected: this.optionIndex(layoutOptions(), this.layoutId),
          onSelect: (i: number) => {
            this.change((d: FaceDesign) => {
              d.layoutId = layoutOptions()[i].value;
            });
          }
        })
        Text(tr('editor_font')).fontSize(13).fontColor(T.sub)
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(FONT_ORDER, (id: number) => {
            Chip({
              label: fontNames()[id],
              selected: this.fontId === id,
              onTap: () => {
                this.change((d: FaceDesign) => {
                  d.fontId = id;
                });
              }
            })
          }, (id: number) => `${id}`)
        }
        Text(tr('editor_preview_time')).fontSize(13).fontColor(T.sub)
        Segmented({
          options: SAMPLE_TIMES,
          selected: this.sample,
          onSelect: (i: number) => {
            this.sample = i;
            this.restartPreview();
          }
        })
        ColorRow({
          wide: this.wide,
          title: tr('editor_text_color'),
          defaultLabel: tr('common_default'),
          isDefault: this.inkDefault,
          current: this.inkValue,
          onDefault: () => {
            this.change((d: FaceDesign) => {
              d.inkDefault = true;
            });
          },
          onPick: (c: number) => {
            this.change((d: FaceDesign) => {
              d.inkDefault = false;
              d.ink = c;
            });
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  backingCard() {
    Card({ title: tr('editor_backing') }) {
      Column({ space: 10 }) {
        Segmented({
          options: this.names(backingOptions()),
          selected: this.optionIndex(backingOptions(), this.backingStyle),
          onSelect: (i: number) => {
            this.change((d: FaceDesign) => {
              d.backingStyle = backingOptions()[i].value;
            });
          }
        })
        if (this.backingStyle !== BACKING_OFF) {
          ColorRow({
            wide: this.wide,
            title: tr('editor_backing_color'),
            defaultLabel: tr('editor_auto_contrast'),
            isDefault: this.backingAuto,
            current: this.backingValue,
            onDefault: () => {
              this.change((d: FaceDesign) => {
                d.backingAuto = true;
              });
            },
            onPick: (c: number) => {
              this.change((d: FaceDesign) => {
                d.backingAuto = false;
                d.backingInk = c;
              });
            }
          })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  effectCard() {
    Card({ title: tr('editor_effect') }) {
      Column({ space: 10 }) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(effectOptions(), (o: NamedValue) => {
            Chip({
              label: o.name,
              selected: this.effect === o.value,
              onTap: () => {
                this.change((d: FaceDesign) => {
                  d.effect = o.value;
                  d.effectDefault = true;
                });
                this.restartPreview();
              }
            })
          }, (o: NamedValue) => `${o.value}`)
        }
        if (this.effect !== EFFECT_NONE) {
          ColorRow({
            wide: this.wide,
            title: tr('editor_effect_color'),
            defaultLabel: tr('common_default'),
            isDefault: this.effectDefault,
            current: this.effectValue,
            onDefault: () => {
              this.change((d: FaceDesign) => {
                d.effectDefault = true;
              });
            },
            onPick: (c: number) => {
              this.change((d: FaceDesign) => {
                d.effectDefault = false;
                d.effectInk = c;
              });
            }
          })
        }
        Text(tr('editor_effect_fw_hint'))
          .fontSize(11)
          .fontColor(T.dim)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  statusNote() {
    Column({ space: 10 }) {
      if (this.status.length > 0) {
        Text(this.status)
          .fontSize(12)
          .fontColor(this.applying ? T.sub : (this.statusOk ? T.green : T.accent))
          .lineHeight(18)
      } else {
        Text(this.ip.length === 0 ? tr('editor_footer_offline') :
          tr('editor_footer'))
          .fontSize(12)
          .fontColor(T.dim)
          .lineHeight(18)
      }
    }
    .width('100%')
    .padding({ bottom: 28 })
  }

  build() {
    Column() {
      AppBar({
        title: this.faceId.length > 0 ? tr('editor_title_edit') : tr('face_make'),
        actionText: this.applying ? tr('common_saving') : tr('common_save'),
        actionEnabled: this.hasBackground && !this.loadingPhoto && !this.applying,
        hint: this.dirty && this.hasBackground ? tr('editor_unsaved') : '',
        onBack: () => {
          this.goBack();
        },
        onAction: () => {
          this.onSaveTap();
        }
      })

      if (this.wide) {
        // 宽屏：调样式时预览一直在左边看得到
        Row({ space: 16 }) {
          Scroll() {
            Column({ space: 14 }) {
              this.previewCard()
              this.photoCard()
              this.statusNote()
            }
            .width('100%')
          }
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .width(480)
          .height('100%')

          Scroll() {
            Column({ space: 14 }) {
              this.timeCard()
              this.backingCard()
              this.effectCard()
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
            this.photoCard()
            this.timeCard()
            this.backingCard()
            this.effectCard()
            this.statusNote()
          }
          .width('100%')
          .constraintSize({ maxWidth: T.maxW })
          .padding({ left: 16, right: 16 })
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
