import { common } from '@kit.AbilityKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { toArrayBuffer } from '../model/CustomFace';
import { tr } from './I18n';

/** 在 resources/rawfile/arkdata/utd/utd.json5 里声明的 .cwf 文件类型 */
export const CWF_UTD: string = 'wilk.cp.next.clockface';
/** 从其他应用收到的 .cwf 在沙箱里的路径（AppStorage 键），首页监听它并跳到自定义表盘页；读取失败时值为 'error' */
export const INCOMING_CWF_KEY: string = 'incomingCwf';
const MAX_SIZE: number = 64 * 1024;

/**
 * .cwf 文件的读写、保存与系统分享。
 */
export class CwfFiles {
  static defaultName(): string {
    const d = new Date();
    const two = (n: number): string => n < 10 ? '0' + n : '' + n;
    return `${tr('face_share_filename')}_${d.getFullYear()}${two(d.getMonth() + 1)}${two(d.getDate())}_${two(d.getHours())}${two(d.getMinutes())}.cwf`;
  }

  /** 读取 URI 或沙箱路径指向的文件（其他应用传来的 URI 要尽快读，授权可能是临时的） */
  static read(uriOrPath: string): Uint8Array {
    const file = fs.openSync(uriOrPath, fs.OpenMode.READ_ONLY);
    try {
      const size: number = fs.statSync(file.fd).size;
      if (size > MAX_SIZE) {
        throw new Error(tr('err_file_too_large'));
      }
      const buf = new ArrayBuffer(size);
      let read: number = 0;
      while (read < size) {
        const n: number = fs.readSync(file.fd, buf, { offset: read, length: size - read });
        if (n <= 0) {
          break;
        }
        read += n;
      }
      return new Uint8Array(buf, 0, read);
    } finally {
      fs.closeSync(file);
    }
  }

  /** 写到缓存目录，返回沙箱路径 */
  static writeCache(ctx: common.Context, bytes: Uint8Array, name: string): string {
    const dir: string = ctx.cacheDir + '/cwf';
    if (!fs.accessSync(dir)) {
      fs.mkdirSync(dir);
    }
    const path: string = `${dir}/${name}`;
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, toArrayBuffer(bytes));
    } finally {
      fs.closeSync(file);
    }
    return path;
  }

  /** 通过系统分享面板发送表盘文件；thumbnail 是面板里显示的预览图（PNG，小于 32KB） */
  static async share(ctx: common.UIAbilityContext, bytes: Uint8Array, name: string,
    thumbnail?: Uint8Array): Promise<void> {
    const path: string = CwfFiles.writeCache(ctx, bytes, name);
    const data = new systemShare.SharedData({
      utd: CWF_UTD,
      uri: fileUri.getUriFromPath(path),
      title: name,
      description: tr('face_share_desc'),
      thumbnail: thumbnail
    });
    const controller = new systemShare.ShareController(data);
    await controller.show(ctx, {
      previewMode: systemShare.SharePreviewMode.DEFAULT,
      selectionMode: systemShare.SelectionMode.SINGLE
    });
  }

  /** 用文件选择器挑一个 .cwf（不加类型过滤，部分文件管理器不认识自定义后缀） */
  static async pick(ctx: common.UIAbilityContext): Promise<string> {
    const opts = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 1;
    const uris: string[] = await new picker.DocumentViewPicker(ctx).select(opts);
    return uris.length > 0 ? uris[0] : '';
  }
}
