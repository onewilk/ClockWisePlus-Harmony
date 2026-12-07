import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ClockHttp, HttpResult } from './ClockHttp';
import { ClockService } from './ClockService';
import { CWF5_SIZE, toArrayBuffer } from '../model/CustomFace';

/**
 * 自定义表盘（28 号）的时钟接口，与时钟自带的导入页、编辑器一致：
 *   POST   /custom-clockface/slot   上传 .cwf 原始字节，保存并切换到自定义表盘
 *   DELETE /custom-clockface/slot   清除自定义表盘，恢复默认样式
 * 失败时响应体是错误码（invalid_face、device_busy 等）。
 */
const TIMEOUT_MS: number = 10000;
const HTTP_TIMEOUT_CODE: number = 2300028;

const MESSAGES: Record<string, string> = {
  'saved': '表盘已保存，时钟已切换到自定义表盘。',
  'saved_night': '表盘已保存，退出夜间大字模式后显示。',
  'invalid_face': '时钟拒绝了这个表盘文件。',
  'invalid_face_v5': '时钟拒绝了这个表盘。用了流星、水波、极光、像素爱心或自定义动画颜色时需要较新的固件，请等时钟自动更新后再试。',
  'incomplete_upload': '文件传输中断，请重试。',
  'device_busy': '时钟暂时没有足够的内存，请稍后重试。',
  'storage_failed': '时钟未能保存表盘，请重试。',
  'selection_failed': '表盘已保存，但时钟未能切换到该表盘。',
  'save_busy': '时钟正在处理另一次导入，请稍后重试。',
  'unconfirmed': '没有收到时钟的确认，请先看一下时钟上的显示再决定是否重试。',
  'failed': '连不上时钟，请确认本机和时钟在同一个 WiFi。',
  'reset_done': '已恢复默认的自定义表盘。',
  'reset_failed': '时钟未能恢复默认表盘，请重试。'
};

export class SlotResult {
  code: string;
  ok: boolean;

  constructor(code: string, ok: boolean) {
    this.code = code;
    this.ok = ok;
  }

  message(): string {
    const m: string | undefined = MESSAGES[this.code];
    return m !== undefined ? m : (this.ok ? MESSAGES['saved'] : MESSAGES['failed']);
  }
}

export class CustomFaceService {
  private static slotUrl(ip: string): string {
    return ClockService.base(ip) + '/custom-clockface/slot';
  }

  private static failure(e: BusinessError, fallback: string): SlotResult {
    return new SlotResult(e !== undefined && e.code === HTTP_TIMEOUT_CODE ? 'unconfirmed' : fallback, false);
  }

  /** 上传并应用表盘 */
  static async apply(ip: string, bytes: Uint8Array): Promise<SlotResult> {
    try {
      const body: ArrayBuffer = toArrayBuffer(bytes);
      const headers: Record<string, string> = {};
      headers['X-Clockface-Editor'] = '1';
      headers['Content-Type'] = 'application/octet-stream';
      const r: HttpResult = await ClockHttp.request(CustomFaceService.slotUrl(ip), http.RequestMethod.POST, body,
        TIMEOUT_MS, headers);
      if (!r.ok()) {
        const code: string = r.body.trim();
        if (code === 'invalid_face' && bytes.length === CWF5_SIZE) {
          return new SlotResult('invalid_face_v5', false);
        }
        return new SlotResult(code.length > 0 ? code : 'failed', false);
      }
      const deferred: boolean = CustomFaceService.header(r, 'X-Clockface-Deferred') === '1';
      return new SlotResult(deferred ? 'saved_night' : 'saved', true);
    } catch (e) {
      return CustomFaceService.failure(e as BusinessError, 'failed');
    }
  }

  /** 恢复默认的自定义表盘 */
  static async reset(ip: string): Promise<SlotResult> {
    try {
      const headers: Record<string, string> = {};
      headers['X-Clockface-Editor'] = '1';
      const r: HttpResult = await ClockHttp.request(CustomFaceService.slotUrl(ip), http.RequestMethod.DELETE, undefined,
        TIMEOUT_MS, headers);
      return r.ok() ? new SlotResult('reset_done', true) : new SlotResult('reset_failed', false);
    } catch (e) {
      return CustomFaceService.failure(e as BusinessError, 'reset_failed');
    }
  }

  private static header(r: HttpResult, name: string): string {
    const target: string = name.toLowerCase();
    const keys: string[] = Object.keys(r.header);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === target) {
        return r.header[keys[i]].trim();
      }
    }
    return '';
  }
}
