import { LengthMetrics } from '@kit.ArkUI';
import { T } from '../components/UI';
import { Ui } from '../common/Ui';
import { CwfFiles } from '../common/CwfFiles';
import { CwfPainter } from '../common/CwfPainter';
import { FaceDesign, SIDE, decodeFace, encodeFace, layoutTime, rgbTo565, c565ToRgb, c565ToCss } from '../model/CustomFace';
import { MAX_COLORS, PAINT_COLORS, PixelCanvas, PixelHistory } from '../model/PixelArt';
import { FaceFileParam } from '../model/Route';
import { tr } from '../common/I18n';
import { LiveRow } from '../components/LiveRow';
import { LiveDisplay, LIVE_ERROR, LIVE_OFF, LIVE_ON } from '../service/LiveDisplay';

/** 画好后把 .cwf 的路径放在这里，回到编辑器时取走 */
export const PAINTED_FACE_KEY: string = 'paintedFace';

const TOOL_PEN: number = 0;
const TOOL_ERASER: number = 1;
const TOOL_FILL: number = 2;
const TOOL_SHAPE: number = 3;
const TOOL_PICK: number = 4;
const SHAPE_LINE: number = 0;
const SHAPE_RECT: number = 1;
const SHAPE_ELLIPSE: number = 2;
/** 开关的编号（0–2 是形状） */
const KEY_MIRROR: number = 10;
const KEY_GRID: number = 11;
const MIN_ZOOM: number = 1;
const MAX_ZOOM: number = 8;
const MODE_NONE: number = 0;
/** 单指按下还没动：动了开始画，按住不动就取色，直接抬起算点一下 */
const MODE_PENDING: number = 1;
const MODE_DRAW: number = 2;
const MODE_PINCH: number = 3;
const MODE_PICK: number = 4;
/** 空白画布的底色：黑色（LED 不亮） */
const ERASE_COLOR: number = 0x0000;
/** 色条里「图中颜色」最多列多少个 */
const USED_SHOWN: number = 16;
/** 长按多久算取色 */
const LONG_PRESS_MS: number = 450;
/** 手指移动超过这么多 vp 就算开始画 */
const MOVE_SLOP: number = 6;
/** 双指在这么短时间内、几乎没动就抬起，算轻点撤销 */
const TWO_TAP_MS: number = 300;
/** 「减少颜色」可选的颜色数 */
const REDUCE_OPTIONS: number[] = [8, 16, 32, 64, 128];
/** 调色板的 RGB565 值（和图中颜色去重用） */
const PALETTE_565: number[] = PAINT_COLORS.map((rgb: number) => rgbTo565(rgb));

class Finger {
  x: number;
  y: number;

  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}

class ToolItem {
  tool: number;
  icon: Resource;
  label: string;

  constructor(tool: number, icon: Resource, label: string) {
    this.tool = tool;
    this.icon = icon;
    this.label = label;
  }
}

/**
 * 手绘 64×64 背景（参考常见像素画 / 拼豆工具的单屏布局）：
 *   画布尽量大；下面依次是随工具变化的选项条、横向色条、图标工具栏；撤销重做和保存在标题栏。
 *   单指画，长按取色；双指缩放和移动，双指轻点撤销。色条里长按「图中颜色」可以整色替换。
 * 从表盘编辑器进来：带着当前表盘（有背景就在上面改，没有就从黑底开始），
 * 保存时把新背景连同原来的时间样式写成 .cwf，放到 AppStorage 里交回编辑器。
 */
@Entry
@Component
struct PixelPainterPage {
  @State canvasSize: number = 320;
  @State wide: boolean = false;
  @State tool: number = TOOL_PEN;
  @State shape: number = SHAPE_LINE;
  /** 当前颜色（RGB565） */
  @State color: number = 0xffff;
  @State brush: number = 1;
  @State filled: boolean = false;
  @State mirror: boolean = false;
  @State grid: boolean = true;
  @State zoom: number = MIN_ZOOM;
  @State dirty: boolean = false;
  @State canUndo: boolean = false;
  @State canRedo: boolean = false;
  @State colorCount: number = 1;
  /** 原图是不是空白（全黑）：是就叫「清空」，否则叫「还原」 */
  @State blankOriginal: boolean = true;
  /** 画面里用到、调色板里没有的颜色（照片里来的、自定义的），列在色条最前面 */
  @State usedColors: number[] = [];
  /** 画面里用到的全部颜色：色块右下角标小圆点，长按可以整色替换 */
  @State inPicture: number[] = [];
  @State moreSheet: boolean = false;
  /** 页面高度：「更多」面板最高占 75%，内容多了在面板里滚动 */
  @State pageHeight: number = 800;
  @State customSheet: boolean = false;
  @State r: number = 255;
  @State gr: number = 255;
  @State b: number = 255;
  /** 取色、撤销后在画布角上闪一下提示 */
  @State flash: string = '';

  private canvas: PixelCanvas = PixelCanvas.filled(0);
  /** 原图：橡皮擦回它，「还原」恢复成它；空白开始时是全黑 */
  private original: PixelCanvas = PixelCanvas.filled(ERASE_COLOR);
  private design: FaceDesign = new FaceDesign();
  private history: PixelHistory = new PixelHistory();
  private painter: CwfPainter = new CwfPainter();
  private ctx: CanvasRenderingContext2D = CwfPainter.newPxContext();
  private ready: boolean = false;
  private leaving: boolean = false;
  /** 视野左上角（网格坐标，可以是小数） */
  private viewX: number = 0;
  private viewY: number = 0;
  private fingers: Map<number, Finger> = new Map<number, Finger>();
  private mode: number = MODE_NONE;
  /** 这一笔开始前的画布：形状每次移动都从它重画，第二根手指落下时恢复它 */
  private base: PixelCanvas | null = null;
  private downX: number = 0;
  private downY: number = 0;
  private startGX: number = 0;
  private startGY: number = 0;
  private lastGX: number = 0;
  private lastGY: number = 0;
  private pressTimer: number = -1;
  private flashTimer: number = -1;
  /** 取色工具用完回到这个工具 */
  private toolBeforePick: number = TOOL_PEN;
  private pinchDist: number = 1;
  private pinchZoom: number = 1;
  private pinchGX: number = 0;
  private pinchGY: number = 0;
  private pinchMidX: number = 0;
  private pinchMidY: number = 0;
  private pinchStart: number = 0;
  private pinchMoved: boolean = false;
  private ip: string = '';
  /** 在时钟上实时预览（固件 v4.5 外部显示）：每画一笔，时钟跟着变；不叠时间，和画布一致 */
  @State liveOn: boolean = false;
  @State liveState: number = LIVE_OFF;
  @State liveInfo: string = '';
  private live: LiveDisplay = new LiveDisplay('');

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg, 2000);
  }

  aboutToAppear(): void {
    const p = Ui.params(this.getUIContext()) as FaceFileParam;
    this.ip = p !== undefined && p.ip !== undefined ? p.ip : '';
    this.live = new LiveDisplay(this.ip);
    this.live.onChange = (state: number, info: string) => {
      this.liveState = state;
      this.liveInfo = info;
      if (state === LIVE_ERROR) {
        this.liveOn = false;
      }
    };
    if (p !== undefined && p.file !== undefined && p.file.length > 0) {
      try {
        const decoded = decodeFace(CwfFiles.read(p.file));
        this.design = decoded.design;
        if (this.design.background !== null) {
          this.canvas = PixelCanvas.fromBackground(this.design.background);
        }
      } catch (e) {
        this.canvas = PixelCanvas.filled(0);
      }
      if (p.base !== undefined && p.base.length > 0) {
        try {
          const bg = decodeFace(CwfFiles.read(p.base)).design.background;
          if (bg !== null) {
            this.original = PixelCanvas.fromBackground(bg);
          }
        } catch (e) {
          this.original = PixelCanvas.filled(ERASE_COLOR);
        }
      }
    }
    this.blankOriginal = this.original.isAll(ERASE_COLOR);
    this.refreshColors();
  }

  onPageShow(): void {
    if (this.liveOn) {
      this.live.start().then((ok: boolean) => {
        if (ok) {
          this.live.push(this.canvas.px, '');
        }
      });
    }
  }

  onPageHide(): void {
    this.live.stop();
  }

  aboutToDisappear(): void {
    this.live.stop();
    this.clearPressTimer();
    if (this.flashTimer >= 0) {
      clearTimeout(this.flashTimer);
    }
    this.painter.release();
  }

  onBackPress(): boolean {
    if (this.leaving || !this.dirty) {
      return false;
    }
    this.confirmLeave();
    return true;
  }

  private goBack(): void {
    if (this.dirty) {
      this.confirmLeave();
      return;
    }
    Ui.back(this.getUIContext());
  }

  private confirmLeave(): void {
    this.getUIContext().showAlertDialog({
      title: tr('painter_leave_q'),
      message: tr('painter_leave_msg'),
      autoCancel: true,
      buttons: [{
        value: tr('editor_discard'),
        fontColor: T.red,
        action: () => {
          this.leaving = true;
          Ui.back(this.getUIContext());
        }
      }, {
        value: tr('common_save'),
        action: () => {
          this.save();
        }
      }]
    });
  }

  /** 新背景 + 原来的时间样式写成 .cwf，交回编辑器 */
  private save(): void {
    try {
      this.design.background = this.canvas.toBackground();
      layoutTime(this.design);
      const path: string = CwfFiles.writeCache(Ui.abilityContext(this.getUIContext()), encodeFace(this.design), 'painted.cwf');
      AppStorage.setOrCreate<string>(PAINTED_FACE_KEY, path);
      this.leaving = true;
      Ui.back(this.getUIContext());
    } catch (e) {
      this.toast(tr('common_save_failed'));
    }
  }

  // ---- 画布显示 ----

  private viewSize(): number {
    return SIDE / this.zoom;
  }

  private clampView(): void {
    const max: number = SIDE - this.viewSize();
    this.viewX = Math.max(0, Math.min(max, this.viewX));
    this.viewY = Math.max(0, Math.min(max, this.viewY));
  }

  private redraw(): void {
    if (!this.ready) {
      return;
    }
    this.painter.paintRegion(this.ctx, this.canvas.px, this.viewX, this.viewY, this.viewSize(), this.grid);
    // 缩放、平移时画面没变，LiveDisplay 会跳过
    if (this.liveOn) {
      this.live.push(this.canvas.px, '');
    }
  }

  private async setLive(on: boolean): Promise<void> {
    this.liveOn = on;
    if (!on) {
      await this.live.stop();
      return;
    }
    if (await this.live.start()) {
      this.live.push(this.canvas.px, '');
    }
  }

  /** 画布尽量大：按物理像素取 64 的整数倍，每格大小一致 */
  private fitCanvas(width: number, height: number): void {
    const ui = this.getUIContext();
    const avail: number = Math.max(160, Math.min(width, height) - 12);
    const px: number = Math.floor(ui.vp2px(avail) / SIDE) * SIDE;
    const size: number = Math.max(128, ui.px2vp(px));
    if (Math.abs(size - this.canvasSize) > 0.5) {
      this.canvasSize = size;
      setTimeout(() => {
        this.redraw();
      }, 0);
    }
  }

  private refreshColors(): void {
    const all: number[] = this.canvas.colors();
    this.colorCount = all.length;
    this.inPicture = all;
    this.usedColors = all.filter((c: number) => PALETTE_565.indexOf(c) < 0).slice(0, USED_SHOWN);
  }

  private afterChange(): void {
    this.dirty = true;
    this.canUndo = this.history.canUndo();
    this.canRedo = this.history.canRedo();
    this.refreshColors();
  }

  private undo(): void {
    const prev: PixelCanvas | null = this.history.undo(this.canvas);
    if (prev !== null) {
      this.canvas = prev;
      this.afterChange();
      this.redraw();
    }
  }

  private redo(): void {
    const next: PixelCanvas | null = this.history.redo(this.canvas);
    if (next !== null) {
      this.canvas = next;
      this.afterChange();
      this.redraw();
    }
  }

  /** 整幅改动（铺满、清空、减少颜色、整色替换）：先存一步撤销 */
  private wholeChange(fn: (c: PixelCanvas) => void): void {
    this.history.push(this.canvas);
    fn(this.canvas);
    this.afterChange();
    this.redraw();
  }

  private showFlash(msg: string): void {
    this.flash = msg;
    if (this.flashTimer >= 0) {
      clearTimeout(this.flashTimer);
    }
    this.flashTimer = setTimeout(() => {
      this.flash = '';
      this.flashTimer = -1;
    }, 1200);
  }

  // ---- 作画 ----


  /** 对 (x, y) 和镜像位置都执行一次 */
  private both(fn: (mx: (x: number) => number) => void): void {
    fn((x: number) => x);
    if (this.mirror) {
      fn((x: number) => PixelCanvas.mirrorX(x));
    }
  }

  private drawShape(x0: number, y0: number, x1: number, y1: number): void {
    const c: number = this.color;
    this.both((m: (x: number) => number) => {
      if (this.shape === SHAPE_LINE) {
        this.canvas.line(m(x0), y0, m(x1), y1, c, this.brush);
      } else if (this.shape === SHAPE_RECT) {
        this.canvas.rect(m(x0), y0, m(x1), y1, c, this.filled, this.brush);
      } else {
        this.canvas.ellipse(m(x0), y0, m(x1), y1, c, this.filled, this.brush);
      }
    });
  }

  private gridAt(f: Finger): number[] {
    const k: number = this.viewSize() / this.canvasSize;
    return [Math.floor(this.viewX + f.x * k), Math.floor(this.viewY + f.y * k)];
  }

  private clearPressTimer(): void {
    if (this.pressTimer >= 0) {
      clearTimeout(this.pressTimer);
      this.pressTimer = -1;
    }
  }

  /** 单指按下：取色工具直接取；其他工具先等，看是点、拖还是长按 */
  private fingerDown(f: Finger): void {
    const g: number[] = this.gridAt(f);
    this.downX = f.x;
    this.downY = f.y;
    this.startGX = g[0];
    this.startGY = g[1];
    this.lastGX = g[0];
    this.lastGY = g[1];
    if (this.tool === TOOL_PICK) {
      this.mode = MODE_PICK;
      this.pick(g[0], g[1], false);
      return;
    }
    this.mode = MODE_PENDING;
    this.clearPressTimer();
    this.pressTimer = setTimeout(() => {
      this.pressTimer = -1;
      if (this.mode === MODE_PENDING) {
        this.mode = MODE_PICK;
        this.pick(this.startGX, this.startGY, true);
      }
    }, LONG_PRESS_MS);
  }

  /** 真正开始一笔：存撤销快照，先画起点 */
  private beginStroke(): void {
    this.clearPressTimer();
    this.mode = MODE_DRAW;
    this.base = this.canvas.copy();
    this.history.push(this.canvas);
    const x: number = this.startGX;
    const y: number = this.startGY;
    if (this.tool === TOOL_FILL) {
      const c: number = this.color;
      this.both((m: (v: number) => number) => {
        this.canvas.fill(m(x), y, c);
      });
    } else if (this.tool === TOOL_SHAPE) {
      this.drawShape(x, y, x, y);
    } else if (this.tool === TOOL_ERASER) {
      this.both((m: (v: number) => number) => {
        this.canvas.restoreDot(m(x), y, this.original, this.brush);
      });
    } else {
      const c: number = this.color;
      this.both((m: (v: number) => number) => {
        this.canvas.dot(m(x), y, c, this.brush);
      });
    }
    this.redraw();
  }

  private fingerMove(f: Finger): void {
    if (this.mode === MODE_PICK) {
      const g: number[] = this.gridAt(f);
      this.pick(g[0], g[1], false);
      return;
    }
    if (this.mode === MODE_PENDING) {
      if (Math.hypot(f.x - this.downX, f.y - this.downY) < MOVE_SLOP) {
        return;
      }
      if (this.tool === TOOL_FILL) {
        // 油漆桶只认点一下，拖动不填
        this.clearPressTimer();
        this.mode = MODE_NONE;
        return;
      }
      this.beginStroke();
    }
    if (this.mode !== MODE_DRAW) {
      return;
    }
    const g: number[] = this.gridAt(f);
    if (g[0] === this.lastGX && g[1] === this.lastGY) {
      return;
    }
    if (this.tool === TOOL_SHAPE && this.base !== null) {
      this.canvas = this.base.copy();
      this.drawShape(this.startGX, this.startGY, g[0], g[1]);
    } else if (this.tool === TOOL_PEN || this.tool === TOOL_ERASER) {
      const c: number = this.color;
      const x0: number = this.lastGX;
      const y0: number = this.lastGY;
      const erase: boolean = this.tool === TOOL_ERASER;
      this.both((m: (v: number) => number) => {
        if (erase) {
          this.canvas.restoreLine(m(x0), y0, m(g[0]), g[1], this.original, this.brush);
        } else {
          this.canvas.line(m(x0), y0, m(g[0]), g[1], c, this.brush);
        }
      });
    }
    this.lastGX = g[0];
    this.lastGY = g[1];
    this.redraw();
  }

  private fingerUp(): void {
    this.clearPressTimer();
    if (this.mode === MODE_PENDING && this.tool !== TOOL_SHAPE) {
      // 点一下：画笔、橡皮点一个格，油漆桶填充；形状要拖动才画
      this.beginStroke();
    }
    if (this.mode === MODE_DRAW && this.base !== null) {
      if (this.canvas.equals(this.base)) {
        this.history.drop();
      } else {
        this.afterChange();
      }
    }
    if (this.mode === MODE_PICK && this.tool === TOOL_PICK) {
      this.tool = this.toolBeforePick;
    }
    this.base = null;
    this.mode = MODE_NONE;
  }

  /** 第二根手指落下：这一笔不算，恢复原样 */
  private cancelStroke(): void {
    this.clearPressTimer();
    if (this.mode === MODE_DRAW && this.base !== null) {
      this.canvas = this.base;
      this.history.drop();
      this.redraw();
    }
    this.base = null;
  }

  private pick(x: number, y: number, byLongPress: boolean): void {
    if (!PixelCanvas.inside(x, y)) {
      return;
    }
    this.color = this.canvas.get(x, y);
    if (this.tool === TOOL_ERASER) {
      this.tool = TOOL_PEN;
    }
    if (byLongPress) {
      this.showFlash(tr('painter_picked'));
    }
  }

  // ---- 触摸 ----

  private onCanvasTouch(e: TouchEvent): void {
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
    if (pts.length !== before) {
      if (pts.length >= 2) {
        if (this.mode !== MODE_PINCH) {
          this.cancelStroke();
          this.beginPinch(pts);
        }
      } else if (pts.length === 1 && before === 0) {
        this.fingerDown(pts[0]);
      } else if (pts.length === 0) {
        if (this.mode === MODE_PINCH) {
          // 双指轻点：撤销
          if (!this.pinchMoved && Date.now() - this.pinchStart < TWO_TAP_MS && this.history.canUndo()) {
            this.undo();
            this.showFlash(tr('painter_undo'));
          }
          this.mode = MODE_NONE;
        } else {
          this.fingerUp();
        }
      }
      // 双指后剩一根手指：保持缩放模式，等全部抬起
      return;
    }
    if (e.type !== TouchType.Move) {
      return;
    }
    if (this.mode === MODE_PINCH && pts.length >= 2) {
      this.movePinch(pts);
    } else if (pts.length === 1) {
      this.fingerMove(pts[0]);
    }
  }

  private beginPinch(pts: Finger[]): void {
    this.mode = MODE_PINCH;
    this.pinchStart = Date.now();
    this.pinchMoved = false;
    this.pinchDist = Math.max(1, Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y));
    this.pinchZoom = this.zoom;
    this.pinchMidX = (pts[0].x + pts[1].x) / 2;
    this.pinchMidY = (pts[0].y + pts[1].y) / 2;
    const k: number = this.viewSize() / this.canvasSize;
    this.pinchGX = this.viewX + this.pinchMidX * k;
    this.pinchGY = this.viewY + this.pinchMidY * k;
  }

  /** 两指中点下的那一格，缩放和移动后仍在中点下 */
  private movePinch(pts: Finger[]): void {
    const dist: number = Math.max(1, Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y));
    const midX: number = (pts[0].x + pts[1].x) / 2;
    const midY: number = (pts[0].y + pts[1].y) / 2;
    if (Math.abs(dist / this.pinchDist - 1) > 0.06 || Math.hypot(midX - this.pinchMidX, midY - this.pinchMidY) > 10) {
      this.pinchMoved = true;
    }
    this.zoom = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, this.pinchZoom * dist / this.pinchDist));
    const k: number = this.viewSize() / this.canvasSize;
    this.viewX = this.pinchGX - midX * k;
    this.viewY = this.pinchGY - midY * k;
    this.clampView();
    this.redraw();
  }

  // ---- 颜色 ----

  private openCustom(): void {
    const rgb: number = c565ToRgb(this.color);
    this.r = (rgb >> 16) & 255;
    this.gr = (rgb >> 8) & 255;
    this.b = rgb & 255;
    this.customSheet = true;
  }

  private customValue(): number {
    return rgbTo565((this.r << 16) | (this.gr << 8) | this.b);
  }

  private chooseColor(c565: number): void {
    this.color = c565;
    if (this.tool === TOOL_ERASER || this.tool === TOOL_PICK) {
      this.tool = TOOL_PEN;
    }
  }

  /** 长按图中的颜色：把它整体换成当前颜色 */
  private confirmReplace(from: number): void {
    if (from === this.color) {
      this.toast(tr('painter_replace_same'));
      return;
    }
    this.getUIContext().showAlertDialog({
      title: tr('painter_replace'),
      message: tr('painter_replace_q', c565ToCss(from).toUpperCase(), c565ToCss(this.color).toUpperCase()),
      autoCancel: true,
      primaryButton: {
        value: tr('common_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: tr('painter_replace'),
        action: () => {
          const to: number = this.color;
          this.wholeChange((c: PixelCanvas) => {
            c.replaceColor(from, to);
          });
        }
      }
    });
  }

  private tools(): ToolItem[] {
    return [
      new ToolItem(TOOL_PEN, $r('sys.symbol.pencil_tip'), tr('painter_tool_pen')),
      new ToolItem(TOOL_ERASER, $r('sys.symbol.eraser_line'), tr('painter_tool_eraser')),
      new ToolItem(TOOL_FILL, $r('sys.symbol.paint_bucket'), tr('painter_tool_fill')),
      new ToolItem(TOOL_SHAPE, this.shapeIcon(this.shape), tr('painter_tool_shape')),
      new ToolItem(TOOL_PICK, $r('sys.symbol.eyedropper'), tr('painter_tool_pick'))
    ];
  }

  private shapeIcon(s: number): Resource {
    if (s === SHAPE_RECT) {
      return $r('sys.symbol.square');
    }
    return s === SHAPE_ELLIPSE ? $r('sys.symbol.oval') : $r('sys.symbol.line_diagonal');
  }

  private selectTool(t: number): void {
    if (t === TOOL_PICK && this.tool !== TOOL_PICK) {
      this.toolBeforePick = this.tool === TOOL_ERASER ? TOOL_PEN : this.tool;
    }
    this.tool = t;
  }

  // ---- 界面 ----

  @Builder
  topBar() {
    Row({ space: 2 }) {
      Text('‹')
        .fontSize(30)
        .fontColor(T.text)
        .width(44)
        .height(44)
        .textAlign(TextAlign.Center)
        .accessibilityText(tr('common_back'))
        .onClick(() => {
          this.goBack();
        })
      Column({ space: 1 }) {
        Text(tr('painter_title'))
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(T.text)
          .maxLines(1)
        if (this.liveOn && this.liveState === LIVE_ON) {
          Text(tr('live_on_short')).fontSize(11).fontColor(T.green)
        } else if (this.dirty) {
          Text(tr('editor_unsaved')).fontSize(11).fontColor(T.accent)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Column() {
        SymbolGlyph($r('sys.symbol.undo')).fontSize(22).fontColor([this.canUndo ? T.text : T.disabled])
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .accessibilityText(tr('painter_undo'))
      .onClick(() => {
        this.undo();
      })
      Column() {
        SymbolGlyph($r('sys.symbol.redo')).fontSize(22).fontColor([this.canRedo ? T.text : T.disabled])
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .accessibilityText(tr('painter_redo'))
      .onClick(() => {
        this.redo();
      })
      Text(tr('common_save'))
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(T.accent)
        .height(44)
        .padding({ left: 12, right: 12 })
        .onClick(() => {
          this.save();
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 4, right: 8 })
  }

  @Builder
  canvasArea() {
    Stack({ alignContent: Alignment.TopStart }) {
      Canvas(this.ctx)
        .width(this.canvasSize)
        .height(this.canvasSize)
        .backgroundColor('#000000')
        .onReady(() => {
          this.ready = true;
          this.redraw();
        })
        .onTouch((e: TouchEvent) => {
          this.onCanvasTouch(e);
        })
      if (this.flash.length > 0) {
        Row({ space: 6 }) {
          Column()
            .width(14)
            .height(14)
            .borderRadius(3)
            .backgroundColor(c565ToCss(this.color))
            .border({ width: 1, color: T.line })
          Text(this.flash).fontSize(12).fontColor(T.text)
        }
        .padding({ left: 8, right: 10, top: 5, bottom: 5 })
        .backgroundColor('#CC151A23')
        .borderRadius(8)
        .margin(8)
        .hitTestBehavior(HitTestMode.None)
      }
      if (this.zoom > 1.05) {
        Text(`${this.zoom.toFixed(1)}×`)
          .fontSize(11)
          .fontColor(T.sub)
          .padding({ left: 6, right: 6, top: 3, bottom: 3 })
          .backgroundColor('#99151A23')
          .borderRadius(6)
          .position({ x: this.canvasSize - 48, y: this.canvasSize - 28 })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.canvasSize)
    .height(this.canvasSize)
  }

  @Builder
  sizeDots() {
    Row({ space: 4 }) {
      ForEach([1, 2, 3], (s: number) => {
        Column() {
          Column()
            .width(4 + s * 4)
            .height(4 + s * 4)
            .borderRadius(2)
            .backgroundColor(this.brush === s ? T.onAccent : T.sub)
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .borderRadius(8)
        .backgroundColor(this.brush === s ? T.accent : T.bgSoft)
        .accessibilityText(tr('painter_size') + s)
        .onClick(() => {
          this.brush = s;
        })
      }, (s: number) => `${s}`)
    }
  }

  /** 开关的状态在 builder 里直接读（按值传进来的参数不会随状态刷新） */
  private switchOn(key: number): boolean {
    if (key === KEY_MIRROR) {
      return this.mirror;
    }
    if (key === KEY_GRID) {
      return this.grid;
    }
    return this.shape === key;
  }

  private setSwitch(key: number, on: boolean): void {
    if (key === KEY_MIRROR) {
      this.mirror = on;
    } else if (key === KEY_GRID) {
      this.grid = on;
      this.redraw();
    } else if (on) {
      this.shape = key;
    }
  }

  @Builder
  toggleIcon(icon: Resource, key: number, label: string) {
    Column() {
      SymbolGlyph(icon)
        .fontSize(18)
        .fontColor([this.switchOn(key) ? T.onAccent : T.sub])
    }
    .width(32)
    .height(32)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .borderRadius(8)
    .backgroundColor(this.switchOn(key) ? T.accent : T.bgSoft)
    .accessibilityText(label)
    .onClick(() => {
      this.setSwitch(key, key === KEY_MIRROR ? !this.mirror : true);
    })
  }

  /** 橡皮工具旁的「清空 / 还原」：确认后整幅恢复成原图（空白画布就是全黑） */
  private confirmClear(): void {
    this.getUIContext().showAlertDialog({
      title: this.blankOriginal ? tr('painter_clear_q') : tr('painter_restore_q'),
      message: this.blankOriginal ? tr('painter_clear_msg') : tr('painter_restore_msg'),
      autoCancel: true,
      primaryButton: {
        value: tr('common_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: this.blankOriginal ? tr('painter_clear') : tr('painter_restore'),
        fontColor: T.red,
        action: () => {
          const src: PixelCanvas = this.original;
          this.wholeChange((cv: PixelCanvas) => {
            cv.px.set(src.px);
          });
        }
      }
    });
  }

  /** 随工具变化的选项条 */
  @Builder
  contextBar() {
    Row({ space: 6 }) {
      if (this.tool === TOOL_SHAPE) {
        this.toggleIcon($r('sys.symbol.line_diagonal'), SHAPE_LINE, tr('painter_tool_line'))
        this.toggleIcon($r('sys.symbol.square'), SHAPE_RECT, tr('painter_tool_rect'))
        this.toggleIcon($r('sys.symbol.oval'), SHAPE_ELLIPSE, tr('painter_tool_ellipse'))
        if (this.shape !== SHAPE_LINE) {
          Text(this.filled ? tr('painter_filled') : tr('painter_outline'))
            .fontSize(12)
            .fontColor(this.filled ? T.onAccent : T.sub)
            .height(32)
            .padding({ left: 8, right: 8 })
            .borderRadius(8)
            .backgroundColor(this.filled ? T.accent : T.bgSoft)
            .onClick(() => {
              this.filled = !this.filled;
            })
        }
        if (this.shape === SHAPE_LINE || !this.filled) {
          this.sizeDots()
        }
      } else if (this.tool === TOOL_FILL) {
        Text(tr('painter_fill_hint')).fontSize(12).fontColor(T.sub).layoutWeight(1).maxLines(2)
      } else if (this.tool === TOOL_PICK) {
        Text(tr('painter_pick_hint')).fontSize(12).fontColor(T.sub).layoutWeight(1).maxLines(2)
      } else {
        Text(tr('painter_size')).fontSize(12).fontColor(T.sub)
        this.sizeDots()
      }
      Blank()
      if (this.tool === TOOL_ERASER) {
        Text(this.blankOriginal ? tr('painter_clear') : tr('painter_restore'))
          .fontSize(12)
          .fontColor(T.red)
          .height(32)
          .padding({ left: 12, right: 12 })
          .borderRadius(8)
          .backgroundColor(T.bgSoft)
          .onClick(() => {
            this.confirmClear();
          })
      }
      this.toggleIcon($r('sys.symbol.symmetry'), KEY_MIRROR, tr('painter_mirror'))
    }
    .width('100%')
    .height(44)
    .padding({ left: 12, right: 12 })
  }

  /** 色块；画面里用到的颜色右下角有小圆点，长按可以整色替换 */
  @Builder
  swatch(c565: number) {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column()
        .width(30)
        .height(30)
        .borderRadius(6)
        .backgroundColor(c565ToCss(c565))
        .border({
          width: this.color === c565 && this.tool !== TOOL_ERASER ? 2 : 1,
          color: this.color === c565 && this.tool !== TOOL_ERASER ? T.accent : T.line
        })
      if (this.inPicture.indexOf(c565) >= 0) {
        Column()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(T.accent)
          .border({ width: 1, color: T.card })
          .margin(2)
      }
    }
    .width(30)
    .height(30)
    .onClick(() => {
      this.chooseColor(c565);
    })
    .gesture(LongPressGesture().onAction(() => {
      if (this.inPicture.indexOf(c565) >= 0) {
        this.confirmReplace(c565);
      }
    }))
  }

  /** 横向色条：当前颜色（点开自定义）、调色板里没有的图中颜色、调色板；带小圆点的长按整色替换 */
  @Builder
  paletteStrip() {
    Row({ space: 8 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Column()
          .width(40)
          .height(40)
          .borderRadius(10)
          .backgroundColor(c565ToCss(this.color))
          .border({ width: 2, color: T.accent })
        SymbolGlyph($r('sys.symbol.paintpalette'))
          .fontSize(12)
          .fontColor([T.text])
          .padding(2)
          .borderRadius(6)
          .backgroundColor('#CC151A23')
      }
      .width(40)
      .height(40)
      .accessibilityText(tr('painter_custom'))
      .onClick(() => {
        this.openCustom();
      })
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.usedColors, (c: number) => {
            this.swatch(c)
          }, (c: number) => `u${c}`)
          if (this.usedColors.length > 0) {
            Column().width(1).height(24).backgroundColor(T.line).margin({ left: 2, right: 2 })
          }
          ForEach(PALETTE_565, (c: number) => {
            this.swatch(c)
          }, (c: number) => `p${c}`)
        }
        .padding({ right: 12 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .layoutWeight(1)
    }
    .width('100%')
    .height(52)
    .padding({ left: 12 })
    .bindSheet($$this.customSheet, this.customColorSheet(), {
      height: SheetSize.FIT_CONTENT,
      preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
      title: { title: tr('painter_custom') },
      backgroundColor: T.card,
      dragBar: true,
      showClose: true
    })
  }

  @Builder
  toolButton(item: ToolItem) {
    Column({ space: 3 }) {
      SymbolGlyph(item.icon)
        .fontSize(22)
        .fontColor([this.tool === item.tool ? T.onAccent : T.text])
      Text(item.label)
        .fontSize(10)
        .fontColor(this.tool === item.tool ? T.onAccent : T.sub)
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(52)
    .justifyContent(FlexAlign.Center)
    .borderRadius(12)
    .backgroundColor(this.tool === item.tool ? T.accent : Color.Transparent)
    .onClick(() => {
      this.selectTool(item.tool);
    })
  }

  @Builder
  toolStrip() {
    Row({ space: 4 }) {
      ForEach(this.tools(), (item: ToolItem) => {
        this.toolButton(item)
      }, (item: ToolItem) => `${item.tool}_${this.shape}`)
      Column({ space: 3 }) {
        SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(22).fontColor([T.text])
        Text(tr('painter_more')).fontSize(10).fontColor(T.sub)
      }
      .layoutWeight(1)
      .height(52)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.moreSheet = true;
      })
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 4, bottom: 8 })
  }

  @Builder
  sheetToggle(label: string, key: number) {
    Row() {
      Text(label).fontSize(15).fontColor(T.text).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.switchOn(key) })
        .selectedColor(T.accent)
        .onChange((v: boolean) => {
          if (v !== this.switchOn(key)) {
            this.setSwitch(key, v);
          }
        })
    }
    .width('100%')
    .height(48)
  }

  @Builder
  helpRow(icon: Resource, text: string) {
    Row({ space: 10 }) {
      Column() {
        SymbolGlyph(icon).fontSize(16).fontColor([T.accent])
      }
      .width(28)
      .height(28)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(8)
      .backgroundColor(T.accentSoft)
      Text(text).fontSize(13).fontColor(T.text).lineHeight(18).layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  moreSheetContent() {
    Scroll() {
      this.moreSheetBody()
    }
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .width('100%')
    .constraintSize({ maxHeight: this.pageHeight * 0.75 })
  }

  @Builder
  moreSheetBody() {
    Column({ space: 8 }) {
      LiveRow({
        on: this.liveOn,
        state: this.liveState,
        info: this.liveInfo,
        block: LiveDisplay.reason(this.ip, LiveDisplay.knownVersion(this.ip)),
        onToggle: (v: boolean) => {
          this.setLive(v);
        }
      })
      Divider().color(T.line)
      this.sheetToggle(tr('painter_grid'), KEY_GRID)
      Divider().color(T.line)
      Text(tr('painter_reduce')).fontSize(15).fontColor(T.text).width('100%').margin({ top: 4 })
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(REDUCE_OPTIONS, (n: number) => {
          Text(tr('painter_reduce_n', String(n)))
            .fontSize(13)
            .fontColor(T.text)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(8)
            .backgroundColor(T.bgSoft)
            .opacity(this.colorCount > n ? 1 : 0.4)
            .onClick(() => {
              if (this.colorCount <= n) {
                return;
              }
              this.wholeChange((c: PixelCanvas) => {
                c.reduceColors(n);
              });
              this.moreSheet = false;
            })
        }, (n: number) => `${n}`)
      }
      .width('100%')
      Text(tr('painter_reduce_hint', String(this.colorCount)))
        .fontSize(11)
        .fontColor(this.colorCount > MAX_COLORS ? T.accent : T.dim)
        .lineHeight(16)
        .width('100%')
      Column({ space: 10 }) {
        Text(tr('painter_help_title')).fontSize(15).fontWeight(FontWeight.Medium).fontColor(T.text).width('100%')
        this.helpRow($r('sys.symbol.hand_draw'), tr('painter_help_draw'))
        this.helpRow($r('sys.symbol.eyedropper'), tr('painter_help_pick'))
        this.helpRow($r('sys.symbol.hand_zoom_in'), tr('painter_help_zoom'))
        this.helpRow($r('sys.symbol.undo'), tr('painter_help_undo'))
        this.helpRow($r('sys.symbol.paintpalette'), tr('painter_help_replace'))
        this.helpRow($r('sys.symbol.eraser_line'), tr('painter_help_eraser'))
      }
      .width('100%')
      .padding(14)
      .margin({ top: 8 })
      .borderRadius(14)
      .backgroundColor(T.bgSoft)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 4, bottom: 28 })
  }

  @Builder
  channel(idx: number) {
    Row({ space: 10 }) {
      Text(['R', 'G', 'B'][idx]).fontSize(13).fontColor(T.sub).width(16)
      Slider({ value: idx === 0 ? this.r : (idx === 1 ? this.gr : this.b), min: 0, max: 255, step: 1 })
        .selectedColor(T.accent)
        .trackColor(T.bgSoft)
        .layoutWeight(1)
        .onChange((v: number) => {
          if (idx === 0) {
            this.r = Math.round(v);
          } else if (idx === 1) {
            this.gr = Math.round(v);
          } else {
            this.b = Math.round(v);
          }
        })
      Text(`${idx === 0 ? this.r : (idx === 1 ? this.gr : this.b)}`)
        .fontSize(12)
        .fontColor(T.text)
        .width(32)
        .textAlign(TextAlign.End)
    }
    .width('100%')
  }

  @Builder
  customColorSheet() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Column()
          .width(44)
          .height(44)
          .borderRadius(10)
          .backgroundColor(c565ToCss(this.customValue()))
          .border({ width: 1, color: T.line })
        Column({ space: 2 }) {
          Text(c565ToCss(this.customValue()).toUpperCase()).fontSize(15).fontColor(T.text).fontFamily('HarmonyOS Sans Mono')
          Text(tr('color_rgb565_hint')).fontSize(11).fontColor(T.dim)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      this.channel(0)
      this.channel(1)
      this.channel(2)
      Text(tr('common_ok'))
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(T.onAccent)
        .textAlign(TextAlign.Center)
        .width('100%')
        .height(46)
        .borderRadius(14)
        .backgroundColor(T.accent)
        .onClick(() => {
          this.chooseColor(this.customValue());
          this.customSheet = false;
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 4, bottom: 28 })
  }

  build() {
    Column() {
      this.topBar()
      if (this.wide) {
        // 宽屏：左边画布，右边选项、色条、工具
        Row({ space: 12 }) {
          Column() {
            this.canvasArea()
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .onAreaChange((o: Area, n: Area) => {
            this.fitCanvas(Number(n.width), Number(n.height));
          })
          Column({ space: 8 }) {
            this.contextBar()
            this.paletteStrip()
            this.toolStrip()
          }
          .width(400)
          .padding({ top: 8 })
          .backgroundColor(T.card)
          .borderRadius(20)
        }
        .width('100%')
        .constraintSize({ maxWidth: T.maxWideW })
        .padding({ left: 16, right: 16, bottom: 12 })
        .alignItems(VerticalAlign.Center)
        .layoutWeight(1)
      } else {
        Column() {
          this.canvasArea()
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .onAreaChange((o: Area, n: Area) => {
          this.fitCanvas(Number(n.width), Number(n.height));
        })
        Column() {
          this.contextBar()
          this.paletteStrip()
          this.toolStrip()
        }
        .width('100%')
        .constraintSize({ maxWidth: T.maxW })
        .backgroundColor(T.card)
        .borderRadius({ topLeft: 20, topRight: 20 })
        .padding({ top: 6 })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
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
      this.pageHeight = Number(n.height);
    })
    .bindSheet($$this.moreSheet, this.moreSheetContent(), {
      height: SheetSize.FIT_CONTENT,
      preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
      title: { title: tr('painter_more') },
      backgroundColor: T.card,
      dragBar: true,
      showClose: true
    })
  }
}
