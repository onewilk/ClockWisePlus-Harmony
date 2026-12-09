import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ClockHttp, HttpResult } from './ClockHttp';
import { ClockService } from './ClockService';
import { CWF5_SIZE, toArrayBuffer } from '../model/CustomFace';
import { tr } from '../common/I18n';

/**
 * 自定义表盘（28 号）的时钟接口，见固件 API 文档第 9、11、12 节：
 *   POST   /custom-clockface/slot   上传 .cwf 原始字节，保存并切换到自定义表盘
 *   DELETE /custom-clockface/slot   清除自定义表盘，恢复默认样式
 *   GET    /custom-clockface/slot   读回时钟保存的 .cwf（v4.42 起；200 文件、204 没有保存，旧固件 404）
 * 失败时响应体是错误码（invalid_face、device_busy 等）。
 */
const TIMEOUT_MS: number = 10000;
const HTTP_TIMEOUT_CODE: number = 2300028;
/** 固件 v4.4 起有 28 号自定义表盘，v4.42 起能读回 */
export const CUSTOM_FACE_MIN_VERSION: number = 4.4;
export const SLOT_READ_MIN_VERSION: number = 4.42;

/** 版本号解析不了时按支持处理，交给时钟判断 */
export function firmwareAtLeast(version: string, min: number): boolean {
  const v: number = Number.parseFloat(version);
  return Number.isNaN(v) || v >= min - 1e-9;
}

function messages(): Record<string, string> {
  return {
    'saved': tr('slot_saved'),
    'saved_night': tr('slot_saved_night'),
    'invalid_face': tr('slot_invalid_face'),
    'invalid_face_v5': tr('slot_invalid_face_v5'),
    'incomplete_upload': tr('slot_incomplete_upload'),
    'device_busy': tr('slot_device_busy'),
    'storage_failed': tr('slot_storage_failed'),
    'selection_failed': tr('slot_selection_failed'),
    'save_busy': tr('slot_save_busy'),
    'unconfirmed': tr('slot_unconfirmed'),
    'failed': tr('slot_failed'),
    'reset_done': tr('slot_reset_done'),
    'reset_failed': tr('slot_reset_failed'),
    'read_empty': tr('slot_read_empty'),
    'read_upgrade': tr('slot_read_upgrade', String(SLOT_READ_MIN_VERSION)),
    'read_failed': tr('slot_read_failed')
  };
}

export class SlotResult {
  code: string;
  ok: boolean;

  constructor(code: string, ok: boolean) {
    this.code = code;
    this.ok = ok;
  }

  message(): string {
    const all: Record<string, string> = messages();
    const m: string | undefined = all[this.code];
    return m !== undefined ? m : (this.ok ? all['saved'] : all['failed']);
  }
}

/** 读回结果：code 为 ok（bytes 是文件）、read_empty、read_upgrade、read_failed、failed */
export class SlotRead {
  code: string;
  bytes: Uint8Array;

  constructor(code: string, bytes: Uint8Array = new Uint8Array(0)) {
    this.code = code;
    this.bytes = bytes;
  }

  ok(): boolean {
    return this.code === 'ok';
  }

  message(): string {
    return new SlotResult(this.code, this.ok()).message();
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

  /** 读回时钟保存的自定义表盘，不会切换表盘 */
  static async read(ip: string): Promise<SlotRead> {
    try {
      const r: HttpResult = await ClockHttp.request(CustomFaceService.slotUrl(ip), http.RequestMethod.GET, undefined,
        TIMEOUT_MS, undefined, true);
      if (r.code === 200 && r.data.length > 0) {
        return new SlotRead('ok', r.data);
      }
      if (r.code === 204) {
        return new SlotRead('read_empty');
      }
      if (r.code === 404 || r.code === 405) {
        return new SlotRead('read_upgrade');
      }
      return new SlotRead('read_failed');
    } catch (e) {
      return new SlotRead('failed');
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
