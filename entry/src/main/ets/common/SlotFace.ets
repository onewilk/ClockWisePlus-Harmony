import { image } from '@kit.ImageKit';
import { CustomFaceService, SlotRead, SLOT_READ_MIN_VERSION, firmwareAtLeast } from '../service/CustomFaceService';
import { DecodedFace, decodeFace } from '../model/CustomFace';
import { facePixelMap } from './CwfPainter';

/**
 * 时钟 28 号槽位里保存的表盘。每次进页面现读（固件 v4.42 起的 GET /custom-clockface/slot），
 * 不在本机缓存，所以和时钟上的一致（表盘也可能在时钟网页、小程序里被改过）。
 */
export class SlotFace {
  /** ok、read_empty（没有保存）、read_upgrade（固件太旧）、read_failed、failed（连不上）、invalid（文件不对） */
  code: string;
  decoded: DecodedFace | null = null;
  /** 第一帧缩略图，用完要 release() */
  pixelMap: image.PixelMap | null = null;
  /** invalid 时的原因 */
  private reason: string = '';

  constructor(code: string) {
    this.code = code;
  }

  /** 刚应用到时钟的表盘：不用再读一次 */
  static fromDecoded(decoded: DecodedFace): SlotFace {
    const s = new SlotFace('ok');
    s.decoded = decoded;
    try {
      s.pixelMap = facePixelMap(decoded.design);
    } catch (e) {
      s.pixelMap = null;
    }
    return s;
  }

  ok(): boolean {
    return this.code === 'ok' && this.decoded !== null;
  }

  message(): string {
    if (this.code === 'invalid') {
      return this.reason;
    }
    return new SlotRead(this.code).message();
  }

  release(): void {
    if (this.pixelMap !== null) {
      this.pixelMap.release();
      this.pixelMap = null;
    }
  }

  /** 固件低于 v4.42 时不发请求，直接按需要升级处理 */
  static async read(ip: string, version: string): Promise<SlotFace> {
    if (!firmwareAtLeast(version, SLOT_READ_MIN_VERSION)) {
      return new SlotFace('read_upgrade');
    }
    const r: SlotRead = await CustomFaceService.read(ip);
    if (!r.ok()) {
      return new SlotFace(r.code);
    }
    try {
      return SlotFace.fromDecoded(decodeFace(r.bytes));
    } catch (e) {
      const s = new SlotFace('invalid');
      s.reason = (e as Error).message;
      return s;
    }
  }
}
