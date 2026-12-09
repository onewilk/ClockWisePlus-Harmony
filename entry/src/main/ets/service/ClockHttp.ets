import { http } from '@kit.NetworkKit';

export class HttpResult {
  code: number = 0;
  header: Record<string, string> = {};
  body: string = '';
  /** 按二进制请求时的响应体 */
  data: Uint8Array = new Uint8Array(0);

  ok(): boolean {
    return this.code >= 200 && this.code < 300;
  }
}

/**
 * 极简 HTTP 封装。
 * 关键点：设备的 /get、/read 返回 204 且数据在响应头，所以这里必须保留 header。
 * 网络错误（超时、连接被拒、设备重启断开）会以异常抛出，由调用方决定怎么提示。
 */
export class ClockHttp {
  private static normalize(h: Object | undefined): Record<string, string> {
    const out: Record<string, string> = {};
    if (h === undefined || h === null) {
      return out;
    }
    const src = h as Record<string, string>;
    const keys: string[] = Object.keys(src);
    for (let i = 0; i < keys.length; i++) {
      const v = src[keys[i]];
      out[keys[i]] = v === undefined || v === null ? '' : String(v);
    }
    return out;
  }

  /**
   * @param body 字符串按表单提交；ArrayBuffer 按二进制（application/octet-stream）提交；undefined 不带请求体
   * @param extraHeaders 额外的请求头
   * @param binary 响应体按二进制读（放在 data 里，body 里是按 ASCII 转的文字，用来看错误码）
   */
  static async request(url: string, method: http.RequestMethod, body: string | ArrayBuffer | undefined,
    timeout: number, extraHeaders?: Record<string, string>, binary: boolean = false): Promise<HttpResult> {
    const req = http.createHttp();
    try {
      const headers: Record<string, string> = {};
      headers['Accept'] = '*/*';
      if (extraHeaders !== undefined) {
        const keys: string[] = Object.keys(extraHeaders);
        for (let i = 0; i < keys.length; i++) {
          headers[keys[i]] = extraHeaders[keys[i]];
        }
      }
      const opts: http.HttpRequestOptions = {
        method: method,
        connectTimeout: timeout,
        readTimeout: timeout,
        expectDataType: binary ? http.HttpDataType.ARRAY_BUFFER : http.HttpDataType.STRING,
        usingCache: false,
        header: headers
      };
      if (body !== undefined) {
        // GET 不带请求体：GET 的 extraData 会被拼到 URL 上
        if (headers['Content-Type'] === undefined) {
          headers['Content-Type'] = typeof body === 'string' ? 'application/x-www-form-urlencoded' :
            'application/octet-stream';
        }
        opts.extraData = body;
      }
      const resp = await req.request(url, opts);
      const r = new HttpResult();
      r.code = resp.responseCode;
      r.header = ClockHttp.normalize(resp.header);
      if (typeof resp.result === 'string') {
        r.body = resp.result as string;
      } else if (binary && resp.result instanceof ArrayBuffer) {
        r.data = new Uint8Array((resp.result as ArrayBuffer).slice(0));
        // 错误时响应体是很短的纯文本错误码
        if (!r.ok() && r.data.length <= 64) {
          let text: string = '';
          for (let i = 0; i < r.data.length; i++) {
            text += String.fromCharCode(r.data[i]);
          }
          r.body = text;
        }
      }
      return r;
    } finally {
      req.destroy();
    }
  }

  static async get(url: string, timeout: number = 4000): Promise<HttpResult> {
    return ClockHttp.request(url, http.RequestMethod.GET, undefined, timeout);
  }

  static async postForm(url: string, form: string, timeout: number = 5000): Promise<HttpResult> {
    return ClockHttp.request(url, http.RequestMethod.POST, form, timeout);
  }
}
