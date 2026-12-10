/** 页面之间传递的参数 */
/** 设置页的标签（表盘在最前） */
export const TAB_FACES: number = 0;
export const TAB_CONFIG: number = 1;
export const TAB_MAINTAIN: number = 2;

export class IpParam {
  ip: string = '';
  /** 设置页打开时显示哪个标签：0 表盘 1 配置 2 维护 */
  tab: number = 0;

  constructor(ip: string, tab: number = 0) {
    this.ip = ip;
    this.tab = tab;
  }
}

/** 打开时钟自带网页的参数 */
export class WebParam {
  url: string = '';
  title: string = '';
  /** 加载失败时的说明；为空时按时钟网页提示（检查是否同一 WiFi） */
  failHint: string = '';

  constructor(url: string, title: string, failHint: string = '') {
    this.url = url;
    this.title = title;
    this.failHint = failHint;
  }
}

/** 表盘编辑器 / 自定义表盘页的参数。file 为沙箱里的 .cwf（编辑导入的表盘、或从其他应用收到的文件） */
export class FaceFileParam {
  ip: string = '';
  file: string = '';
  /** 编辑「我的表盘」里的表盘时为它的 id，保存时覆盖原表盘；新表盘为空 */
  faceId: string = '';
  /** 打开编辑器后直接进手绘 */
  paint: boolean = false;
  /** 手绘用：原图（.cwf），橡皮擦回它、「还原」恢复成它；空白画布为空 */
  base: string = '';

  constructor(ip: string, file: string, faceId: string = '', paint: boolean = false) {
    this.ip = ip;
    this.file = file;
    this.faceId = faceId;
    this.paint = paint;
  }
}
