import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { toArrayBuffer } from '../model/CustomFace';
import { tr } from '../common/I18n';

/** 「我的表盘」里的一项 */
export class LibraryFace {
  id: string = '';
  name: string = '';
  /** 最近一次保存、应用的时间，列表按它倒序 */
  updated: number = 0;
}

const INDEX_FILE: string = 'index.json';
/** 防止无限增长；每个表盘约 4.6KB */
const MAX_FACES: number = 300;

/**
 * 「我的表盘」：本机收藏的自定义表盘文件（.cwf 原样保存），可以随时再应用到时钟、编辑、分享、删除。
 * 只记录本机收藏了什么，不代表时钟上正在显示什么（表盘也可能在网页、小程序里被换掉）。
 * 文件在应用沙箱 files/faces/ 下，index.json 记名字和时间。
 */
export class FaceLibrary {
  private static dir: string = '';

  static init(ctx: common.Context): void {
    FaceLibrary.dir = ctx.filesDir + '/faces';
    try {
      if (!fs.accessSync(FaceLibrary.dir)) {
        fs.mkdirSync(FaceLibrary.dir);
      }
    } catch (e) {
      hilog.warn(0x0001, 'ClockWise', 'init face library failed: %{public}s', JSON.stringify(e));
    }
  }

  static path(id: string): string {
    return `${FaceLibrary.dir}/${id}.cwf`;
  }

  private static newId(): string {
    return Date.now().toString(36) + Math.floor(Math.random() * 46656).toString(36);
  }

  private static loadIndex(): LibraryFace[] {
    const out: LibraryFace[] = [];
    if (FaceLibrary.dir.length === 0) {
      return out;
    }
    try {
      const file: string = `${FaceLibrary.dir}/${INDEX_FILE}`;
      if (!fs.accessSync(file)) {
        return out;
      }
      const arr = JSON.parse(fs.readTextSync(file)) as Array<Record<string, string | number>>;
      for (let i = 0; i < arr.length; i++) {
        const f = new LibraryFace();
        f.id = String(arr[i]['id'] === undefined ? '' : arr[i]['id']);
        f.name = String(arr[i]['name'] === undefined ? '' : arr[i]['name']);
        const t = arr[i]['updated'];
        f.updated = typeof t === 'number' ? t : 0;
        if (f.id.length > 0 && fs.accessSync(FaceLibrary.path(f.id))) {
          out.push(f);
        }
      }
    } catch (e) {
      hilog.warn(0x0001, 'ClockWise', 'read face index failed: %{public}s', JSON.stringify(e));
    }
    return out;
  }

  private static saveIndex(list: LibraryFace[]): void {
    const file: string = `${FaceLibrary.dir}/${INDEX_FILE}`;
    const tmp: string = file + '.tmp';
    const f = fs.openSync(tmp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(f.fd, JSON.stringify(list));
    } finally {
      fs.closeSync(f);
    }
    fs.renameSync(tmp, file);
  }

  private static writeFace(id: string, bytes: Uint8Array): void {
    const f = fs.openSync(FaceLibrary.path(id), fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(f.fd, toArrayBuffer(bytes));
    } finally {
      fs.closeSync(f);
    }
  }

  /** 按最近更新排序的全部表盘 */
  static list(): LibraryFace[] {
    const list: LibraryFace[] = FaceLibrary.loadIndex();
    list.sort((a: LibraryFace, b: LibraryFace) => b.updated - a.updated);
    return list;
  }

  static find(id: string): LibraryFace | null {
    const list: LibraryFace[] = FaceLibrary.loadIndex();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        return list[i];
      }
    }
    return null;
  }

  static read(id: string): Uint8Array {
    const f = fs.openSync(FaceLibrary.path(id), fs.OpenMode.READ_ONLY);
    try {
      const size: number = fs.statSync(f.fd).size;
      const buf = new ArrayBuffer(size);
      const n: number = fs.readSync(f.fd, buf);
      return new Uint8Array(buf, 0, n);
    } finally {
      fs.closeSync(f);
    }
  }

  private static same(a: Uint8Array, b: Uint8Array): boolean {
    if (a.length !== b.length) {
      return false;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) {
        return false;
      }
    }
    return true;
  }

  /** 内容完全相同的已收藏表盘 */
  static findSame(bytes: Uint8Array): LibraryFace | null {
    const list: LibraryFace[] = FaceLibrary.loadIndex();
    for (let i = 0; i < list.length; i++) {
      try {
        if (FaceLibrary.same(FaceLibrary.read(list[i].id), bytes)) {
          return list[i];
        }
      } catch (e) {
        // 文件坏了就跳过
      }
    }
    return null;
  }

  /**
   * 收藏一个表盘。dedup 为 true 时，已有内容完全相同的就不重复保存，只把它排到最前；
   * 编辑器「另存为」传 false，总是新增一份。
   */
  static add(bytes: Uint8Array, name: string, dedup: boolean = true): LibraryFace {
    const existing: LibraryFace | null = dedup ? FaceLibrary.findSame(bytes) : null;
    if (existing !== null) {
      FaceLibrary.touch(existing.id);
      return existing;
    }
    const list: LibraryFace[] = FaceLibrary.list();
    if (list.length >= MAX_FACES) {
      throw new Error(tr('face_library_full', String(MAX_FACES)));
    }
    const f = new LibraryFace();
    f.id = FaceLibrary.newId();
    f.name = name.length > 0 ? name : tr('face_untitled');
    f.updated = Date.now();
    FaceLibrary.writeFace(f.id, bytes);
    list.push(f);
    FaceLibrary.saveIndex(list);
    return f;
  }

  /** 用新内容覆盖已有的表盘（编辑后保存）；它已被删掉时当作新表盘收藏 */
  static put(id: string, bytes: Uint8Array, name: string): LibraryFace {
    const list: LibraryFace[] = FaceLibrary.loadIndex();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        FaceLibrary.writeFace(id, bytes);
        list[i].updated = Date.now();
        FaceLibrary.saveIndex(list);
        return list[i];
      }
    }
    return FaceLibrary.add(bytes, name);
  }

  /** 名字最长多少个字 */
  static readonly MAX_NAME: number = 30;

  /** 改名。返回实际保存的名字（去掉首尾空格、截到 MAX_NAME）；名字为空或表盘不存在时返回空串 */
  static rename(id: string, name: string): string {
    const n: string = name.trim().substring(0, FaceLibrary.MAX_NAME);
    if (n.length === 0) {
      return '';
    }
    const list: LibraryFace[] = FaceLibrary.loadIndex();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        list[i].name = n;
        FaceLibrary.saveIndex(list);
        return n;
      }
    }
    return '';
  }

  /** 排到最前（刚应用过） */
  static touch(id: string): void {
    const list: LibraryFace[] = FaceLibrary.loadIndex();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        list[i].updated = Date.now();
        FaceLibrary.saveIndex(list);
        return;
      }
    }
  }

  static remove(id: string): void {
    const list: LibraryFace[] = FaceLibrary.loadIndex().filter((f: LibraryFace) => f.id !== id);
    FaceLibrary.saveIndex(list);
    try {
      fs.unlinkSync(FaceLibrary.path(id));
    } catch (e) {
      // 文件已经不在了
    }
  }

  /** 导入文件名转成表盘名：去掉 .cwf 后缀 */
  static nameFromFile(fileName: string): string {
    const n: string = fileName.toLowerCase().endsWith('.cwf') ? fileName.substring(0, fileName.length - 4) : fileName;
    return n.trim().length > 0 ? n.trim() : tr('face_received');
  }

  /** 分享时用的文件名 */
  static fileName(name: string): string {
    const safe: string = name.replace(/[\\/:*?"<>|]/g, '_').trim();
    return (safe.length > 0 ? safe : tr('face_share_filename')) + '.cwf';
  }
}
