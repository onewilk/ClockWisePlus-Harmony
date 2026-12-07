/**
 * 表盘元数据：编号与固件 clockFace 参数一一对应（1~28），名称与设备 API 文档的表盘编号表一致。
 * 预览图在 resources/rawfile/faces/NN.webp（来自 ClockWise Plus 文档站）。
 */
export const FACE_COUNT: number = 28;
export const CUSTOM_FACE_ID: number = 28;

/** 表盘选择和展示处统一显示的提示 */
export const FACE_NOTICE: string = '表盘内容来自互联网爱好者自制，仅供学习体验。';

export class FaceInfo {
  id: number;
  name: string;
  tag: string;

  constructor(id: number, name: string, tag: string) {
    this.id = id;
    this.name = name;
    this.tag = tag;
  }

  title(): string {
    return this.name;
  }

  hasPreview(): boolean {
    return true;
  }

  imagePath(): string {
    return `faces/${this.code()}.webp`;
  }

  /** 两位编号 */
  code(): string {
    return this.id < 10 ? `0${this.id}` : `${this.id}`;
  }
}

export const FACES: FaceInfo[] = [
  new FaceInfo(1, 'Super Mario', '像素'),
  new FaceInfo(2, 'Pac Man', '动画'),
  new FaceInfo(3, 'World Map', '信息'),
  new FaceInfo(4, 'Time In Words', '文字'),
  new FaceInfo(5, 'Clock Tower', '模拟'),
  new FaceInfo(6, 'Pokedex', '像素'),
  new FaceInfo(7, 'Retro Computer', '复古'),
  new FaceInfo(8, 'Snoopy', '卡通'),
  new FaceInfo(9, 'Nyan Cat', '动画'),
  new FaceInfo(10, 'Transformer', '动画'),
  new FaceInfo(11, 'Minecraft-Torch', '像素'),
  new FaceInfo(12, 'Coffee', '插画'),
  new FaceInfo(13, 'Pepsi', '品牌'),
  new FaceInfo(14, 'Pikachu', '卡通'),
  new FaceInfo(15, 'Shar Pei Dog', '卡通'),
  new FaceInfo(16, 'Girl', '插画'),
  new FaceInfo(17, 'Kirby', '卡通'),
  new FaceInfo(18, 'Labubu-Zimomo', '潮玩'),
  new FaceInfo(19, 'Hello Kitty', '卡通'),
  new FaceInfo(20, 'Twinkle Twinkle', '动画'),
  new FaceInfo(21, 'Zootopia', '卡通'),
  new FaceInfo(22, 'Minecraft-Village', '像素'),
  new FaceInfo(23, 'Codex', '极简'),
  new FaceInfo(24, 'Rainy Window', '动画'),
  new FaceInfo(25, 'GTA VI', '品牌'),
  new FaceInfo(26, 'Zelda-Sunrise', '动画'),
  new FaceInfo(27, 'Particle Time', '粒子'),
  new FaceInfo(28, 'Custom', '自定义')
];

/** 编号越界时返回 undefined，调用方自己兜底，避免直接下标访问崩溃 */
export function findFace(id: number): FaceInfo | undefined {
  for (let i = 0; i < FACES.length; i++) {
    if (FACES[i].id === id) {
      return FACES[i];
    }
  }
  return undefined;
}

export function faceTitle(id: number): string {
  const f: FaceInfo | undefined = findFace(id);
  return f === undefined ? `表盘 ${id}` : f.title();
}
