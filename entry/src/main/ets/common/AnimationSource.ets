import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { dataSharePredicates } from '@kit.ArkData';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { normalizeDelay } from '../model/DisplayFrame';
import { loadPhoto, PhotoSource } from './CwfPainter';

/** 动图（GIF、动态 WebP） */
export const KIND_ANIMATED: number = 0;
export const KIND_VIDEO: number = 1;
/** 动态照片（Live Photo）：取出里面的视频按视频处理 */
export const KIND_MOVING: number = 2;
/** 普通照片：只有一帧 */
export const KIND_STILL: number = 3;

/** 中间帧的短边：比 64 大，改裁切、放大时不用重新解码 */
const INTER_SHORT: number = 192;
/** 中间帧的长边上限（很宽的画面） */
const INTER_LONG: number = 576;
/** 动图最多取这么多帧，多了按间隔抽 */
export const MAX_FRAMES: number = 240;
/** 视频每次最多截取这么长 */
export const MAX_CLIP_MS: number = 10000;
/** 视频抽帧的帧率：比时钟实际能推的（每秒 6～11 帧）略高，播放时按时间跳帧 */
export const VIDEO_FPS: number = 10;

/**
 * 解码好的素材：一组中间帧（短边 192 像素左右的 PixelMap）和每帧停留的毫秒数。
 * 之后的裁切、缩到 64×64、颜色精简都基于这些帧（见 AnimationProcessor），不用重新解码。
 */
export class AnimSource {
  kind: number = KIND_ANIMATED;
  frames: image.PixelMap[] = [];
  delays: number[] = [];
  width: number = 0;
  height: number = 0;
  /** 视频、动态照片：整段时长（毫秒），以及这次截取的起点 */
  durationMs: number = 0;
  clipStart: number = 0;
  /** 视频文件（动态照片是导出到缓存的视频），重新截取时用 */
  videoPath: string = '';
  name: string = '';

  totalMs(): number {
    let t: number = 0;
    for (let i = 0; i < this.delays.length; i++) {
      t += this.delays[i];
    }
    return t;
  }

  release(): void {
    for (let i = 0; i < this.frames.length; i++) {
      this.frames[i].release();
    }
    this.frames = [];
    this.delays = [];
  }
}

/** 选中的文件是什么：相册里的按媒体库记录判断（动态照片只能这样认出来），文件按扩展名 */
export class PickedMedia {
  uri: string;
  kind: number;
  name: string;

  constructor(uri: string, kind: number, name: string) {
    this.uri = uri;
    this.kind = kind;
    this.name = name;
  }
}

const VIDEO_EXT: string[] = ['mp4', 'mov', 'm4v', '3gp', 'mkv', 'webm', 'ts'];

function extOf(uri: string): string {
  const clean: string = uri.split('?')[0];
  const at: number = clean.lastIndexOf('.');
  return at >= 0 ? clean.substring(at + 1).toLowerCase() : '';
}

function nameOf(uri: string): string {
  return decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1));
}

/** 文件选择器选来的：按扩展名分视频和图片 */
export function classifyFile(uri: string): PickedMedia {
  return new PickedMedia(uri, VIDEO_EXT.indexOf(extOf(uri)) >= 0 ? KIND_VIDEO : KIND_ANIMATED, nameOf(uri));
}

/**
 * 相册选择器选来的：查媒体库记录（选择器给的 URI 有临时授权，不需要相册权限），
 * 分出视频、动态照片和图片。查不到时按扩展名猜。
 */
export async function classifyPhoto(ctx: common.Context, uri: string): Promise<PickedMedia> {
  const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(ctx);
  try {
    const predicates = new dataSharePredicates.DataSharePredicates();
    predicates.equalTo(photoAccessHelper.PhotoKeys.URI, uri);
    const result = await helper.getAssets({
      fetchColumns: [photoAccessHelper.PhotoKeys.PHOTO_SUBTYPE],
      predicates: predicates
    });
    try {
      const asset: photoAccessHelper.PhotoAsset = await result.getFirstObject();
      const name: string = asset.displayName.length > 0 ? asset.displayName : nameOf(uri);
      if (asset.photoType === photoAccessHelper.PhotoType.VIDEO) {
        return new PickedMedia(uri, KIND_VIDEO, name);
      }
      const subtype = asset.get(photoAccessHelper.PhotoKeys.PHOTO_SUBTYPE);
      if (Number(subtype) === photoAccessHelper.PhotoSubtype.MOVING_PHOTO) {
        return new PickedMedia(uri, KIND_MOVING, name);
      }
      return new PickedMedia(uri, KIND_ANIMATED, name);
    } finally {
      result.close();
    }
  } catch (e) {
    return classifyFile(uri);
  } finally {
    helper.release();
  }
}

/**
 * 帧转成画布能画的格式：手机拍的视频、动态照片常是 HEVC HDR，取出的帧是 HDR 或 10 位 / YUV 格式，
 * 直接 drawImage 什么都画不出来（日志报 The width and height exceed the limit size），先转 SDR、再转 RGBA_8888。
 * log 为 true 时把转换前后的尺寸和格式写进日志（排查用）。
 */
async function normalizeFrame(pm: image.PixelMap, log: boolean): Promise<void> {
  const before: image.ImageInfo = await pm.getImageInfo();
  if (before.isHdr) {
    try {
      await pm.toSdr();
    } catch (e) {
      hilog.warn(0x0001, 'ClockAnim', 'toSdr failed: %{public}s', JSON.stringify(e));
    }
  }
  const mid: image.ImageInfo = await pm.getImageInfo();
  if (mid.pixelFormat !== image.PixelMapFormat.RGBA_8888 && mid.pixelFormat !== image.PixelMapFormat.BGRA_8888) {
    try {
      await pm.convertPixelFormat(image.PixelMapFormat.RGBA_8888);
    } catch (e) {
      hilog.warn(0x0001, 'ClockAnim', 'convertPixelFormat failed: %{public}s', JSON.stringify(e));
    }
  }
  if (log) {
    const after: image.ImageInfo = await pm.getImageInfo();
    hilog.info(0x0001, 'ClockAnim', 'frame %{public}dx%{public}d fmt %{public}d hdr %{public}s -> %{public}dx%{public}d fmt %{public}d',
      before.size.width, before.size.height, before.pixelFormat, String(before.isHdr),
      after.size.width, after.size.height, after.pixelFormat);
  }
}

function interSize(w: number, h: number): image.Size {
  const k: number = Math.min(1, INTER_SHORT / Math.max(1, Math.min(w, h)), INTER_LONG / Math.max(1, Math.max(w, h)));
  return { width: Math.max(1, Math.round(w * k)), height: Math.max(1, Math.round(h * k)) };
}

/** GIF、动态 WebP：解出每一帧和停留时间；只有一帧时当普通照片（按 EXIF 摆正） */
export async function loadImageAnimation(uri: string): Promise<AnimSource> {
  const out = new AnimSource();
  out.name = nameOf(uri);
  const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
  let still: boolean = false;
  try {
    const src: image.ImageSource = image.createImageSource(file.fd);
    try {
      let count: number = 1;
      try {
        count = await src.getFrameCount();
      } catch (e) {
        count = 1;
      }
      if (count <= 1) {
        still = true;
      } else {
        const info: image.ImageInfo = await src.getImageInfo();
        const size: image.Size = interSize(info.size.width, info.size.height);
        let delays: number[] = [];
        try {
          delays = await src.getDelayTimeList();
        } catch (e) {
          delays = [];
        }
        if (count <= MAX_FRAMES) {
          out.frames = await src.createPixelMapList({ desiredSize: size });
          for (let i = 0; i < out.frames.length; i++) {
            await normalizeFrame(out.frames[i], i === 0);
          }
          for (let i = 0; i < out.frames.length; i++) {
            out.delays.push(normalizeDelay(i < delays.length ? delays[i] : 100));
          }
        } else {
          // 帧太多：均匀抽 MAX_FRAMES 帧，每帧的停留时间把跳过的那些加进来
          const step: number = count / MAX_FRAMES;
          for (let k = 0; k < MAX_FRAMES; k++) {
            const from: number = Math.floor(k * step);
            const to: number = Math.floor((k + 1) * step);
            const pm: image.PixelMap = await src.createPixelMap({ index: from, desiredSize: size });
            await normalizeFrame(pm, k === 0);
            out.frames.push(pm);
            let ms: number = 0;
            for (let i = from; i < to; i++) {
              ms += normalizeDelay(i < delays.length ? delays[i] : 100);
            }
            out.delays.push(ms);
          }
        }
        out.width = size.width;
        out.height = size.height;
        if (out.frames.length > 0) {
          const first: image.ImageInfo = await out.frames[0].getImageInfo();
          out.width = first.size.width;
          out.height = first.size.height;
        }
      }
    } finally {
      src.release();
    }
  } finally {
    await fs.close(file);
  }
  if (still) {
    const p: PhotoSource = await loadPhoto(uri);
    await normalizeFrame(p.pixelMap, true);
    out.kind = KIND_STILL;
    out.frames = [p.pixelMap];
    out.delays = [1000];
    out.width = p.width;
    out.height = p.height;
  }
  return out;
}

/** 视频信息：时长和摆正后的宽高 */
export class VideoInfo {
  durationMs: number = 0;
  width: number = 0;
  height: number = 0;
  rotation: number = 0;
}

export async function probeVideo(path: string): Promise<VideoInfo> {
  const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
  const ex: media.AVMetadataExtractor = await media.createAVMetadataExtractor();
  try {
    ex.fdSrc = { fd: file.fd };
    const m: media.AVMetadata = await ex.fetchMetadata();
    const v = new VideoInfo();
    v.durationMs = Number.parseInt(m.duration ?? '0') || 0;
    v.rotation = Number.parseInt(m.videoOrientation ?? '0') || 0;
    const w: number = Number.parseInt(m.videoWidth ?? '0') || 0;
    const h: number = Number.parseInt(m.videoHeight ?? '0') || 0;
    const turned: boolean = v.rotation === 90 || v.rotation === 270;
    v.width = turned ? h : w;
    v.height = turned ? w : h;
    hilog.info(0x0001, 'ClockAnim', 'video %{public}dms %{public}dx%{public}d rot %{public}d', v.durationMs, w, h, v.rotation);
    return v;
  } finally {
    await ex.release();
    fs.closeSync(file);
  }
}

/**
 * 从视频里按时间点取帧：从 startMs 起取 lengthMs（最长 10 秒），每秒 VIDEO_FPS 帧，取的时候直接缩小。
 * onProgress(已取, 总数) 用来显示进度；shouldStop 返回 true 时提前结束（用户换了素材）。
 */
export async function loadVideoFrames(path: string, info: VideoInfo, startMs: number, lengthMs: number,
  onProgress: (done: number, total: number) => void, shouldStop: () => boolean): Promise<AnimSource> {
  const out = new AnimSource();
  out.kind = KIND_VIDEO;
  out.videoPath = path;
  out.durationMs = info.durationMs;
  const start: number = Math.max(0, Math.min(startMs, Math.max(0, info.durationMs - 100)));
  const length: number = Math.max(100, Math.min(lengthMs, MAX_CLIP_MS, info.durationMs - start));
  out.clipStart = start;
  const step: number = 1000 / VIDEO_FPS;
  const total: number = Math.max(1, Math.floor(length / step));
  const size: image.Size = interSize(info.width > 0 ? info.width : 192, info.height > 0 ? info.height : 192);
  const portrait: boolean = size.height > size.width;
  const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
  const gen: media.AVImageGenerator = await media.createAVImageGenerator();
  try {
    gen.fdSrc = { fd: file.fd };
    for (let i = 0; i < total; i++) {
      if (shouldStop()) {
        break;
      }
      const t: number = start + i * step;
      let pm: image.PixelMap = await gen.fetchFrameByTime(Math.round(t * 1000), media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST,
        { width: size.width, height: size.height });
      // 有的机型取出来的帧没按视频方向转过来：方向和预期不一致就补转
      const got: image.ImageInfo = await pm.getImageInfo();
      if (info.rotation !== 0 && (got.size.height > got.size.width) !== portrait) {
        await pm.rotate(info.rotation);
      }
      await normalizeFrame(pm, i === 0);
      out.frames.push(pm);
      out.delays.push(step);
      onProgress(i + 1, total);
    }
    if (out.frames.length > 0) {
      const first: image.ImageInfo = await out.frames[0].getImageInfo();
      out.width = first.size.width;
      out.height = first.size.height;
    }
  } finally {
    await gen.release();
    fs.closeSync(file);
  }
  return out;
}

/**
 * 等待中的动态照片请求。系统回调 onDataPrepared 时不绑定 this（在里面用 this 会崩溃），
 * 所以结果通过这个模块级变量交回；同一时间只有一个请求。
 */
let movingReady: ((m: photoAccessHelper.MovingPhoto | undefined) => void) | null = null;

class MovingPhotoReady implements photoAccessHelper.MediaAssetDataHandler<photoAccessHelper.MovingPhoto> {
  onDataPrepared(data: photoAccessHelper.MovingPhoto): void {
    const done = movingReady;
    movingReady = null;
    if (done !== null) {
      done(data);
    }
  }
}

/** 动态照片：把里面的视频导出到缓存目录，返回路径（之后按视频处理） */
export async function exportMovingVideo(ctx: common.Context, uri: string): Promise<string> {
  const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(ctx);
  try {
    const predicates = new dataSharePredicates.DataSharePredicates();
    predicates.equalTo(photoAccessHelper.PhotoKeys.URI, uri);
    const result = await helper.getAssets({ fetchColumns: [], predicates: predicates });
    let asset: photoAccessHelper.PhotoAsset;
    try {
      asset = await result.getFirstObject();
    } finally {
      result.close();
    }
    const moving: photoAccessHelper.MovingPhoto | undefined =
      await new Promise<photoAccessHelper.MovingPhoto | undefined>((resolve: (m: photoAccessHelper.MovingPhoto | undefined) => void,
        reject: (e: Error) => void) => {
        movingReady = resolve;
        // 系统一直不回调时按失败处理，页面不会一直转圈
        setTimeout(() => {
          if (movingReady === resolve) {
            movingReady = null;
            reject(new Error('moving photo timeout'));
          }
        }, 20000);
        photoAccessHelper.MediaAssetManager.requestMovingPhoto(ctx, asset, {
          deliveryMode: photoAccessHelper.DeliveryMode.HIGH_QUALITY_MODE
        }, new MovingPhotoReady()).catch((e: Error) => {
          movingReady = null;
          reject(e);
        });
      });
    if (moving === undefined) {
      throw new Error('moving photo unavailable');
    }
    const path: string = `${ctx.cacheDir}/moving_${Date.now()}.mp4`;
    await moving.requestContent(photoAccessHelper.ResourceType.VIDEO_RESOURCE, fileUri.getUriFromPath(path));
    return path;
  } finally {
    helper.release();
  }
}

/** 删掉以前导出的动态照片视频 */
export function cleanMovingCache(ctx: common.Context): void {
  try {
    const names: string[] = fs.listFileSync(ctx.cacheDir);
    for (let i = 0; i < names.length; i++) {
      if (names[i].startsWith('moving_') && names[i].endsWith('.mp4')) {
        fs.unlinkSync(`${ctx.cacheDir}/${names[i]}`);
      }
    }
  } catch (e) {
    // 忽略
  }
}
