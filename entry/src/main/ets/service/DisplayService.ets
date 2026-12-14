import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ClockHttp, HttpResult } from './ClockHttp';
import { ClockService } from './ClockService';
import { FRAME_BYTES, packFrame } from '../model/DisplayFrame';

/**
 * 外部显示（固件 v4.5 起，API 文档第 3.5 节）：
 *   PUT    /display/frame      请求体是 64×64 RGB565，从左上角逐行排列，每像素一个小端 uint16，共 8192 字节；
 *                              收到完整帧就进入外部显示
 *   POST   /display/heartbeat  空请求，为当前画面续期
 *   DELETE /display/frame      退出外部显示，恢复表盘
 * 每次收到有效帧或心跳，从收到时起续 120 秒；过期后自动恢复表盘，之后心跳返回 409，要重新推一帧。
 * 画面只在时钟内存里，不写闪存。夜间熄屏和大字时钟优先，期间照样收帧，退出夜间后显示仍有效的最新帧。
 * 可选请求头 X-Display-Clock: x,y,font,layout,backing,color,backingColor（十进制，取值同 .cwf），
 * 省略或为 off 时不叠时间。
 */
export const DISPLAY_MIN_VERSION: number = 4.5;
export const DISPLAY_FRAME_BYTES: number = FRAME_BYTES;
export const DISPLAY_LEASE_MS: number = 120000;
const TIMEOUT_MS: number = 5000;

export class DisplayResult {
  /** HTTP 状态码；连不上、超时为 0 */
  code: number = 0;
  /** 失败时响应体里的错误码，或异常信息 */
  error: string = '';
  /** 这次请求用了多少毫秒 */
  ms: number = 0;

  ok(): boolean {
    return this.code >= 200 && this.code < 300;
  }
}

export class DisplayService {
  static frameUrl(ip: string): string {
    return ClockService.base(ip) + '/display/frame';
  }

  static heartbeatUrl(ip: string): string {
    return ClockService.base(ip) + '/display/heartbeat';
  }

  /** 把 RGB565 像素数组按小端打包成请求体 */
  static pack(pixels: Uint16Array): ArrayBuffer {
    return packFrame(pixels);
  }

  /**
   * 推一帧并续期。
   * @param clock X-Display-Clock 的值；空串不叠时间
   */
  static async putFrame(ip: string, frame: ArrayBuffer, clock: string = '', timeout: number = TIMEOUT_MS):
    Promise<DisplayResult> {
    const headers: Record<string, string> = { 'Content-Type': 'application/octet-stream' };
    if (clock.length > 0) {
      headers['X-Display-Clock'] = clock;
    }
    return DisplayService.send(DisplayService.frameUrl(ip), http.RequestMethod.PUT, frame, timeout, headers);
  }

  static async heartbeat(ip: string, timeout: number = TIMEOUT_MS): Promise<DisplayResult> {
    // 空请求：不能传空字符串当请求体，网络库会报 401 参数错误
    return DisplayService.send(DisplayService.heartbeatUrl(ip), http.RequestMethod.POST, undefined, timeout, {});
  }

  /** 退出外部显示，恢复表盘 */
  static async stop(ip: string, timeout: number = TIMEOUT_MS): Promise<DisplayResult> {
    return DisplayService.send(DisplayService.frameUrl(ip), http.RequestMethod.DELETE, undefined, timeout, {});
  }

  private static async send(url: string, method: http.RequestMethod, body: string | ArrayBuffer | undefined,
    timeout: number, headers: Record<string, string>): Promise<DisplayResult> {
    const out: DisplayResult = new DisplayResult();
    const t0: number = Date.now();
    try {
      const r: HttpResult = await ClockHttp.request(url, method, body, timeout, headers, true);
      out.code = r.code;
      out.error = r.ok() ? '' : r.body.trim();
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      out.code = 0;
      out.error = `${err.code} ${err.message}`;
    }
    out.ms = Date.now() - t0;
    return out;
  }
}
