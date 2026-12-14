import { BusinessError } from '@kit.BasicServicesKit';
import { T, Card, AppBar, PrimaryButton, GhostButton } from '../components/UI';
import { FaceCover } from '../components/FaceCover';
import { Ui } from '../common/Ui';
import { CwfFiles } from '../common/CwfFiles';
import { image } from '@kit.ImageKit';
import { CwfPainter, faceThumbnail, facePixelMap } from '../common/CwfPainter';
import { FaceLibrary, LibraryFace } from '../service/FaceLibrary';
import { ClockService } from '../service/ClockService';
import { CustomFaceService, SlotResult, CUSTOM_FACE_MIN_VERSION, firmwareAtLeast } from '../service/CustomFaceService';
import { SlotFace } from '../common/SlotFace';
import { ClockConfig, SetField } from '../model/ClockConfig';
import { CUSTOM_FACE_ID, faceTitle } from '../model/Faces';
import { DecodedFace, decodeFace, renderFace, backgroundFrame } from '../model/CustomFace';
import { clockHeader } from '../model/DisplayFrame';
import { LiveDisplay, LIVE_CHECKING, LIVE_ERROR, LIVE_OFF, LIVE_ON } from '../service/LiveDisplay';
import { FaceFileParam } from '../model/Route';
import { tr } from '../common/I18n';

/** 「我的表盘」每个缩略图大约占的宽度（含间距），列数按卡片宽度算，至少 3 列 */
const LIBRARY_TILE_W: number = 140;
const LIBRARY_MIN_COLUMNS: number = 3;
const LIBRARY_MAX_COLUMNS: number = 8;
const MIN_VERSION: number = CUSTOM_FACE_MIN_VERSION;
const PREVIEW_SIZE: number = 192;
const FRAME_MS: number = 60;

/**
 * 自定义表盘（28 号 Custom 表盘）：我的表盘、制作、导入 .cwf、恢复默认、切换到自定义表盘，全部原生实现。
 * 从其他应用分享或打开的 .cwf 也会进到这里（参数 file）。
 * 导入的文件和「我的表盘」里的表盘都在同一个半屏弹窗里预览和操作；应用到时钟时自动收进「我的表盘」。
 * 固件 v4.42 起能读回时钟保存的表盘：顶部卡片显示它的缩略图，「从时钟读取」在同一个弹窗里打开它。
 */
@Entry
@Component
struct CustomFacePage {
  @State ip: string = '';
  @State loading: boolean = true;
  @State error: string = '';
  @State current: number = 0;
  @State version: string = '';
  @State switching: boolean = false;
  @State importNote: string = '';
  @State applying: boolean = false;
  @State resetting: boolean = false;
  /** 恢复默认的结果，常驻显示在卡片里（toast 一闪而过容易错过） */
  @State resetStatus: string = '';
  @State status: string = '';
  /** 导入弹窗（半屏面板）是否显示 */
  @State showSheet: boolean = false;
  @State importName: string = '';
  /** 弹窗里正在改名（名字变成输入框） */
  @State renaming: boolean = false;
  @State nameDraft: string = '';
  /** 最近一次应用到时钟的结果，常驻显示在顶部卡片里 */
  @State lastResult: string = '';
  @State statusOk: boolean = false;
  /** 弹窗里的表盘在「我的表盘」中的 id；还没收藏的导入文件为空 */
  @State sheetFaceId: string = '';
  @State faces: LibraryFace[] = [];
  /** 缩略图换了以后自增，让列表刷新 */
  @State thumbRev: number = 0;
  @State libraryColumns: number = LIBRARY_MIN_COLUMNS;
  /** 宽屏（平板横屏、PC）时两栏：左边操作，右边「我的表盘」 */
  @State wide: boolean = false;
  /** 弹窗里的表盘是从时钟读回来的 */
  @State sheetFromClock: boolean = false;
  @State readingSlot: boolean = false;
  /** 顶部卡片里关于时钟所存表盘的一行说明 */
  @State slotLine: string = '';
  /** 时钟里保存的表盘的缩略图。必须是状态变量：放在普通字段里，表盘换了界面也不会重画 */
  @State slotMap: image.PixelMap | undefined = undefined;
  /** slotMap 所属的 SlotFace，换图时用来释放 */
  private slot: SlotFace | null = null;
  /** 弹窗里的「在时钟上看看」（固件 v4.5 外部显示）：不写闪存，关掉弹窗就恢复原表盘 */
  @State lookState: number = LIVE_OFF;
  @State lookInfo: string = '';
  private look: LiveDisplay = new LiveDisplay('');
  private thumbs: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private imported: DecodedFace | null = null;
  private shownOnce: boolean = false;
  /** 页面还没显示时收到的文件，等进场动画结束再弹出 */
  private pendingSheet: boolean = false;
  private painter: CwfPainter = new CwfPainter();
  private ctx: CanvasRenderingContext2D = CwfPainter.newPxContext();
  private ready: boolean = false;
  private timer: number = -1;
  private started: number = Date.now();

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg, 2500);
  }

  aboutToAppear(): void {
    const p = Ui.params(this.getUIContext()) as FaceFileParam;
    if (p !== undefined) {
      this.ip = p.ip !== undefined ? p.ip : '';
      if (p.file !== undefined && p.file.length > 0) {
        this.openFile(p.file, CustomFacePage.incomingName(p.file));
      }
    }
    this.reloadLibrary();
    this.look = new LiveDisplay(this.ip);
    this.look.onChange = (state: number, info: string) => {
      this.lookState = state;
      this.lookInfo = info;
    };
    this.load();
  }

  onPageShow(): void {
    this.startLoop();
    // 从编辑器回来时，时钟上的表盘可能已经变了
    if (!this.shownOnce) {
      this.shownOnce = true;
      if (this.pendingSheet) {
        this.pendingSheet = false;
        setTimeout(() => {
          this.showSheet = this.imported !== null;
        }, 350);
      }
      return;
    }
    // 从编辑器回来：表盘可能保存过，时钟上的表盘也可能变了
    this.reloadLibrary();
    this.load(true);
  }

  /** 其他应用传来的文件缓存成了 incoming_时间戳.cwf 或原文件名，显示时尽量用原文件名 */
  private static incomingName(path: string): string {
    const name: string = path.substring(path.lastIndexOf('/') + 1);
    return name.startsWith('incoming_') || name.length === 0 ? tr('face_received_file') : name;
  }

  onPageHide(): void {
    this.stopLoop();
  }

  aboutToDisappear(): void {
    this.look.stop();
    this.stopLoop();
    this.painter.release();
    this.releaseThumbs();
    this.slotMap = undefined;
    if (this.slot !== null) {
      this.slot.release();
      this.slot = null;
    }
  }

  // ---- 我的表盘 ----

  private releaseThumbs(): void {
    this.thumbs.forEach((pm: image.PixelMap) => {
      pm.release();
    });
    this.thumbs.clear();
  }

  private reloadLibrary(): void {
    const list: LibraryFace[] = FaceLibrary.list();
    this.releaseThumbs();
    for (let i = 0; i < list.length; i++) {
      try {
        this.thumbs.set(list[i].id, facePixelMap(decodeFace(FaceLibrary.read(list[i].id)).design));
      } catch (e) {
        // 文件坏了就不显示缩略图
      }
    }
    this.faces = list;
    this.thumbRev++;
    this.slotLine = this.slotText();
  }

  private thumbOf(id: string): image.PixelMap | undefined {
    return this.thumbRev >= 0 ? this.thumbs.get(id) : undefined;
  }

  /** 按行分组，每行 libraryColumns 个，最后一行补空位 */
  private libraryRows(): LibraryFace[][] {
    const rows: LibraryFace[][] = [];
    for (let i = 0; i < this.faces.length; i += this.libraryColumns) {
      rows.push(this.faces.slice(i, i + this.libraryColumns));
    }
    return rows;
  }

  private onLibraryWidth(w: number): void {
    const n: number = Math.max(LIBRARY_MIN_COLUMNS, Math.min(LIBRARY_MAX_COLUMNS, Math.floor((w + 10) / LIBRARY_TILE_W)));
    if (n !== this.libraryColumns) {
      this.libraryColumns = n;
    }
  }

  private fillers(row: LibraryFace[]): number[] {
    const out: number[] = [];
    for (let i = row.length; i < this.libraryColumns; i++) {
      out.push(i);
    }
    return out;
  }

  private openLibraryFace(face: LibraryFace): void {
    try {
      const decoded: DecodedFace = decodeFace(FaceLibrary.read(face.id));
      this.showFace(decoded, face.name, face.id);
    } catch (e) {
      this.toast(tr('face_library_damaged'));
    }
  }

  private showFace(decoded: DecodedFace, name: string, faceId: string, fromClock: boolean = false): void {
    this.imported = decoded;
    this.sheetFromClock = fromClock;
    this.importName = name;
    this.sheetFaceId = faceId;
    this.renaming = false;
    this.importNote = decoded.hasAppearance ? '' : tr('face_import_legacy');
    this.status = '';
    this.statusOk = false;
    this.started = Date.now();
    if (this.shownOnce) {
      this.showSheet = true;
    } else {
      this.pendingSheet = true;
    }
  }

  /** 收进「我的表盘」，返回是否成功 */
  private saveToLibrary(): boolean {
    if (this.imported === null) {
      return false;
    }
    try {
      if (this.sheetFaceId.length > 0) {
        FaceLibrary.touch(this.sheetFaceId);
      } else {
        const name: string = this.importName === tr('face_received_file') ? tr('face_received') : FaceLibrary.nameFromFile(this.importName);
        const f: LibraryFace = FaceLibrary.add(this.imported.raw, name);
        this.sheetFaceId = f.id;
        this.importName = f.name;
      }
      this.reloadLibrary();
      return true;
    } catch (e) {
      this.toast((e as Error).message.length > 0 ? (e as Error).message : tr('common_save_failed'));
      return false;
    }
  }

  private commitRename(): void {
    const name: string = FaceLibrary.rename(this.sheetFaceId, this.nameDraft);
    if (name.length === 0) {
      this.toast(tr('face_name_empty'));
      return;
    }
    this.importName = name;
    this.renaming = false;
    this.reloadLibrary();
    this.toast(tr('face_renamed'));
  }

  private confirmDelete(): void {
    const id: string = this.sheetFaceId;
    const name: string = this.importName;
    this.getUIContext().showAlertDialog({
      title: tr('face_delete_q'),
      message: tr('face_delete_msg', String(name)),
      autoCancel: true,
      primaryButton: {
        value: tr('common_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: tr('common_delete'),
        fontColor: T.red,
        action: () => {
          FaceLibrary.remove(id);
          this.showSheet = false;
          this.reloadLibrary();
          this.toast(tr('common_deleted'));
        }
      }
    });
  }

  private async load(silent: boolean = false): Promise<void> {
    if (this.ip.length === 0) {
      this.loading = false;
      return;
    }
    if (!silent) {
      this.loading = true;
    }
    try {
      const cfg: ClockConfig = await ClockService.fetchConfig(this.ip);
      this.current = cfg.clockFace;
      this.version = cfg.version;
      LiveDisplay.remember(this.ip, cfg.version);
      this.error = '';
    } catch (e) {
      if (!silent) {
        this.error = ClockService.errorText(e as BusinessError);
      }
    } finally {
      this.loading = false;
    }
    await this.refreshSlot();
  }

  // ---- 时钟里保存的表盘 ----

  /** 换缩略图：界面先换成新图，旧图过一会儿再释放，免得界面还没重画就用到已释放的图 */
  private setSlot(s: SlotFace | null): void {
    const old: SlotFace | null = this.slot;
    this.slot = s;
    this.slotMap = s !== null && s.pixelMap !== null ? s.pixelMap : undefined;
    this.slotLine = this.slotText();
    if (old !== null && old !== s) {
      setTimeout(() => {
        old.release();
      }, 1000);
    }
  }

  /** 进页面、从编辑器回来时现读一次；连不上时保留原来的缩略图 */
  private async refreshSlot(): Promise<void> {
    if (!this.canWrite()) {
      this.setSlot(null);
      return;
    }
    const s: SlotFace = await SlotFace.read(this.ip, this.version);
    if (s.code === 'failed') {
      s.release();
      return;
    }
    this.setSlot(s);
  }

  private slotText(): string {
    if (this.slot === null) {
      return '';
    }
    if (this.slot.ok()) {
      const same: LibraryFace | null = FaceLibrary.findSame((this.slot.decoded as DecodedFace).raw);
      return same !== null ? tr('face_slot_saved_as', same.name) : '';
    }
    return this.slot.code === 'read_empty' ? this.slot.message() : '';
  }

  /** 和时钟编辑器的「从时钟读取」一样：读回时钟保存的表盘，在弹窗里预览、编辑、收藏、分享 */
  private async readFromClock(): Promise<void> {
    if (this.readingSlot || !this.canWrite()) {
      return;
    }
    this.readingSlot = true;
    const s: SlotFace = await SlotFace.read(this.ip, this.version);
    this.readingSlot = false;
    if (s.code === 'failed') {
      s.release();
      this.toast(s.message());
      return;
    }
    this.setSlot(s);
    if (!s.ok()) {
      this.toast(s.message());
      return;
    }
    const decoded: DecodedFace = s.decoded as DecodedFace;
    const same: LibraryFace | null = FaceLibrary.findSame(decoded.raw);
    if (same !== null) {
      this.showFace(decoded, same.name, same.id, true);
    } else {
      this.showFace(decoded, tr('face_from_clock'), '', true);
    }
  }

  @Builder
  slotCover(size: number) {
    if (this.slotMap !== undefined) {
      Image(this.slotMap as image.PixelMap)
        .width(size)
        .aspectRatio(1)
        .objectFit(ImageFit.Fill)
        .interpolation(ImageInterpolation.None)
        .borderRadius(12)
        .backgroundColor('#000000')
    } else {
      FaceCover({ faceId: CUSTOM_FACE_ID, coverSize: size })
    }
  }

  private connected(): boolean {
    return this.ip.length > 0 && this.error.length === 0;
  }

  /** 版本号解析不了时按支持处理，交给时钟判断 */
  private supported(): boolean {
    return firmwareAtLeast(this.version, MIN_VERSION);
  }

  private canWrite(): boolean {
    return this.connected() && this.supported();
  }

  // ---- 预览动画 ----

  private startLoop(): void {
    if (this.timer < 0) {
      this.timer = setInterval(() => {
        this.paint();
      }, FRAME_MS);
    }
  }

  private stopLoop(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private paint(): void {
    if (!this.ready || this.imported === null) {
      return;
    }
    const r = renderFace(this.imported.design, 0, Date.now() - this.started);
    this.painter.paint(this.ctx, r.frame);
  }

  // ---- 导入 ----

  private openFile(uriOrPath: string, name: string): void {
    try {
      const decoded: DecodedFace = decodeFace(CwfFiles.read(uriOrPath));
      // 已经收藏过同一个表盘，就当作打开收藏的那个
      const same: LibraryFace | null = FaceLibrary.findSame(decoded.raw);
      if (same !== null) {
        this.showFace(decoded, same.name, same.id);
      } else {
        this.showFace(decoded, name, '');
      }
    } catch (e) {
      this.toast((e as Error).message.length > 0 ? (e as Error).message : tr('face_read_failed'));
    }
  }

  private async pickFile(): Promise<void> {
    let uri: string = '';
    try {
      uri = await CwfFiles.pick(Ui.abilityContext(this.getUIContext()));
    } catch (e) {
      uri = '';
    }
    if (uri.length > 0) {
      const name: string = decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1));
      this.openFile(uri, name);
    }
  }

  /** 弹窗关闭后清掉导入的内容；在时钟上看着的恢复原表盘 */
  private cancelImport(): void {
    this.look.stop();
    this.renaming = false;
    this.imported = null;
    this.importNote = '';
    this.status = '';
    this.statusOk = false;
    this.sheetFaceId = '';
    this.sheetFromClock = false;
    this.ready = false;
  }

  private async applyImport(): Promise<void> {
    if (this.imported === null || this.applying) {
      return;
    }
    const face: DecodedFace = this.imported;
    this.applying = true;
    this.status = tr('face_saving_to_clock');
    // 先退出「在时钟上看看」，应用后时钟才会显示这个表盘
    await this.look.stop();
    // 导入的文件原样上传，不重新编码
    const r: SlotResult = await CustomFaceService.apply(this.ip, face.raw);
    this.applying = false;
    this.status = r.message();
    this.statusOk = r.ok;
    if (r.ok) {
      this.current = CUSTOM_FACE_ID;
      this.lastResult = r.message();
      // 应用过的表盘收进「我的表盘」，收起弹窗；之后可以在「我的表盘」里再打开
      this.saveToLibrary();
      this.setSlot(SlotFace.fromDecoded(face));
      this.showSheet = false;
      this.toast(r.message());
    }
  }

  private editImport(): void {
    if (this.imported === null) {
      return;
    }
    try {
      const faceId: string = this.sheetFaceId;
      const path: string = faceId.length > 0 ? FaceLibrary.path(faceId) :
        CwfFiles.writeCache(Ui.abilityContext(this.getUIContext()), this.imported.raw, 'editing.cwf');
      this.showSheet = false;
      Ui.push(this.getUIContext(), 'pages/CustomFaceEditorPage', new FaceFileParam(this.ip, path, faceId));
    } catch (e) {
      this.toast(tr('face_editor_failed'));
    }
  }

  private async shareImport(): Promise<void> {
    if (this.imported === null) {
      return;
    }
    const name: string = this.sheetFaceId.length > 0 ? FaceLibrary.fileName(this.importName) :
      (this.importName.endsWith('.cwf') ? this.importName : CwfFiles.defaultName());
    try {
      await CwfFiles.share(Ui.abilityContext(this.getUIContext()), this.imported.raw, name,
        await faceThumbnail(this.imported.design));
    } catch (e) {
      this.toast(tr('face_share_failed'));
    }
  }

  // ---- 恢复默认 / 切换 ----

  private confirmReset(): void {
    this.getUIContext().showAlertDialog({
      title: tr('face_reset_q'),
      message: tr('face_reset_msg'),
      autoCancel: true,
      primaryButton: {
        value: tr('common_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: tr('face_reset'),
        fontColor: T.red,
        action: () => {
          this.reset();
        }
      }
    });
  }

  private async reset(): Promise<void> {
    if (this.resetting) {
      return;
    }
    this.resetting = true;
    this.resetStatus = '';
    const r: SlotResult = await CustomFaceService.reset(this.ip);
    this.resetting = false;
    this.resetStatus = r.message();
    if (r.ok) {
      this.lastResult = '';
      this.setSlot(new SlotFace('read_empty'));
    }
    this.toast(r.message());
  }

  private async useCustomFace(): Promise<void> {
    if (this.switching) {
      return;
    }
    this.switching = true;
    try {
      await ClockService.apply(this.ip, [new SetField('clockFace', `${CUSTOM_FACE_ID}`)]);
      this.current = CUSTOM_FACE_ID;
      this.toast(tr('face_switched_custom'));
    } catch (e) {
      this.toast(tr('face_switch_failed'));
    } finally {
      this.switching = false;
    }
  }

  private statusText(): string {
    if (this.ip.length === 0) {
      return tr('face_status_no_clock');
    }
    if (this.error.length > 0) {
      return tr('face_status_offline');
    }
    if (this.current === CUSTOM_FACE_ID) {
      return tr('face_status_showing');
    }
    return tr('face_status_current', String(faceTitle(this.current)));
  }

  @Builder
  statusCard() {
    Card({ title: tr('face_slot_title'), subtitle: this.version.length > 0 ? tr('common_fw_version', String(this.version)) : '' }) {
      Column({ space: 12 }) {
        Row({ space: 14 }) {
          this.slotCover(88)
          Column({ space: 6 }) {
            Text(this.statusText())
              .fontSize(14)
              .fontColor(this.current === CUSTOM_FACE_ID && this.connected() ? T.green : T.text)
            Text(this.ip.length === 0 ? tr('face_slot_desc_offline') :
              tr('face_slot_desc'))
              .fontSize(11)
              .fontColor(T.dim)
              .lineHeight(16)
            if (this.lastResult.length > 0) {
              Text(this.lastResult).fontSize(11).fontColor(T.green).lineHeight(16)
            }
            if (this.slotLine.length > 0) {
              Text(this.slotLine).fontSize(11).fontColor(T.sub).lineHeight(16)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')

        if (this.connected() && !this.supported()) {
          Text(tr('face_fw_too_old_full', String(this.version), String(MIN_VERSION)))
            .fontSize(12)
            .fontColor(T.accent)
            .lineHeight(18)
        }

        if (this.connected()) {
          PrimaryButton({
            text: this.current === CUSTOM_FACE_ID ? tr('face_showing_custom') : tr('face_show_custom'),
            active: this.canWrite() && this.current !== CUSTOM_FACE_ID,
            loading: this.switching,
            onTap: () => {
              this.useCustomFace();
            }
          })
          if (this.supported()) {
            GhostButton({
              text: this.readingSlot ? tr('face_reading_from_clock') : tr('face_read_from_clock'),
              onTap: () => {
                this.readFromClock();
              }
            })
          }
        }
      }
      .width('100%')
    }
  }

  @Builder
  libraryCard() {
    Card({ title: tr('face_library'), subtitle: this.faces.length > 0 ? tr('common_count', String(this.faces.length)) : '' }) {
      Column({ space: 12 }) {
        if (this.faces.length === 0) {
          Text(tr('face_library_empty'))
            .fontSize(12)
            .fontColor(T.sub)
            .lineHeight(18)
        } else {
          ForEach(this.libraryRows(), (row: LibraryFace[]) => {
            Row({ space: 10 }) {
              ForEach(row, (f: LibraryFace) => {
                Column({ space: 6 }) {
                  if (this.thumbOf(f.id) !== undefined) {
                    Image(this.thumbOf(f.id) as image.PixelMap)
                      .width('100%')
                      .aspectRatio(1)
                      .objectFit(ImageFit.Fill)
                      .interpolation(ImageInterpolation.None)
                      .borderRadius(10)
                      .backgroundColor('#000000')
                  } else {
                    Column()
                      .width('100%')
                      .aspectRatio(1)
                      .borderRadius(10)
                      .backgroundColor(T.bgSoft)
                  }
                  Text(f.name)
                    .fontSize(11)
                    .fontColor(T.sub)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .textAlign(TextAlign.Center)
                }
                .layoutWeight(1)
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => {
                  this.openLibraryFace(f);
                })
              }, (f: LibraryFace) => `${f.id}_${f.updated}_${this.thumbRev}`)
              ForEach(this.fillers(row), (i: number) => {
                Column().layoutWeight(1)
              }, (i: number) => `filler_${i}`)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (row: LibraryFace[]) => row.map((f: LibraryFace) => `${f.id}_${f.updated}`).join('|') + `_${this.thumbRev}_${this.libraryColumns}`)
          Text(tr('face_library_hint'))
            .fontSize(11)
            .fontColor(T.dim)
            .lineHeight(16)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((o: Area, n: Area) => {
        this.onLibraryWidth(Number(n.width));
      })
    }
  }

  @Builder
  importCard() {
    Card({ title: tr('face_import_title') }) {
      Column({ space: 12 }) {
        Text(tr('face_import_desc'))
          .fontSize(12)
          .fontColor(T.sub)
          .lineHeight(18)
        GhostButton({ text: tr('face_import_pick'), onTap: () => {
          this.pickFile();
        } })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  // ---- 在时钟上看看 ----

  private lookBlock(): string {
    if (this.ip.length > 0 && this.error.length > 0) {
      return tr('face_sheet_offline');
    }
    return LiveDisplay.reason(this.ip, this.version);
  }

  private looking(): boolean {
    return this.lookState === LIVE_CHECKING || this.lookState === LIVE_ON;
  }

  /** 把弹窗里的表盘（背景 + 时间样式）推到时钟上看看；再点一次停止 */
  private async toggleLook(): Promise<void> {
    if (this.looking()) {
      await this.look.stop();
      return;
    }
    if (this.imported === null || this.lookBlock().length > 0) {
      return;
    }
    const d = this.imported.design;
    this.look.push(backgroundFrame(d.background), clockHeader(d));
    await this.look.start();
  }

  private lookText(): string {
    const block: string = this.lookBlock();
    if (block.length > 0) {
      return tr('look_block', block);
    }
    if (this.lookState === LIVE_ERROR) {
      return this.lookInfo;
    }
    if (this.looking()) {
      return tr('look_on');
    }
    return tr('look_hint');
  }

  /** 不能应用到时钟时的原因，能应用时为空 */
  private writeHint(): string {
    if (this.ip.length === 0) {
      return tr('face_sheet_no_clock');
    }
    if (this.error.length > 0) {
      return tr('face_sheet_offline');
    }
    if (!this.supported()) {
      return tr('face_fw_too_old', String(this.version), String(MIN_VERSION));
    }
    return '';
  }

  @Builder
  importSheet() {
    Column({ space: 12 }) {
      Canvas(this.ctx)
        .width(PREVIEW_SIZE)
        .height(PREVIEW_SIZE)
        .backgroundColor('#000000')
        .onReady(() => {
          this.ready = true;
          this.paint();
        })
        .onDisAppear(() => {
          this.ready = false;
        })
      if (this.renaming) {
        // 改名：输入框旁边放明显的「保存 / 取消」，不只靠键盘回车
        Row({ space: 8 }) {
          TextInput({ text: this.nameDraft, placeholder: tr('face_name_placeholder') })
            .maxLength(FaceLibrary.MAX_NAME)
            .defaultFocus(true)
            .height(40)
            .layoutWeight(1)
            .fontColor(T.text)
            .placeholderColor(T.dim)
            .backgroundColor(T.bgSoft)
            .borderRadius(10)
            .onChange((v: string) => {
              this.nameDraft = v;
            })
            .onSubmit(() => {
              this.commitRename();
            })
          Text(tr('common_save'))
            .fontSize(14)
            .fontColor(this.nameDraft.trim().length > 0 ? T.accent : T.dim)
            .padding({ left: 8, right: 8, top: 8, bottom: 8 })
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              this.commitRename();
            })
          Text(tr('common_cancel'))
            .fontSize(14)
            .fontColor(T.sub)
            .padding({ left: 4, right: 4, top: 8, bottom: 8 })
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              this.renaming = false;
            })
        }
        .width('100%')
      } else {
        Row({ space: 8 }) {
          Text(this.importName)
            .fontSize(13)
            .fontColor(T.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.sheetFaceId.length > 0) {
            Text(tr('face_rename'))
              .fontSize(12)
              .fontColor(T.accent)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(T.accentSoft)
              .borderRadius(8)
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                this.nameDraft = this.importName;
                this.renaming = true;
              })
          }
        }
        .justifyContent(FlexAlign.Center)
      }
      if (this.importNote.length > 0) {
        Text(this.importNote).fontSize(11).fontColor(T.accent).lineHeight(16).width('100%')
      }
      if (this.writeHint().length > 0) {
        Text(this.writeHint()).fontSize(11).fontColor(T.dim).lineHeight(16).width('100%')
      }
      PrimaryButton({
        text: this.applying ? tr('face_saving_to_clock') : tr('face_apply'),
        active: this.canWrite() && !this.applying,
        loading: this.applying,
        onTap: () => {
          this.applyImport();
        }
      })
      Column({ space: 6 }) {
        GhostButton({
          text: this.looking() ? tr('look_stop') : tr('look_button'),
          color: this.looking() ? T.accent : T.text,
          onTap: () => {
            this.toggleLook();
          }
        })
          .width('100%')
          .opacity(this.lookBlock().length > 0 ? 0.45 : 1)
        Text(this.lookText())
          .fontSize(11)
          .fontColor(this.looking() ? T.green : T.dim)
          .lineHeight(16)
          .width('100%')
      }
      .width('100%')
      Row({ space: 10 }) {
        if (this.sheetFaceId.length === 0) {
          GhostButton({ text: tr('common_save'), onTap: () => {
            if (this.saveToLibrary()) {
              this.showSheet = false;
              this.toast(tr('face_saved_to_library'));
            }
          } })
            .layoutWeight(1)
        }
        GhostButton({ text: tr('common_edit'), onTap: () => {
          this.editImport();
        } })
          .layoutWeight(1)
        GhostButton({ text: tr('common_share'), onTap: () => {
          this.shareImport();
        } })
          .layoutWeight(1)
        if (this.sheetFaceId.length > 0) {
          GhostButton({ text: tr('common_delete'), color: T.red, onTap: () => {
            this.confirmDelete();
          } })
            .layoutWeight(1)
        }
      }
      .width('100%')
      if (this.status.length > 0 && !this.applying) {
        Text(this.status).fontSize(12).fontColor(this.statusOk ? T.green : T.accent).lineHeight(18).width('100%')
      } else if (this.sheetFaceId.length === 0) {
        Text(tr('face_import_footer'))
          .fontSize(11)
          .fontColor(T.dim)
          .lineHeight(16)
          .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 4, bottom: 28 })
  }

  /** 制作、导入、恢复默认，以及文件格式说明 */
  @Builder
  actionCards() {
    Card({ title: tr('face_make') }) {
      Column({ space: 10 }) {
        Text(tr('face_make_desc'))
          .fontSize(12)
          .fontColor(T.sub)
          .lineHeight(18)
        Row({ space: 10 }) {
          GhostButton({ text: tr('face_make_new'), onTap: () => {
            Ui.push(this.getUIContext(), 'pages/CustomFaceEditorPage', new FaceFileParam(this.ip, ''));
          } })
            .layoutWeight(1)
          GhostButton({ text: tr('face_make_draw'), onTap: () => {
            Ui.push(this.getUIContext(), 'pages/CustomFaceEditorPage', new FaceFileParam(this.ip, '', '', true));
          } })
            .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }

    this.importCard()

    if (this.connected()) {
      Card({ title: tr('face_reset') }) {
        Column({ space: 10 }) {
          Text(tr('face_reset_desc'))
            .fontSize(12)
            .fontColor(T.sub)
            .lineHeight(18)
          GhostButton({
            text: this.resetting ? tr('face_resetting') : tr('face_reset_button'),
            color: T.red,
            onTap: () => {
              if (this.canWrite()) {
                this.confirmReset();
              }
            }
          })
          if (this.resetStatus.length > 0) {
            Text(this.resetStatus).fontSize(12).fontColor(T.sub).lineHeight(18)
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }

    Text(tr('face_cwf_compat'))
      .fontSize(10)
      .fontColor(T.dim)
      .lineHeight(15)
      .padding({ bottom: 28 })
  }

  build() {
    Column() {
      AppBar({ title: tr('face_custom_title'), onBack: () => {
        Ui.back(this.getUIContext());
      } })

      if (this.loading) {
        Column() {
          LoadingProgress().width(34).height(34).color(T.accent)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        if (this.wide) {
          // 宽屏：左栏状态和操作，右栏「我的表盘」，各自滚动
          Row({ space: 16 }) {
            Scroll() {
              Column({ space: 14 }) {
                this.statusCard()
                this.actionCards()
              }
              .width('100%')
            }
            .scrollBar(BarState.Off)
            .align(Alignment.Top)
            .width(400)
            .height('100%')

            Scroll() {
              Column() {
                this.libraryCard()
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
              this.statusCard()
              this.libraryCard()
              this.actionCards()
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
    .bindSheet($$this.showSheet, this.importSheet(), {
      height: SheetSize.FIT_CONTENT,
      // 宽屏居中弹出，窄屏从底部弹出
      preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
      title: {
        title: this.sheetFaceId.length > 0 ? tr('face_library') :
          (this.sheetFromClock ? tr('face_from_clock') : tr('face_import_sheet'))
      },
      backgroundColor: T.card,
      dragBar: true,
      showClose: true,
      // 正在写入时钟时不让关掉，避免用户以为取消了
      onWillDismiss: (action: DismissSheetAction) => {
        if (!this.applying) {
          action.dismiss();
        }
      },
      onDisappear: () => {
        this.cancelImport();
      }
    })
  }
}
