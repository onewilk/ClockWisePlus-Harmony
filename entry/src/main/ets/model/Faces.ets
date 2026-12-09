import { tr } from '../common/I18n';

/**
 * 表盘元数据：编号与固件 clockFace 参数一一对应（1~28），名称与设备 API 文档的表盘编号表一致。
 * 预览图在 resources/rawfile/faces/NN.webp（来自 ClockWise Plus 文档站）。
 */
export const FACE_COUNT: number = 28;
export const CUSTOM_FACE_ID: number = 28;

/** 表盘选择和展示处统一显示的提示 */
export function faceNotice(): string {
  return tr('face_notice');
}

export class FaceInfo {
  id: number;
  name: string;
  /** 分类标签的资源键，显示用 tagText() */
  tag: string;

  constructor(id: number, name: string, tag: string) {
    this.id = id;
    this.name = name;
    this.tag = tag;
  }

  title(): string {
    return this.name;
  }

  tagText(): string {
    return tr(this.tag);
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
  new FaceInfo(1, 'Super Mario', 'face_tag_pixel'),
  new FaceInfo(2, 'Pac Man', 'face_tag_animated'),
  new FaceInfo(3, 'World Map', 'face_tag_info'),
  new FaceInfo(4, 'Time In Words', 'face_tag_text'),
  new FaceInfo(5, 'Clock Tower', 'face_tag_analog'),
  new FaceInfo(6, 'Pokedex', 'face_tag_pixel'),
  new FaceInfo(7, 'Retro Computer', 'face_tag_retro'),
  new FaceInfo(8, 'Snoopy', 'face_tag_cartoon'),
  new FaceInfo(9, 'Nyan Cat', 'face_tag_animated'),
  new FaceInfo(10, 'Transformer', 'face_tag_animated'),
  new FaceInfo(11, 'Minecraft-Torch', 'face_tag_pixel'),
  new FaceInfo(12, 'Coffee', 'face_tag_illustration'),
  new FaceInfo(13, 'Pepsi', 'face_tag_brand'),
  new FaceInfo(14, 'Pikachu', 'face_tag_cartoon'),
  new FaceInfo(15, 'Shar Pei Dog', 'face_tag_cartoon'),
  new FaceInfo(16, 'Girl', 'face_tag_illustration'),
  new FaceInfo(17, 'Kirby', 'face_tag_cartoon'),
  new FaceInfo(18, 'Labubu-Zimomo', 'face_tag_toy'),
  new FaceInfo(19, 'Hello Kitty', 'face_tag_cartoon'),
  new FaceInfo(20, 'Twinkle Twinkle', 'face_tag_animated'),
  new FaceInfo(21, 'Zootopia', 'face_tag_cartoon'),
  new FaceInfo(22, 'Minecraft-Village', 'face_tag_pixel'),
  new FaceInfo(23, 'Codex', 'face_tag_minimal'),
  new FaceInfo(24, 'Rainy Window', 'face_tag_animated'),
  new FaceInfo(25, 'GTA VI', 'face_tag_brand'),
  new FaceInfo(26, 'Zelda-Sunrise', 'face_tag_animated'),
  new FaceInfo(27, 'Particle Time', 'face_tag_particles'),
  new FaceInfo(28, 'Custom', 'common_custom')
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
  return f === undefined ? tr('face_number_title', String(id)) : f.title();
}
