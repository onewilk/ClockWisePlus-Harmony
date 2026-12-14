import { bundleManager, common, scriptManager, wantConstant } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import BuildProfile from 'BuildProfile';
import { initI18n } from '../../../src/main/ets/common/I18n';
import { ClockService } from '../../../src/main/ets/service/ClockService';
import {
  CustomFaceService, SlotRead, SlotResult, CUSTOM_FACE_MIN_VERSION, SLOT_READ_MIN_VERSION, firmwareAtLeast
} from '../../../src/main/ets/service/CustomFaceService';
import { DeviceStore, SavedDevice } from '../../../src/main/ets/service/DeviceStore';
import { DiscoveredDevice, DiscoveryService } from '../../../src/main/ets/service/DiscoveryService';
import { FaceLibrary, LibraryFace } from '../../../src/main/ets/service/FaceLibrary';
import { ClockConfig, SetField } from '../../../src/main/ets/model/ClockConfig';
import {
  DecodedFace, FaceBackground, FaceDesign, backgroundFrame, decodeFace, encodeFace, layoutTime, renderTimeOver
} from '../../../src/main/ets/model/CustomFace';
import { clockHeader, packFrame } from '../../../src/main/ets/model/DisplayFrame';
import { DISPLAY_MIN_VERSION, DisplayResult, DisplayService } from '../../../src/main/ets/service/DisplayService';
import { PixelCanvas } from '../../../src/main/ets/model/PixelArt';
import { FaceBuilder } from './FaceBuilder';
import { CUSTOM_FACE_ID, FACES, FaceInfo, faceTitle } from '../../../src/main/ets/model/Faces';
import {
  EFFECT_NAMES_ZH, FONT_NAMES_ZH, FaceList, PIXEL_GRID_SIZES, ZoneSetting, applyStyle, brightnessFromPercent, describeStyle,
  describeZone, hexColor, matchBuiltInFace, namedColors, norm, parseColor, parseFaceList, parseOnOff, parsePercent, parseTime,
  parseTimezone, percentFromBrightness, timeArea, two
} from './SkillArgs';

/**
 * Skill 版本，和 App 版本一致；SKILL.md 的 compatibility 写明需要的最低 App 版本。
 * Skill 脚本随 App 安装，平台上的 SKILL.md 可能比手机上的 App 新：已有方法的参数只能往后加、不能改含义，
 * 每次返回都带 appVersion，Agent 据此判断手机上的 App 是否太旧。
 */
const SKILL_VERSION: string = '1.3.0';
/** 1.0.x 的 App 就有的能力（参数和含义保持不变） */
const ABILITIES_1_0: string[] = ['listClocks', 'getClockStatus', 'setBrightness', 'setNightPolicy', 'listFaces', 'switchFace',
  'setAutoChange'];
/** 1.1.0 新增的能力 */
const ABILITIES_1_1: string[] = ['getAppInfo', 'findClocks', 'addClock', 'renameClock', 'removeClock', 'setBrightnessMode',
  'setNightStyle', 'readLightSensor', 'setTimeFormat', 'setTimezone', 'setRotation', 'setAdvanced', 'setFaceRotation',
  'readCustomFace', 'styleCustomFace', 'resetCustomFace', 'renameMyFace', 'deleteMyFace', 'restartClock', 'eraseClockWifi'];
/** 1.2.0 新增的能力：用 Agent 或 AI 给的背景生成自定义表盘 */
const ABILITIES_1_2: string[] = ['getFaceOptions', 'createCustomFace', 'exportMyFace'];
/** 1.3.0 新增的能力：在时钟上临时显示（固件 v4.5 外部显示，约 2 分钟后自动恢复原表盘） */
const ABILITIES_1_3: string[] = ['showOnClock', 'stopShowOnClock'];
/** 临时显示多久后时钟自动恢复原表盘（固件规定，Skill 不能续期） */
const SHOW_SECONDS: number = 120;
/** body 返回的 data 里用这个键带要授权给 Agent 读取的文件 URI，run() 取出来放进 ExecuteResult.uris */
const URIS_KEY: string = '__uris';
const DEFAULT_FACE_NAME: string = 'AI 表盘';
/** 生成新表盘替换时钟里的表盘前，原表盘没收藏过时自动收进「我的表盘」用的名字 */
const REPLACED_NAME: string = '替换前的表盘';

function appVersion(): string {
  try {
    return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
  } catch (e) {
    return '';
  }
}

const NIGHT_MODES: Record<string, number> = {
  'none': 0, '不处理': 0, '无': 0, 'screen_off': 1, '关屏': 1, '关闭显示': 1, 'big_clock': 2, '超大时钟': 2, '大字': 2
};
const NIGHT_MODE_TEXT: string[] = ['不处理', '关闭显示', '超大时钟'];
const BRIGHT_METHODS: Record<string, number> = {
  'auto': 0, '自动': 0, '环境光': 0, 'schedule': 1, '按时段': 1, '定时': 1, 'fixed': 2, '固定': 2
};
const BRIGHT_METHOD_TEXT: string[] = ['环境光自动调节', '按时段调节', '固定亮度'];
const AUTO_CHANGE: Record<string, number> = {
  'off': 0, '关闭': 0, '关': 0, 'order': 1, '顺序': 1, '按顺序': 1, 'random': 2, '随机': 2
};
const AUTO_CHANGE_TEXT: string[] = ['关闭', '按顺序', '随机'];
const LED_ORDERS: string[] = ['RGB', 'RBG', 'GBR'];
const NTP_PRESETS: Record<string, string> = {
  '阿里云': 'ntp2.aliyun.com', 'aliyun': 'ntp2.aliyun.com', '腾讯': 'time1.cloud.tencent.com',
  '腾讯云': 'time1.cloud.tencent.com', 'tencent': 'time1.cloud.tencent.com', '微软': 'time.windows.com',
  'microsoft': 'time.windows.com', 'windows': 'time.windows.com'
};
/** 轮换范围至少保留几个表盘（与 App 一致） */
const MIN_ROTATION: number = 2;
const MAX_CLOCK_NAME: number = 20;
/** 恢复默认前自动收进「我的表盘」时用的名字 */
const BACKUP_NAME: string = '恢复默认前的表盘';
const CLOCK_FACE_NAME: string = '时钟里的表盘';

/** 解析好的背景：canvas 是像素文本、图片、纯色、渐变画出来的；fromFace 表示沿用了我的表盘或时钟里的表盘（带时间样式） */
class BuiltFace {
  design: FaceDesign;
  canvas: PixelCanvas | null;
  fromFace: boolean;

  constructor(design: FaceDesign, canvas: PixelCanvas | null, fromFace: boolean) {
    this.design = design;
    this.canvas = canvas;
    this.fromFace = fromFace;
  }
}

/** 找到的时钟和它当前的配置 */
class Target {
  dev: SavedDevice;
  cfg: ClockConfig;

  constructor(dev: SavedDevice, cfg: ClockConfig) {
    this.dev = dev;
    this.cfg = cfg;
  }
}

/** 解析失败时带着要回给小艺的错误 */
class Failure extends Error {
  errCode: string;
  suggestion: string;

  constructor(errCode: string, errMsg: string, suggestion: string) {
    super(errMsg);
    this.errCode = errCode;
    this.suggestion = suggestion;
  }
}

function clockTitle(d: SavedDevice): string {
  if (d.name.length > 0) {
    return d.name;
  }
  return d.chipId.length > 0 ? '时钟 ' + d.chipId : d.ip;
}

function arg(argv: string[], i: number): string {
  return i < argv.length && argv[i] !== undefined && argv[i] !== null ? String(argv[i]).trim() : '';
}

function invalid(msg: string, suggestion: string): Failure {
  return new Failure('ERR_INVALID_PARAMS', msg, suggestion);
}

/** 不可逆或影响较大的操作：用户明确同意后 Agent 才传 yes */
function requireConfirm(value: string, what: string): void {
  if (['yes', '确认', '是'].indexOf(value.trim().toLowerCase()) < 0) {
    throw new Failure('ERR_NEED_CONFIRM', `${what} needs confirm=yes`, `${what}，确定要继续吗？`);
  }
}

function nightPeriod(c: ClockConfig): string {
  return `${two(c.nightStarth)}:${two(c.nightStartm)}-${two(c.nightEndh)}:${two(c.nightEndm)}`;
}

function intervalText(c: ClockConfig): string {
  return c.autoInterval === 0 ? '每天 0 点' : `每 ${c.autoInterval} 分钟`;
}

function runtimeText(c: ClockConfig): string {
  const parts: string[] = [];
  if (c.totalYear > 0) {
    parts.push(`${c.totalYear} 年`);
  }
  if (c.totalMonth > 0) {
    parts.push(`${c.totalMonth} 个月`);
  }
  parts.push(`${c.totalDay} 天`);
  return parts.join(' ');
}

function rotationNames(c: ClockConfig): string[] {
  return c.enabledFaces().map((id: number): string => faceTitle(id));
}

/**
 * 「像素时钟」开放给小艺的 Skill 入口。每个 public 方法对应 SKILL.md 里的一项能力，
 * 参数按 arg1、arg2… 的顺序传入，都是字符串；不需要的参数传空字符串。最后一个参数一般是时钟（空=默认那台）。
 * 结果按 SKILL.md 的返回值契约，用 completeArkTSScriptInApp 回传。
 */
export default class ClockSkill {
  // ======== App ========

  /** 手机上「像素时钟」App 和 Skill 的版本，以及这个版本支持的能力 */
  public async getAppInfo(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'getAppInfo', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const data: Record<string, Object> = {
        'appVersion': appVersion(),
        'skillVersion': SKILL_VERSION,
        'abilities': ABILITIES_1_0.concat(ABILITIES_1_1, ABILITIES_1_2, ABILITIES_1_3),
        'customFaceFirmware': `v${CUSTOM_FACE_MIN_VERSION} 起`,
        'readFaceFirmware': `v${SLOT_READ_MIN_VERSION} 起`,
        'showOnClockFirmware': `v${DISPLAY_MIN_VERSION} 起`
      };
      return data;
    });
  }

  // ======== 时钟 ========

  /** 列出已保存的时钟和在线状态 */
  public async listClocks(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'listClocks', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const all: SavedDevice[] = await this.devices(ctx);
      const configs: Array<ClockConfig | null> = await Promise.all(all.map(
        (d: SavedDevice): Promise<ClockConfig | null> => ClockService.fetchConfig(d.ip).catch((): null => null)));
      const clocks: Array<Record<string, Object>> = [];
      for (let i = 0; i < all.length; i++) {
        const c: ClockConfig | null = configs[i];
        const item: Record<string, Object> = {
          'name': clockTitle(all[i]),
          'ip': all[i].ip,
          'online': c !== null,
          'isDefault': i === 0
        };
        if (c !== null) {
          item['firmware'] = c.version;
          item['currentFace'] = faceTitle(c.clockFace);
        }
        clocks.push(item);
      }
      const data: Record<string, Object> = { 'clocks': clocks };
      return data;
    });
  }

  /** 查找局域网里的时钟：arg1 为空走云端查找，lan 扫描当前网段（较慢） */
  public async findClocks(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'findClocks', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const mode: string = arg(argv, 0).toLowerCase();
      let found: DiscoveredDevice[] = [];
      if (mode === 'lan' || mode === '局域网' || mode === '扫描') {
        found = await DiscoveryService.scanSubnet((done: number, list: DiscoveredDevice[]): void => {
        });
      } else {
        found = await DiscoveryService.verify(await DiscoveryService.discover());
      }
      await DeviceStore.init(ctx);
      const saved: SavedDevice[] = await DeviceStore.list(ctx);
      const clocks: Array<Record<string, Object>> = found.map((d: DiscoveredDevice): Record<string, Object> => {
        const s: SavedDevice | undefined = saved.find((x: SavedDevice): boolean =>
          x.ip === d.localIp || (d.chipId.length > 0 && x.chipId === d.chipId));
        const r: Record<string, Object> = {
          'ip': d.localIp,
          'chipId': d.chipId,
          'online': d.online,
          'firmware': d.version,
          'wifi': d.ssid,
          'saved': s !== undefined,
          'name': s !== undefined ? clockTitle(s) : ''
        };
        return r;
      });
      const data: Record<string, Object> = {
        'clocks': clocks,
        'note': clocks.length > 0 ? '' : (mode === 'lan' ? '当前网段没有找到时钟' :
          '云端没有找到和这台手机在同一网络的时钟，可以改用 lan 扫描当前网段，或者让用户报时钟开机时屏幕上显示的 IP')
      };
      return data;
    });
  }

  /** 添加时钟：arg1 IP（或 findClocks 结果里的 chipId），arg2 名字（可空） */
  public async addClock(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'addClock', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const address: string = arg(argv, 0);
      const name: string = arg(argv, 1).substring(0, MAX_CLOCK_NAME);
      if (address.length === 0) {
        throw invalid('empty address', '要添加的时钟 IP 是多少？时钟开机时屏幕上会显示。');
      }
      let ip: string = address;
      let chipId: string = '';
      if (/^\d{4,10}$/.test(address)) {
        const list: DiscoveredDevice[] = await DiscoveryService.discover();
        const d: DiscoveredDevice | undefined = list.find((x: DiscoveredDevice): boolean => x.chipId === address);
        if (d === undefined) {
          throw new Failure('ERR_CLOCK_NOT_FOUND', `chip ${address} not found`, `云端没有找到芯片编号 ${address} 的时钟，请用 IP 添加。`);
        }
        ip = d.localIp;
        chipId = d.chipId;
      } else if (!ClockService.isValidHost(address)) {
        throw invalid(`bad address ${address}`, `「${address}」不像是 IP 地址，时钟的 IP 形如 192.168.1.23。`);
      }
      let cfg: ClockConfig;
      try {
        cfg = await ClockService.fetchConfig(ip);
      } catch (e) {
        throw new Failure('ERR_OFFLINE', ClockService.errorText(e as BusinessError),
          `连不上 ${ip}，请确认手机和时钟连的是同一个 WiFi、IP 没有输错。`);
      }
      await DeviceStore.init(ctx);
      const s = new SavedDevice();
      s.ip = ip;
      s.chipId = chipId;
      s.name = name;
      s.version = cfg.version;
      s.ssid = cfg.wifiSsid;
      s.updatedAt = Date.now();
      await DeviceStore.upsert(ctx, s);
      const all: SavedDevice[] = await DeviceStore.list(ctx);
      const added: SavedDevice = all.find((x: SavedDevice): boolean => x.ip === ip) ?? s;
      const data: Record<string, Object> = {
        'clock': clockTitle(added),
        'ip': ip,
        'firmware': cfg.version,
        'isDefault': true
      };
      return data;
    });
  }

  /** 给时钟起名字：arg1 新名字，arg2 时钟 */
  public async renameClock(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'renameClock', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const name: string = arg(argv, 0);
      if (name.length === 0 || name.length > MAX_CLOCK_NAME) {
        throw invalid('bad name', `时钟名字要 1 到 ${MAX_CLOCK_NAME} 个字，想叫什么？`);
      }
      const dev: SavedDevice = await this.findDevice(ctx, arg(argv, 1));
      const old: string = clockTitle(dev);
      dev.name = name;
      await DeviceStore.upsert(ctx, dev);
      const data: Record<string, Object> = { 'clock': name, 'oldName': old };
      return data;
    });
  }

  /** 从 App 里删掉一台时钟（不影响时钟本身）：arg1 确认 yes，arg2 时钟 */
  public async removeClock(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'removeClock', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const dev: SavedDevice = await this.findDevice(ctx, arg(argv, 1));
      requireConfirm(arg(argv, 0), `要从像素时钟 App 里删掉「${clockTitle(dev)}」，时钟本身不受影响`);
      await DeviceStore.remove(ctx, dev.ip);
      const data: Record<string, Object> = { 'clock': clockTitle(dev), 'removed': true };
      return data;
    });
  }

  // ======== 状态 ========

  /** 查看一台时钟的全部设置和状态 */
  public async getClockStatus(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'getClockStatus', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const t: Target = await this.target(ctx, arg(argv, 0));
      const c: ClockConfig = t.cfg;
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'ip': t.dev.ip,
        'firmware': c.version,
        'wifi': c.wifiSsid,
        'runtime': runtimeText(c),
        'currentFace': faceTitle(c.clockFace),
        'autoChange': AUTO_CHANGE_TEXT[c.autoChange] ?? '',
        'autoInterval': intervalText(c),
        'rotationFaces': rotationNames(c),
        'brightMethod': BRIGHT_METHOD_TEXT[c.brightMethod] ?? '',
        'brightnessPercent': percentFromBrightness(c.displayBright),
        'nightPolicy': NIGHT_MODE_TEXT[c.nightMode] ?? '',
        'nightPeriod': nightPeriod(c),
        'nightLevel': c.nightLevel,
        'bigClockColor': ClockConfig.rgb565ToHex(c.superColor),
        'lightThresholds': `${c.autoBrightMin}-${c.autoBrightMax}`,
        'use24h': c.use24hFormat === 1,
        'timezone': describeZone(c),
        'ntpServer': c.ntpServer,
        'ntpAutoRestart': c.ntpFailRestart === 1,
        'rotation': `${(c.displayRotation >= 0 && c.displayRotation <= 3 ? c.displayRotation : 0) * 90}°`,
        'ledOrder': LED_ORDERS[c.specialLed] ?? `${c.specialLed}`,
        'reversePhase': c.reversePhase === 1,
        'pageLanguage': c.language === 1 ? 'English' : '中文',
        'customFaceSupported': firmwareAtLeast(c.version, CUSTOM_FACE_MIN_VERSION),
        'customFaceReadable': firmwareAtLeast(c.version, SLOT_READ_MIN_VERSION),
        'showOnClockSupported': firmwareAtLeast(c.version, DISPLAY_MIN_VERSION)
      };
      return data;
    });
  }

  // ======== 亮度与夜间 ========

  /** 调亮度：arg1 百分比 1–100，arg2 时钟 */
  public async setBrightness(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setBrightness', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const pct: number | null = parsePercent(arg(argv, 0));
      if (pct === null) {
        throw invalid(`brightness out of range: ${arg(argv, 0)}`, '亮度要在 1% 到 100% 之间，你想调到多少？');
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      const after: ClockConfig = await this.write(t, [new SetField('displayBright', `${brightnessFromPercent(pct)}`)]);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'brightnessPercent': percentFromBrightness(after.displayBright),
        'brightMethod': BRIGHT_METHOD_TEXT[after.brightMethod] ?? '',
        'note': after.brightMethod === 0 ? '现在是环境光自动调节，设置的是最亮时的亮度' :
          (after.brightMethod === 1 ? '现在是按时段调节，设置的是夜间时段以外的亮度' : '')
      };
      return data;
    });
  }

  /** 亮度方式：arg1 auto|schedule|fixed，arg2 时钟 */
  public async setBrightnessMode(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setBrightnessMode', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const mode: number | undefined = BRIGHT_METHODS[norm(arg(argv, 0))];
      if (mode === undefined) {
        throw invalid(`unknown mode ${arg(argv, 0)}`, '亮度可以按环境光自动调节、按时段调节或固定亮度，你想要哪种？');
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      const after: ClockConfig = await this.write(t, [new SetField('brightMethod', `${mode}`)]);
      const notes: string[] = [
        `按光线在暗、亮两个阈值（${after.autoBrightMin}-${after.autoBrightMax}）之间自动调节，最亮为 ${percentFromBrightness(after.displayBright)}%`,
        `夜间时段 ${nightPeriod(after)} 用夜间亮度等级 ${after.nightLevel}，其余时间 ${percentFromBrightness(after.displayBright)}%`,
        `一直保持 ${percentFromBrightness(after.displayBright)}%，夜间策略不会生效`
      ];
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'brightMethod': BRIGHT_METHOD_TEXT[after.brightMethod] ?? '',
        'note': notes[after.brightMethod] ?? ''
      };
      return data;
    });
  }

  /** 夜间策略：arg1 none|screen_off|big_clock（空=不改），arg2 开始 HH:MM，arg3 结束 HH:MM，arg4 时钟 */
  public async setNightPolicy(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setNightPolicy', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const policy: string = arg(argv, 0).toLowerCase();
      const startText: string = arg(argv, 1);
      const endText: string = arg(argv, 2);
      if (policy.length > 0 && NIGHT_MODES[policy] === undefined) {
        throw invalid(`unknown policy: ${policy}`, '夜间可以关闭显示、显示超大时钟或者不处理，你想要哪种？');
      }
      const start: number[] | null = startText.length > 0 ? parseTime(startText) : null;
      const end: number[] | null = endText.length > 0 ? parseTime(endText) : null;
      if ((startText.length > 0 && start === null) || (endText.length > 0 && end === null)) {
        throw invalid('bad time', '没听清夜间时段，请说一下从几点到几点。');
      }
      if ((start === null) !== (end === null)) {
        throw invalid('need both start and end', '夜间时段要同时有开始和结束时间，从几点到几点？');
      }
      if (policy.length === 0 && start === null) {
        throw invalid('nothing to change', '你想把夜间改成关屏、超大时钟，还是调整夜间时段？');
      }
      const t: Target = await this.target(ctx, arg(argv, 3));
      const fields: SetField[] = [];
      const notes: string[] = [];
      if (policy.length > 0) {
        fields.push(new SetField('nightMode', `${NIGHT_MODES[policy]}`));
      }
      if (start !== null && end !== null) {
        fields.push(new SetField('nightStarth', `${start[0]}`));
        fields.push(new SetField('nightStartm', `${start[1]}`));
        fields.push(new SetField('nightEndh', `${end[0]}`));
        fields.push(new SetField('nightEndm', `${end[1]}`));
        // 夜间时段只在「按时段调节」亮度时生效
        if (t.cfg.brightMethod !== 1) {
          fields.push(new SetField('brightMethod', '1'));
          notes.push('夜间时段只在按时段调节亮度时生效，已把亮度改为按时段调节');
        }
      } else if (t.cfg.brightMethod === 2) {
        notes.push('现在是固定亮度，夜间策略不会生效；要按时间生效，请告诉我夜间从几点到几点');
      } else if (t.cfg.brightMethod === 0) {
        notes.push('现在是环境光自动调节，光线变暗时才会进入夜间');
      }
      const after: ClockConfig = await this.write(t, fields);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'nightPolicy': NIGHT_MODE_TEXT[after.nightMode] ?? '',
        'nightPeriod': nightPeriod(after),
        'brightMethod': BRIGHT_METHOD_TEXT[after.brightMethod] ?? '',
        'note': notes.join('；')
      };
      return data;
    });
  }

  /** 夜间亮度等级和超大时钟颜色：arg1 等级 1–5（空=不改），arg2 颜色（空=不改），arg3 时钟 */
  public async setNightStyle(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setNightStyle', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const levelText: string = arg(argv, 0);
      const colorText: string = arg(argv, 1);
      const fields: SetField[] = [];
      if (levelText.length > 0) {
        const level: number = Number.parseInt(levelText, 10);
        if (!/^\d$/.test(levelText) || level < 1 || level > 5) {
          throw invalid(`bad level ${levelText}`, '夜间亮度等级是 1 到 5，1 最暗，你想要几级？');
        }
        fields.push(new SetField('nightLevel', `${level}`));
      }
      if (colorText.length > 0) {
        const rgb: number = parseColor(colorText);
        if (rgb < 0) {
          throw invalid(`bad color ${colorText}`, `没听懂「${colorText}」是什么颜色，可以说红、橙、琥珀、白、绿、蓝、紫这样的颜色名。`);
        }
        fields.push(new SetField('superColor', `${ClockConfig.hexToRgb565(hexColor(rgb))}`));
      }
      if (fields.length === 0) {
        throw invalid('nothing to change', '你想改夜间亮度等级，还是超大时钟的颜色？');
      }
      const t: Target = await this.target(ctx, arg(argv, 2));
      const after: ClockConfig = await this.write(t, fields);
      const notes: string[] = [];
      if (levelText.length > 0 && after.brightMethod !== 1) {
        notes.push('夜间亮度等级只在按时段调节亮度时用到');
      }
      if (colorText.length > 0 && after.nightMode !== 2) {
        notes.push('超大时钟颜色只在夜间策略为超大时钟时用到');
      }
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'nightLevel': after.nightLevel,
        'bigClockColor': ClockConfig.rgb565ToHex(after.superColor),
        'note': notes.join('；')
      };
      return data;
    });
  }

  /** 读光线传感器：arg1 时钟 */
  public async readLightSensor(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'readLightSensor', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const t: Target = await this.target(ctx, arg(argv, 0));
      const v: number = await ClockService.readAdc(t.dev.ip, t.cfg.ldrPin);
      const c: ClockConfig = t.cfg;
      const where: string = v < 0 ? '' : (v <= c.autoBrightMin ? '低于暗阈值，自动亮度时会进入夜间' :
        (v >= c.autoBrightMax ? '高于亮阈值，自动亮度时为最亮' : '在两个阈值之间'));
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'light': v,
        'darkThreshold': c.autoBrightMin,
        'brightThreshold': c.autoBrightMax,
        'brightMethod': BRIGHT_METHOD_TEXT[c.brightMethod] ?? '',
        'note': where
      };
      return data;
    });
  }

  // ======== 时间与显示 ========

  /** 12/24 小时制：arg1 12|24，arg2 时钟 */
  public async setTimeFormat(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setTimeFormat', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const v: string = arg(argv, 0).replace(/小时制?|h$/gi, '');
      if (v !== '12' && v !== '24') {
        throw invalid(`bad format ${arg(argv, 0)}`, '要用 12 小时制还是 24 小时制？');
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      const after: ClockConfig = await this.write(t, [new SetField('use24hFormat', v === '24' ? '1' : '0')]);
      const data: Record<string, Object> = { 'clock': clockTitle(t.dev), 'use24h': after.use24hFormat === 1 };
      return data;
    });
  }

  /** 时区：arg1 地名 / UTC 偏移 / POSIX，arg2 时钟 */
  public async setTimezone(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setTimezone', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const z: ZoneSetting | null = parseTimezone(arg(argv, 0));
      if (z === null) {
        throw invalid(`bad zone ${arg(argv, 0)}`, `没认出「${arg(argv, 0)}」是哪个时区，可以说城市名，或者 UTC+8 这样的偏移。`);
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      const fields: SetField[] = [new SetField('timemode', `${z.timemode}`), new SetField('posix', z.posix)];
      if (z.timemode === 0) {
        fields.push(new SetField('sqtext', z.sqtext));
      }
      const after: ClockConfig = await this.write(t, fields);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'timezone': describeZone(after),
        'note': z.timemode === 1 ? '会按当地规则自动切换夏令时' : ''
      };
      return data;
    });
  }

  /** 屏幕方向：arg1 0|90|180|270，arg2 时钟 */
  public async setRotation(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setRotation', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const raw: string = arg(argv, 0).replace(/[°度\s]/g, '');
      let deg: number = -1;
      if (['倒', '倒过来', '翻转', '颠倒', '上下颠倒'].indexOf(raw) >= 0) {
        deg = 180;
      } else if (['正', '正常', '默认', '不转'].indexOf(raw) >= 0) {
        deg = 0;
      } else if (/^\d{1,3}$/.test(raw)) {
        deg = Number.parseInt(raw, 10);
      }
      if ([0, 90, 180, 270].indexOf(deg) < 0) {
        throw invalid(`bad rotation ${arg(argv, 0)}`, '屏幕可以转 0°、90°、180° 或 270°，要转多少？');
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      const after: ClockConfig = await this.write(t, [new SetField('displayRotation', `${deg / 90}`)]);
      const data: Record<string, Object> = { 'clock': clockTitle(t.dev), 'rotation': `${after.displayRotation * 90}°` };
      return data;
    });
  }

  /**
   * 不常用的设置：arg1 名称，arg2 值，arg3 时钟。
   * ntp_server 校时服务器、ntp_restart 校时连续失败自动重启、led_order 颜色通道 RGB/RBG/GBR、
   * reverse_phase 反转相位、page_language 时钟网页语言 zh/en、light_thresholds 自动亮度阈值「暗-亮」
   */
  public async setAdvanced(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setAdvanced', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const key: string = norm(arg(argv, 0)).replace(/_/g, '');
      const value: string = arg(argv, 1);
      let field: SetField;
      if (key === 'ntpserver') {
        const server: string = NTP_PRESETS[norm(value)] ?? value;
        if (server.length === 0 || /\s/.test(server) || !ClockService.isValidHost(server)) {
          throw invalid(`bad ntp ${value}`, '校时服务器要填域名或 IP，比如 ntp2.aliyun.com。');
        }
        field = new SetField('ntpServer', server);
      } else if (key === 'ntprestart' || key === 'reversephase') {
        const on: number = parseOnOff(value);
        if (on < 0) {
          throw invalid(`bad switch ${value}`, '这一项只能打开或关闭，要哪个？');
        }
        field = new SetField(key === 'ntprestart' ? 'ntpFailRestart' : 'reversePhase', `${on}`);
      } else if (key === 'ledorder') {
        const i: number = LED_ORDERS.indexOf(value.trim().toUpperCase());
        if (i < 0) {
          throw invalid(`bad order ${value}`, '颜色通道顺序只有 RGB、RBG、GBR 三种。');
        }
        field = new SetField('specialLed', `${i}`);
      } else if (key === 'pagelanguage') {
        const q: string = norm(value);
        const lang: number = ['zh', '中文', '简体中文', 'chinese', 'cn'].indexOf(q) >= 0 ? 0 :
          (['en', '英文', 'english'].indexOf(q) >= 0 ? 1 : -1);
        if (lang < 0) {
          throw invalid(`bad language ${value}`, '时钟网页只有中文和英文。');
        }
        field = new SetField('language', `${lang}`);
      } else if (key === 'lightthresholds') {
        const m = value.match(/^\s*(\d{1,4})\s*[-~,，到至]\s*(\d{1,4})\s*$/);
        const lo: number = m !== null ? Number.parseInt(m[1], 10) : -1;
        const hi: number = m !== null ? Number.parseInt(m[2], 10) : -1;
        if (lo < 1 || lo > 300 || hi < 800 || hi > 4095) {
          throw invalid(`bad thresholds ${value}`, '暗阈值要在 1–300，亮阈值要在 800–4095，比如 30-2000。');
        }
        field = new SetField('autoBright', `${('0000' + lo).slice(-4)},${('0000' + hi).slice(-4)}`);
      } else {
        throw invalid(`unknown key ${arg(argv, 0)}`,
          '可以改的有：校时服务器、校时失败自动重启、颜色通道顺序、反转相位、时钟网页语言、自动亮度阈值。');
      }
      const t: Target = await this.target(ctx, arg(argv, 2));
      const after: ClockConfig = await this.write(t, [field]);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'ntpServer': after.ntpServer,
        'ntpAutoRestart': after.ntpFailRestart === 1,
        'ledOrder': LED_ORDERS[after.specialLed] ?? `${after.specialLed}`,
        'reversePhase': after.reversePhase === 1,
        'pageLanguage': after.language === 1 ? 'English' : '中文',
        'lightThresholds': `${after.autoBrightMin}-${after.autoBrightMax}`
      };
      return data;
    });
  }

  // ======== 表盘 ========

  /** 列出可以切换的表盘：自带 28 个 + 我的表盘 */
  public async listFaces(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'listFaces', async (ctx: common.Context): Promise<Record<string, Object>> => {
      FaceLibrary.init(ctx);
      const builtIn: Array<Record<string, Object>> = FACES.map((f: FaceInfo): Record<string, Object> => {
        const r: Record<string, Object> = { 'id': f.id, 'name': f.title() };
        return r;
      });
      const mine: string[] = FaceLibrary.list().map((f: LibraryFace): string => f.name);
      const data: Record<string, Object> = { 'builtIn': builtIn, 'myFaces': mine };
      return data;
    });
  }

  /** 切换表盘：arg1 表盘名或编号，arg2 时钟 */
  public async switchFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'switchFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const query: string = arg(argv, 0);
      if (query.length === 0) {
        throw invalid('empty face name', '想换成哪个表盘？');
      }
      FaceLibrary.init(ctx);
      const mine: LibraryFace | null = this.matchMine(query);
      const builtIn: number = mine === null ? matchBuiltInFace(query) : -1;
      if (mine === null && builtIn < 0) {
        throw new Failure('ERR_NOT_FOUND', `no face matches ${query}`,
          `没有找到叫「${query}」的表盘。可以说自带表盘的名字（比如 Super Mario、Pikachu），或者「我的表盘」里的名字。`);
      }
      const t: Target = await this.target(ctx, arg(argv, 1));
      if (mine !== null) {
        this.requireCustomFace(t);
        const r: SlotResult = await CustomFaceService.apply(t.dev.ip, FaceLibrary.read(mine.id));
        if (!r.ok) {
          throw new Failure('ERR_CLOCK_REJECTED', r.code, r.message());
        }
        FaceLibrary.touch(mine.id);
        const data: Record<string, Object> = {
          'clock': clockTitle(t.dev),
          'face': mine.name,
          'source': '我的表盘',
          'note': r.code === 'saved_night' ? '时钟正处于夜间大字模式，退出后才会显示' : ''
        };
        return data;
      }
      await ClockService.apply(t.dev.ip, [new SetField('clockFace', `${builtIn}`)]);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'face': faceTitle(builtIn),
        'source': builtIn === CUSTOM_FACE_ID ? '自定义表盘' : '自带表盘',
        'note': ''
      };
      return data;
    });
  }

  /** 自动换表盘：arg1 off|order|random，arg2 间隔分钟（0=每天 0 点，空=不改），arg3 时钟 */
  public async setAutoChange(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setAutoChange', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const mode: number | undefined = AUTO_CHANGE[norm(arg(argv, 0))];
      if (mode === undefined) {
        throw invalid(`unknown mode: ${arg(argv, 0)}`, '自动换表盘可以关闭、按顺序或随机，你想要哪种？');
      }
      const ivText: string = arg(argv, 1);
      const fields: SetField[] = [new SetField('autoChange', `${mode}`)];
      if (ivText.length > 0) {
        const iv: number = Number.parseInt(ivText, 10);
        if (Number.isNaN(iv) || !(iv === 0 || (iv >= 10 && iv <= 1440 && iv % 10 === 0))) {
          throw invalid(`bad interval: ${ivText}`,
            '换表盘的间隔可以是每天 0 点，或者 10 分钟到 24 小时之间（按 10 分钟取整），你想多久换一次？');
        }
        fields.push(new SetField('autoInterval', `${iv}`));
      }
      const t: Target = await this.target(ctx, arg(argv, 2));
      const after: ClockConfig = await this.write(t, fields);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'autoChange': AUTO_CHANGE_TEXT[after.autoChange] ?? '',
        'interval': intervalText(after),
        'rotationFaces': rotationNames(after)
      };
      return data;
    });
  }

  /** 自动换表盘的轮换范围：arg1 all|only|add|remove，arg2 表盘名单（逗号分隔），arg3 时钟 */
  public async setFaceRotation(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'setFaceRotation', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const action: string = norm(arg(argv, 0));
      if (['all', 'only', 'add', 'remove'].indexOf(action) < 0) {
        throw invalid(`bad action ${action}`, '你是想让全部表盘参与轮换、只用某几个、加几个还是去掉几个？');
      }
      const list: FaceList = parseFaceList(arg(argv, 1));
      if (list.unknown.length > 0) {
        throw new Failure('ERR_NOT_FOUND', `unknown faces ${list.unknown.join(',')}`,
          `没认出这些表盘：${list.unknown.join('、')}。轮换范围只能选自带的 28 个表盘（我的表盘都在 28 号 Custom 里）。`);
      }
      if (action !== 'all' && list.ids.length === 0) {
        throw invalid('no faces', '要选哪些表盘？');
      }
      const t: Target = await this.target(ctx, arg(argv, 2));
      const enabled: boolean[] = [];
      for (let i = 0; i < 28; i++) {
        const on: boolean = t.cfg.faceControl.charAt(i) === '1';
        const listed: boolean = list.ids.indexOf(i + 1) >= 0;
        enabled.push(action === 'all' ? true : (action === 'only' ? listed : (action === 'add' ? (on || listed) : (on && !listed))));
      }
      if (enabled.filter((on: boolean): boolean => on).length < MIN_ROTATION) {
        throw invalid('too few faces', `轮换范围至少要留 ${MIN_ROTATION} 个表盘，再加一个吧。`);
      }
      const after: ClockConfig = await this.write(t, [new SetField('faceControl', ClockConfig.maskFrom(enabled))]);
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'rotationFaces': rotationNames(after),
        'autoChange': AUTO_CHANGE_TEXT[after.autoChange] ?? '',
        'note': after.autoChange === 0 ? '自动换表盘现在是关闭的，轮换范围要打开自动换表盘才会用到' : ''
      };
      return data;
    });
  }

  /** 读取时钟 28 号里保存的自定义表盘：arg1 另存进「我的表盘」的名字（空=不存），arg2 时钟 */
  public async readCustomFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'readCustomFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const saveAs: string = arg(argv, 0);
      FaceLibrary.init(ctx);
      const t: Target = await this.target(ctx, arg(argv, 1));
      const face: DecodedFace | null = await this.readSlot(t);
      if (face === null) {
        const empty: Record<string, Object> = {
          'clock': clockTitle(t.dev),
          'hasFace': false,
          'showing': t.cfg.clockFace === CUSTOM_FACE_ID,
          'note': '时钟还没有保存自定义表盘，28 号显示默认样式'
        };
        return empty;
      }
      const same: LibraryFace | null = FaceLibrary.findSame(face.raw);
      const noStyle: Record<string, Object> = {};
      let savedAs: string = '';
      let note: string = '';
      if (saveAs.length > 0) {
        if (same !== null) {
          note = `已经在「我的表盘」里了，名字是「${same.name}」`;
        } else {
          savedAs = FaceLibrary.add(face.raw, saveAs).name;
        }
      }
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'hasFace': true,
        'showing': t.cfg.clockFace === CUSTOM_FACE_ID,
        'inMyFaces': same !== null ? same.name : '',
        'savedAs': savedAs,
        'legacy': !face.hasAppearance,
        'style': face.hasAppearance ? describeStyle(face.design) : noStyle,
        'note': face.hasAppearance ? note : (note.length > 0 ? note + '；' : '') + '旧格式表盘，读不出时间样式'
      };
      return data;
    });
  }

  /**
   * 改自定义表盘的样式并应用到时钟（背景照片不变）：
   * arg1 改哪个（空=时钟里保存的，或「我的表盘」里的名字），arg2 改动 'key=value;key=value'，arg3 另存为的名字（可空），arg4 时钟
   */
  public async styleCustomFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'styleCustomFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const source: string = arg(argv, 0);
      const changes: string = arg(argv, 1);
      const saveAs: string = arg(argv, 2);
      if (changes.length === 0) {
        throw invalid('no changes', '想怎么改？比如换字体、时间颜色、动画、底板或位置。');
      }
      FaceLibrary.init(ctx);
      const fromClock: boolean = source.length === 0 || ['时钟', 'clock', '当前', '时钟里的', '28', 'custom'].indexOf(norm(source)) >= 0;
      let entry: LibraryFace | null = null;
      if (!fromClock) {
        entry = this.matchMine(source);
        if (entry === null) {
          throw new Failure('ERR_NOT_FOUND', `no my face ${source}`, `「我的表盘」里没有叫「${source}」的表盘。`);
        }
      }
      const t: Target = await this.target(ctx, arg(argv, 3));
      this.requireCustomFace(t);
      let face: DecodedFace;
      if (entry !== null) {
        face = decodeFace(FaceLibrary.read(entry.id));
      } else {
        const read: DecodedFace | null = await this.readSlot(t);
        if (read === null) {
          throw new Failure('ERR_NOT_FOUND', 'slot empty', '时钟里还没有保存自定义表盘，先在像素时钟 App 里用照片做一个。');
        }
        face = read;
        entry = FaceLibrary.findSame(face.raw);
      }
      if (!face.hasAppearance) {
        throw new Failure('ERR_UNSUPPORTED', 'legacy face', '这是旧格式的表盘，不能改样式，可以在像素时钟 App 里重新做一个。');
      }
      let done: string[] = [];
      try {
        done = applyStyle(face.design, changes);
      } catch (e) {
        throw invalid(`bad changes ${changes}`, (e as Error).message);
      }
      const bytes: Uint8Array = encodeFace(face.design);
      const r: SlotResult = await CustomFaceService.apply(t.dev.ip, bytes);
      if (!r.ok) {
        throw new Failure('ERR_CLOCK_REJECTED', r.code, r.message());
      }
      // 和 App 一样：应用过的表盘收进「我的表盘」；改的是已收藏的表盘时原地更新，给了新名字就另存
      let saved: LibraryFace;
      if (saveAs.length > 0 || entry === null) {
        saved = FaceLibrary.add(bytes, saveAs.length > 0 ? saveAs : CLOCK_FACE_NAME);
      } else {
        saved = FaceLibrary.put(entry.id, bytes, entry.name);
      }
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'face': saved.name,
        'changes': done,
        'style': describeStyle(face.design),
        'note': r.code === 'saved_night' ? '时钟正处于夜间大字模式，退出后才会显示' : ''
      };
      return data;
    });
  }

  /** 恢复 28 号的默认样式：arg1 确认 yes，arg2 时钟。时钟里的表盘没收藏过的，先收进「我的表盘」 */
  public async resetCustomFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'resetCustomFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      FaceLibrary.init(ctx);
      const t: Target = await this.target(ctx, arg(argv, 1));
      this.requireCustomFace(t);
      requireConfirm(arg(argv, 0), `要清除「${clockTitle(t.dev)}」上保存的自定义表盘，28 号恢复默认样式`);
      let backup: string = '';
      if (firmwareAtLeast(t.cfg.version, SLOT_READ_MIN_VERSION)) {
        const r: SlotRead = await CustomFaceService.read(t.dev.ip);
        if (r.ok() && FaceLibrary.findSame(r.bytes) === null) {
          try {
            decodeFace(r.bytes);
            backup = FaceLibrary.add(r.bytes, BACKUP_NAME).name;
          } catch (e) {
            backup = '';
          }
        }
      }
      const res: SlotResult = await CustomFaceService.reset(t.dev.ip);
      if (!res.ok) {
        throw new Failure('ERR_CLOCK_REJECTED', res.code, res.message());
      }
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'reset': true,
        'backup': backup,
        'note': backup.length > 0 ? `原来的表盘已收进「我的表盘」，名字是「${backup}」` : ''
      };
      return data;
    });
  }

  /** 「我的表盘」改名：arg1 表盘名，arg2 新名字 */
  public async renameMyFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'renameMyFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      FaceLibrary.init(ctx);
      const f: LibraryFace = this.requireMine(arg(argv, 0));
      const name: string = FaceLibrary.rename(f.id, arg(argv, 1));
      if (name.length === 0) {
        throw invalid('empty name', '新名字叫什么？');
      }
      const data: Record<string, Object> = { 'face': name, 'oldName': f.name };
      return data;
    });
  }

  /** 从「我的表盘」删除：arg1 表盘名，arg2 确认 yes */
  public async deleteMyFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'deleteMyFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      FaceLibrary.init(ctx);
      const f: LibraryFace = this.requireMine(arg(argv, 0));
      requireConfirm(arg(argv, 1), `要从「我的表盘」删除「${f.name}」，删除后找不回来`);
      FaceLibrary.remove(f.id);
      const data: Record<string, Object> = { 'face': f.name, 'deleted': true };
      return data;
    });
  }

  // ======== 生成自定义表盘（1.2.0） ========

  /** 生成表盘可以用的背景写法和样式选项；arg1 样式（可空），按它算出时间会占用的区域，方便规划背景构图 */
  public async getFaceOptions(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'getFaceOptions', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const d = new FaceDesign();
      const style: string = arg(argv, 0);
      if (style.length > 0) {
        try {
          applyStyle(d, style);
        } catch (e) {
          throw invalid(`bad style ${style}`, (e as Error).message);
        }
      }
      const fonts: Array<Record<string, Object>> = FONT_NAMES_ZH.map((n: string, i: number): Record<string, Object> => {
        const r: Record<string, Object> = { 'id': i, 'name': n };
        return r;
      });
      const data: Record<string, Object> = {
        'screen': '64×64 像素，背景最多 256 种颜色（RGB565）；时间由时钟按当前时间画在背景上，不要把时间画进背景',
        'backgrounds': [
          'pixels:{"palette":["#000000","#FFD000"],"rows":["0011…", …]}：像素文本，rows 是 8/16/32/64 行的方阵，每个字符 0-9A-Za-z 对应 palette 下标（最多 62 色，「.」等于第 0 种），自动放大到 64×64',
          'image:<base64 或 data URL>：图片（PNG/JPEG/WebP，建议 ≤512×512），居中裁成正方形后缩到 64×64',
          'pixelimage:<base64>：像素风图片（比如 512×512 的 8 倍放大像素画），按格取样保持硬边',
          'file://…：授权给像素时钟读取的图片文件',
          'solid:#RRGGBB：纯色；gradient:#上,#下[,horizontal]：渐变',
          'myface:<我的表盘名字>：沿用那个表盘的背景和样式；clock：沿用时钟里保存的表盘'
        ],
        'pixelGridSizes': PIXEL_GRID_SIZES,
        'styleKeys': 'font 字体、color 时间颜色、layout 布局、backing 底板、backingColor 底板颜色、animation 动画、animationColor 动画颜色、position 位置；写成 key=value，多项用分号隔开',
        'fonts': fonts,
        'animations': EFFECT_NAMES_ZH.filter((n: string): boolean => n.length > 0),
        'layouts': ['一行', '两行'],
        'backings': ['大底板', '小底板', '关闭'],
        'positions': ['上', '中', '下', '左上', '右上', '左下', '右下', 'x,y（时间中心，0–63）'],
        'colors': namedColors(),
        'timeArea': timeArea(d)
      };
      return data;
    });
  }

  /**
   * 用 Agent 或 AI 给的背景生成表盘，直接应用到时钟（替换 28 号表盘），并收进「我的表盘」：
   * arg1 背景，arg2 样式（key=value;…，可空），arg3 名字（可空），arg4 时钟。
   * 返回预览图和 .cwf 文件（授权给 Agent 读取）。
   */
  public async createCustomFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'createCustomFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const bgSpec: string = arg(argv, 0);
      const style: string = arg(argv, 1);
      const nameArg: string = arg(argv, 2);
      if (bgSpec.length === 0) {
        throw invalid('empty background', '还没有背景：可以给像素文本、图片、纯色或渐变，具体写法用 getFaceOptions 查看。');
      }
      FaceLibrary.init(ctx);
      const target: Target = await this.target(ctx, arg(argv, 3));
      this.requireCustomFace(target);
      const built: BuiltFace = await this.buildFace(bgSpec, target);
      const d: FaceDesign = built.design;
      if (built.canvas !== null) {
        d.background = built.canvas.toBackground();
      }
      let done: string[] = [];
      if (style.length > 0) {
        try {
          done = applyStyle(d, style);
        } catch (e) {
          throw invalid(`bad style ${style}`, (e as Error).message);
        }
      }
      layoutTime(d);
      const bytes: Uint8Array = encodeFace(d);
      const backup: string = await this.backupSlot(target, bytes, REPLACED_NAME);
      const r: SlotResult = await CustomFaceService.apply(target.dev.ip, bytes);
      if (!r.ok) {
        throw new Failure('ERR_CLOCK_REJECTED', r.code, r.message());
      }
      // 和 App 一样：应用过的表盘收进「我的表盘」
      const saved: string = FaceLibrary.add(bytes, nameArg.length > 0 ? nameArg : DEFAULT_FACE_NAME).name;
      const previewUri: string = FaceBuilder.writeOut(ctx, `${saved}.png`, await FaceBuilder.previewPng(d));
      const fileUri: string = FaceBuilder.writeOut(ctx, FaceLibrary.fileName(saved), bytes);
      const data: Record<string, Object> = {
        'clock': clockTitle(target.dev),
        'face': saved,
        'style': describeStyle(d),
        'changes': done,
        'timeArea': timeArea(d),
        'colorCount': d.background !== null ? FaceBuilder.colorCount(d.background) : 1,
        'preview': previewUri,
        'file': fileUri,
        'backup': backup,
        'note': [r.code === 'saved_night' ? '时钟正处于夜间大字模式，退出后才会显示' : '',
          backup.length > 0 ? `时钟里原来的表盘已收进「我的表盘」，名字是「${backup}」` : '']
          .filter((n: string): boolean => n.length > 0).join('；')
      };
      data[URIS_KEY] = [previewUri, fileUri];
      return data;
    });
  }

  // ======== 临时显示（固件 v4.5 外部显示） ========

  /**
   * 在时钟上临时显示一张画面，约 2 分钟后时钟自动恢复原表盘；不保存、不替换时钟里的表盘：
   * arg1 画面（写法同 createCustomFace 的背景），arg2 时间样式（key=value;…；写 时间=不显示 则不叠时间），arg3 时钟。
   * 画面是像素文本、图片、纯色、渐变时默认不叠时间（arg2 给了样式才叠）；沿用我的表盘或时钟里的表盘时默认带它的时间样式。
   * 返回时钟上实际显示的预览图（授权给 Agent 读取）。
   */
  public async showOnClock(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'showOnClock', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const bgSpec: string = arg(argv, 0);
      let style: string = arg(argv, 1);
      if (bgSpec.length === 0) {
        throw invalid('empty image', '还没有要显示的画面：可以给像素文本、图片、纯色或渐变，也可以是我的表盘的名字，写法用 getFaceOptions 查看。');
      }
      FaceLibrary.init(ctx);
      const target: Target = await this.target(ctx, arg(argv, 2));
      this.requireDisplay(target);
      const built: BuiltFace = await this.buildFace(bgSpec, target);
      const d: FaceDesign = built.design;
      // 时间=显示/不显示 单独处理，其余交给 applyStyle
      let showTime: boolean = built.fromFace;
      const rest: string[] = [];
      const items: string[] = style.split(/[;；\n]/);
      for (let i = 0; i < items.length; i++) {
        const item: string = items[i].trim();
        if (item.length === 0) {
          continue;
        }
        const eq: number = item.search(/[=:：]/);
        const key: string = eq > 0 ? norm(item.substring(0, eq)) : '';
        if (['time', '时间', '显示时间', '叠加时间'].indexOf(key) >= 0) {
          const raw: string = norm(item.substring(eq + 1));
          const v: number = ['显示', 'show', '要', '叠加'].indexOf(raw) >= 0 ? 1 :
            (['不显示', 'hide', '隐藏', '不要', '不叠加'].indexOf(raw) >= 0 ? 0 : parseOnOff(raw));
          if (v < 0) {
            throw invalid(`bad time ${item}`, '时间要写成 时间=显示 或 时间=不显示。');
          }
          showTime = v === 1;
        } else {
          rest.push(item);
          showTime = true;
        }
      }
      style = rest.join(';');
      let done: string[] = [];
      if (style.length > 0) {
        try {
          done = applyStyle(d, style);
        } catch (e) {
          throw invalid(`bad style ${style}`, (e as Error).message);
        }
      }
      const frame: Uint16Array = built.canvas !== null ? built.canvas.px.slice() : backgroundFrame(d.background);
      const header: string = showTime ? clockHeader(d) : '';
      const r: DisplayResult = await DisplayService.putFrame(target.dev.ip, packFrame(frame), header);
      if (!r.ok()) {
        throw new Failure('ERR_CLOCK_REJECTED', `display ${r.code} ${r.error}`,
          r.code === 0 ? `连不上「${clockTitle(target.dev)}」，请确认手机和时钟连的是同一个 WiFi。` : `时钟没有显示（${r.code}），稍后再试一次。`);
      }
      const now = new Date();
      const shown: Uint16Array = showTime ? renderTimeOver(frame, d, `${two(now.getHours())}:${two(now.getMinutes())}`) : frame;
      const previewUri: string = FaceBuilder.writeOut(ctx, `显示_${Date.now()}.png`, await FaceBuilder.framePng(shown));
      const until = new Date(now.getTime() + SHOW_SECONDS * 1000);
      const notes: string[] = [`约 ${SHOW_SECONDS / 60} 分钟后（${two(until.getHours())}:${two(until.getMinutes())} 左右）时钟自动回到原来的表盘`,
        '没有保存，也没有替换时钟里的表盘'];
      if (this.inNight(target.cfg)) {
        notes.push('时钟现在处于夜间时段，夜间关屏或显示大字时钟时看不到这张画面');
      }
      const data: Record<string, Object> = {
        'clock': clockTitle(target.dev),
        'seconds': SHOW_SECONDS,
        'showTime': showTime,
        'changes': done,
        'preview': previewUri,
        'note': notes.join('；')
      };
      if (showTime) {
        data['timeArea'] = timeArea(d);
      }
      data[URIS_KEY] = [previewUri];
      return data;
    });
  }

  /** 停止临时显示，时钟马上恢复原表盘：arg1 时钟 */
  public async stopShowOnClock(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'stopShowOnClock', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const target: Target = await this.target(ctx, arg(argv, 0));
      this.requireDisplay(target);
      const r: DisplayResult = await DisplayService.stop(target.dev.ip);
      if (!r.ok()) {
        throw new Failure('ERR_CLOCK_REJECTED', `display stop ${r.code} ${r.error}`, `时钟没有响应（${r.code}），稍后再试一次。`);
      }
      const data: Record<string, Object> = {
        'clock': clockTitle(target.dev),
        'currentFace': faceTitle(target.cfg.clockFace),
        'note': '已恢复原来的表盘'
      };
      return data;
    });
  }

  /** 把「我的表盘」里的表盘导出成 .cwf 文件和预览图，授权给 Agent（比如发给朋友）：arg1 表盘名 */
  public async exportMyFace(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'exportMyFace', async (ctx: common.Context): Promise<Record<string, Object>> => {
      FaceLibrary.init(ctx);
      const f: LibraryFace = this.requireMine(arg(argv, 0));
      const bytes: Uint8Array = FaceLibrary.read(f.id);
      let face: DecodedFace;
      try {
        face = decodeFace(bytes);
      } catch (e) {
        throw new Failure('ERR_CLOCK_REJECTED', 'damaged', `「${f.name}」的文件已损坏，可以删掉它。`);
      }
      const previewUri: string = FaceBuilder.writeOut(ctx, `${f.name}.png`, await FaceBuilder.previewPng(face.design));
      const fileUri: string = FaceBuilder.writeOut(ctx, FaceLibrary.fileName(f.name), bytes);
      const data: Record<string, Object> = { 'face': f.name, 'preview': previewUri, 'file': fileUri };
      data[URIS_KEY] = [previewUri, fileUri];
      return data;
    });
  }

  // ======== 维护 ========

  /** 重启时钟：arg1 确认 yes，arg2 时钟 */
  public async restartClock(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'restartClock', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const t: Target = await this.target(ctx, arg(argv, 1));
      requireConfirm(arg(argv, 0), `要重启「${clockTitle(t.dev)}」，大约半分钟后恢复显示`);
      let note: string = '时钟正在重启，大约半分钟后恢复显示';
      try {
        await ClockService.restart(t.dev.ip);
      } catch (e) {
        // 固件先回 204 再重启，连接可能在收到响应前就断了
        note = '没收到时钟的回应，它可能已经在重启了，半分钟后看一下时钟';
      }
      const data: Record<string, Object> = { 'clock': clockTitle(t.dev), 'restarting': true, 'note': note };
      return data;
    });
  }

  /** 清除时钟的 WiFi 并重启进入配网：arg1 确认 yes，arg2 时钟 */
  public async eraseClockWifi(info: scriptManager.ArkTSScriptInfo, ...argv: string[]): Promise<void> {
    await this.run(info, 'eraseClockWifi', async (ctx: common.Context): Promise<Record<string, Object>> => {
      const t: Target = await this.target(ctx, arg(argv, 1));
      requireConfirm(arg(argv, 0),
        `要清除「${clockTitle(t.dev)}」保存的 WiFi，它会断网并进入配网模式，之后要在像素时钟 App 里重新配网`);
      try {
        await ClockService.erase(t.dev.ip);
      } catch (e) {
        // 和重启一样，连接可能先断
      }
      const data: Record<string, Object> = {
        'clock': clockTitle(t.dev),
        'erased': true,
        'note': '时钟已断开 WiFi 并进入配网模式，请打开像素时钟 App，点「新设备配网」重新连接'
      };
      return data;
    });
  }

  // ======== 内部 ========

  private async devices(ctx: common.Context): Promise<SavedDevice[]> {
    await DeviceStore.init(ctx);
    const all: SavedDevice[] = await DeviceStore.list(ctx);
    if (all.length === 0) {
      throw new Failure('ERR_NO_CLOCK', 'no saved clock',
        '像素时钟 App 里还没有时钟。可以让我查找局域网里的时钟并添加，或者打开 App 连接一台。');
    }
    return all;
  }

  /** 按名字、IP 或芯片编号找已保存的时钟（不联网）；空则用最近用过的那台 */
  private async findDevice(ctx: common.Context, query: string): Promise<SavedDevice> {
    const all: SavedDevice[] = await this.devices(ctx);
    if (query.length === 0) {
      return all[0];
    }
    const q: string = norm(query);
    let dev: SavedDevice | undefined = all.find((d: SavedDevice): boolean =>
      norm(clockTitle(d)) === q || d.ip === query.trim() || d.chipId === query.trim());
    if (dev === undefined) {
      dev = all.find((d: SavedDevice): boolean => norm(clockTitle(d)).includes(q) || d.ip.includes(query.trim()));
    }
    if (dev === undefined) {
      throw new Failure('ERR_CLOCK_NOT_FOUND', `no clock matches ${query}`,
        `没有找到「${query}」这台时钟。已保存的有：${all.map((d: SavedDevice): string => clockTitle(d)).join('、')}。`);
    }
    return dev;
  }

  /** 找到时钟并读出当前配置，连不上就报错 */
  private async target(ctx: common.Context, query: string): Promise<Target> {
    const found: SavedDevice = await this.findDevice(ctx, query);
    try {
      const cfg: ClockConfig = await ClockService.fetchConfig(found.ip);
      return new Target(found, cfg);
    } catch (e) {
      throw new Failure('ERR_OFFLINE', ClockService.errorText(e as BusinessError),
        `连不上「${clockTitle(found)}」，请确认手机和时钟连的是同一个 WiFi、时钟已开机。`);
    }
  }

  /** 写入后回读，返回时钟实际生效的配置 */
  private async write(t: Target, fields: SetField[]): Promise<ClockConfig> {
    await ClockService.apply(t.dev.ip, fields);
    return ClockService.fetchConfig(t.dev.ip);
  }

  /**
   * 解析背景：先看是不是像素文本、图片、纯色、渐变；再看是不是沿用我的表盘（myface:名字 或名字）或时钟里的（clock）。
   * 沿用已有表盘时，旧格式只取背景，样式从默认开始。
   */
  private async buildFace(bgSpec: string, target: Target): Promise<BuiltFace> {
    let canvas: PixelCanvas | null = null;
    try {
      canvas = await FaceBuilder.background(bgSpec);
    } catch (e) {
      throw invalid('bad background', (e as Error).message);
    }
    if (canvas !== null) {
      return new BuiltFace(new FaceDesign(), canvas, false);
    }
    const q: string = norm(bgSpec);
    let base: DecodedFace | null = null;
    if (['clock', '时钟', '时钟里的', '当前'].indexOf(q) >= 0) {
      base = await this.readSlot(target);
      if (base === null) {
        throw new Failure('ERR_NOT_FOUND', 'slot empty', '时钟里还没有保存自定义表盘，换一个背景吧。');
      }
    } else {
      const name: string = bgSpec.startsWith('myface:') ? bgSpec.substring(7) : bgSpec;
      const mine: LibraryFace = this.requireMine(name);
      base = decodeFace(FaceLibrary.read(mine.id));
    }
    if (!base.hasAppearance) {
      const d = new FaceDesign();
      d.background = base.design.background;
      return new BuiltFace(d, null, true);
    }
    return new BuiltFace(base.design, null, true);
  }

  private requireDisplay(t: Target): void {
    if (!firmwareAtLeast(t.cfg.version, DISPLAY_MIN_VERSION)) {
      throw new Failure('ERR_UNSUPPORTED', `firmware ${t.cfg.version}`,
        `这台时钟的固件是 v${t.cfg.version}，要 v${DISPLAY_MIN_VERSION} 以上才能临时显示画面，时钟会自动更新固件。`);
    }
  }

  /** 按手机时间看时钟是否在夜间时段且设置了夜间处理（关屏或大字时钟时外部画面看不到） */
  private inNight(c: ClockConfig): boolean {
    if (c.nightMode === 0) {
      return false;
    }
    const now = new Date();
    const m: number = now.getHours() * 60 + now.getMinutes();
    const start: number = c.nightStarth * 60 + c.nightStartm;
    const end: number = c.nightEndh * 60 + c.nightEndm;
    if (start === end) {
      return false;
    }
    return start < end ? (m >= start && m < end) : (m >= start || m < end);
  }

  private requireCustomFace(t: Target): void {
    if (!firmwareAtLeast(t.cfg.version, CUSTOM_FACE_MIN_VERSION)) {
      throw new Failure('ERR_UNSUPPORTED', `firmware ${t.cfg.version}`,
        `这台时钟的固件是 v${t.cfg.version}，要 v${CUSTOM_FACE_MIN_VERSION} 以上才能用自定义表盘，时钟会自动更新固件。`);
    }
  }

  /** 时钟里保存的表盘（和 replacement 不同、且没收藏过）先收进「我的表盘」，返回收藏用的名字；读不了就跳过 */
  private async backupSlot(t: Target, replacement: Uint8Array, name: string): Promise<string> {
    if (!firmwareAtLeast(t.cfg.version, SLOT_READ_MIN_VERSION)) {
      return '';
    }
    const r: SlotRead = await CustomFaceService.read(t.dev.ip);
    if (!r.ok() || FaceLibrary.findSame(r.bytes) !== null) {
      return '';
    }
    if (r.bytes.length === replacement.length && r.bytes.every((v: number, i: number): boolean => v === replacement[i])) {
      return '';
    }
    try {
      decodeFace(r.bytes);
      return FaceLibrary.add(r.bytes, name).name;
    } catch (e) {
      return '';
    }
  }

  /** 读时钟 28 号里保存的表盘；没有保存返回 null */
  private async readSlot(t: Target): Promise<DecodedFace | null> {
    if (!firmwareAtLeast(t.cfg.version, SLOT_READ_MIN_VERSION)) {
      throw new Failure('ERR_UNSUPPORTED', `firmware ${t.cfg.version}`,
        `这台时钟的固件是 v${t.cfg.version}，要 v${SLOT_READ_MIN_VERSION} 以上才能读取保存的表盘，时钟会自动更新固件。`);
    }
    const r: SlotRead = await CustomFaceService.read(t.dev.ip);
    if (r.code === 'read_empty') {
      return null;
    }
    if (r.code === 'read_upgrade') {
      throw new Failure('ERR_UNSUPPORTED', 'slot read 404', r.message());
    }
    if (r.code === 'failed') {
      throw new Failure('ERR_OFFLINE', 'slot read failed', `连不上「${clockTitle(t.dev)}」，请确认手机和时钟连的是同一个 WiFi。`);
    }
    if (!r.ok()) {
      throw new Failure('ERR_CLOCK_REJECTED', r.code, r.message());
    }
    try {
      return decodeFace(r.bytes);
    } catch (e) {
      throw new Failure('ERR_CLOCK_REJECTED', 'bad slot file', '时钟里保存的表盘文件读不出来，可以在像素时钟 App 里恢复默认后重新应用。');
    }
  }

  private matchMine(query: string): LibraryFace | null {
    const q: string = norm(query);
    const list: LibraryFace[] = FaceLibrary.list();
    const exact: LibraryFace | undefined = list.find((f: LibraryFace): boolean => norm(f.name) === q);
    if (exact !== undefined) {
      return exact;
    }
    const partial: LibraryFace[] = list.filter((f: LibraryFace): boolean => q.length >= 2 && norm(f.name).includes(q));
    return partial.length === 1 ? partial[0] : null;
  }

  private requireMine(query: string): LibraryFace {
    if (query.length === 0) {
      throw invalid('empty face', '是「我的表盘」里的哪一个？');
    }
    const f: LibraryFace | null = this.matchMine(query);
    if (f === null) {
      throw new Failure('ERR_NOT_FOUND', `no my face ${query}`,
        `「我的表盘」里没有叫「${query}」的表盘。现有：${FaceLibrary.list().map((x: LibraryFace): string => x.name).join('、')}。`);
    }
    return f;
  }

  /** 统一执行和回包：成功 code 0，失败 code -1，回包格式与 SKILL.md 一致 */
  private async run(info: scriptManager.ArkTSScriptInfo, name: string,
    body: (ctx: common.Context) => Promise<Record<string, Object>>): Promise<void> {
    let result: scriptManager.ExecuteResult;
    // 服务层的提示文字走资源文件，Skill 不经过 EntryAbility.onCreate，这里先初始化
    initI18n(info.context as common.Context);
    try {
      const raw: Record<string, Object> = await body(info.context as common.Context);
      const uris: Object | undefined = raw[URIS_KEY];
      const data: Record<string, Object> = {};
      Object.keys(raw).forEach((k: string) => {
        if (k !== URIS_KEY) {
          data[k] = raw[k];
        }
      });
      const payload: Record<string, Object> = {
        'type': 'result', 'status': 'success', 'appVersion': appVersion(), 'skillVersion': SKILL_VERSION, 'data': data
      };
      result = { code: 0, result: payload };
      if (uris !== undefined && Array.isArray(uris)) {
        result.uris = uris as string[];
        result.flags = wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION;
      }
    } catch (e) {
      let errCode: string = 'ERR_INTERNAL';
      let suggestion: string = '时钟没有回应，稍后再试试。';
      let errMsg: string = '';
      if (e instanceof Failure) {
        errCode = e.errCode;
        suggestion = e.suggestion;
        errMsg = e.message;
      } else {
        errMsg = ClockService.errorText(e as BusinessError);
      }
      const payload: Record<string, Object> = {
        'type': 'result',
        'status': 'failed',
        'appVersion': appVersion(),
        'skillVersion': SKILL_VERSION,
        'errCode': errCode,
        'errMsg': errMsg.length > 0 ? errMsg : errCode,
        'suggestion': suggestion
      };
      result = { code: -1, result: payload };
    }
    if (BuildProfile.DEBUG) {
      hilog.info(0x0001, 'ClockSkill', '%{public}s %{public}s', name, JSON.stringify(result.result));
    }
    try {
      await scriptManager.completeArkTSScriptInApp(info.context, info.requestCode, result);
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(0x0001, 'ClockSkill', 'completeArkTSScriptInApp failed, code: %{public}d', err.code);
    }
  }
}
