import { common, scriptManager, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import BuildProfile from 'BuildProfile';
import { ClockService } from '../service/ClockService';
import { DeviceStore, SavedDevice } from '../service/DeviceStore';
import { ClockConfig, SetField } from '../model/ClockConfig';
import { runDisplayProbe } from './DisplayProbe';

/**
 * 调试包专用：不经过小艺，直接调用 Skill 的方法，在真机上验证；结果由 ClockSkill 写进 hilog（tag ClockSkill）。
 *   hdc shell "aa start -b wilk.cp.next -a EntryAbility --ps skillFn setBrightness --ps skillArgs '[\"30\",\"\"]'"
 * skillArgs 是字符串数组的 JSON，和小艺传的 arg1、arg2… 一一对应。正式包（BuildProfile.DEBUG 为 false）里什么都不做。
 * 另有两个测试用的指令：__get 把默认时钟的原始配置写进日志，__set 按 'key=value' 原样写回（测完恢复用）。
 * __fps 测外部显示（固件 v4.5）的推帧速度，见 DisplayProbe。
 */
export async function runSkillDebug(ctx: common.UIAbilityContext, want: Want): Promise<void> {
  if (!BuildProfile.DEBUG || want.parameters === undefined) {
    return;
  }
  const fn: Object | undefined = want.parameters['skillFn'];
  if (typeof fn !== 'string' || fn.length === 0) {
    return;
  }
  let args: string[] = [];
  const raw: Object | undefined = want.parameters['skillArgs'];
  if (typeof raw === 'string' && raw.length > 0) {
    try {
      args = (JSON.parse(raw) as Array<Object>).map((v: Object): string => String(v));
    } catch (e) {
      hilog.warn(0x0001, 'ClockSkill', 'bad skillArgs: %{public}s', raw);
      return;
    }
  }
  if (fn === '__get' || fn === '__set') {
    await rawConfig(ctx, fn, args);
    return;
  }
  if (fn === '__fps') {
    await runDisplayProbe(ctx, args);
    return;
  }
  const info: scriptManager.ArkTSScriptInfo = { requestCode: `debug-${Date.now()}`, context: ctx };
  const mod = await import('../../../../skills/clockwise-plus-pixel-clock/scripts/ClockSkill');
  const skill = new mod.default();
  switch (fn) {
    case 'getAppInfo': await skill.getAppInfo(info, ...args); break;
    case 'listClocks': await skill.listClocks(info, ...args); break;
    case 'findClocks': await skill.findClocks(info, ...args); break;
    case 'addClock': await skill.addClock(info, ...args); break;
    case 'renameClock': await skill.renameClock(info, ...args); break;
    case 'removeClock': await skill.removeClock(info, ...args); break;
    case 'getClockStatus': await skill.getClockStatus(info, ...args); break;
    case 'setBrightness': await skill.setBrightness(info, ...args); break;
    case 'setBrightnessMode': await skill.setBrightnessMode(info, ...args); break;
    case 'setNightPolicy': await skill.setNightPolicy(info, ...args); break;
    case 'setNightStyle': await skill.setNightStyle(info, ...args); break;
    case 'readLightSensor': await skill.readLightSensor(info, ...args); break;
    case 'setTimeFormat': await skill.setTimeFormat(info, ...args); break;
    case 'setTimezone': await skill.setTimezone(info, ...args); break;
    case 'setRotation': await skill.setRotation(info, ...args); break;
    case 'setAdvanced': await skill.setAdvanced(info, ...args); break;
    case 'listFaces': await skill.listFaces(info, ...args); break;
    case 'switchFace': await skill.switchFace(info, ...args); break;
    case 'setAutoChange': await skill.setAutoChange(info, ...args); break;
    case 'setFaceRotation': await skill.setFaceRotation(info, ...args); break;
    case 'readCustomFace': await skill.readCustomFace(info, ...args); break;
    case 'styleCustomFace': await skill.styleCustomFace(info, ...args); break;
    case 'resetCustomFace': await skill.resetCustomFace(info, ...args); break;
    case 'renameMyFace': await skill.renameMyFace(info, ...args); break;
    case 'deleteMyFace': await skill.deleteMyFace(info, ...args); break;
    case 'getFaceOptions': await skill.getFaceOptions(info, ...args); break;
    case 'createCustomFace': await skill.createCustomFace(info, ...args); break;
    case 'exportMyFace': await skill.exportMyFace(info, ...args); break;
    case 'showOnClock': await skill.showOnClock(info, ...args); break;
    case 'stopShowOnClock': await skill.stopShowOnClock(info, ...args); break;
    case 'restartClock': await skill.restartClock(info, ...args); break;
    case 'eraseClockWifi': await skill.eraseClockWifi(info, ...args); break;
    default:
      hilog.warn(0x0001, 'ClockSkill', 'unknown skillFn: %{public}s', fn);
  }
}

async function rawConfig(ctx: common.UIAbilityContext, fn: string, args: string[]): Promise<void> {
  try {
    await DeviceStore.init(ctx);
    const dev: SavedDevice | null = await DeviceStore.latest(ctx);
    if (dev === null) {
      hilog.warn(0x0001, 'ClockSkill', '%{public}s no clock', fn);
      return;
    }
    if (fn === '__set') {
      const fields: SetField[] = [];
      for (let i = 0; i < args.length; i++) {
        const at: number = args[i].indexOf('=');
        if (at > 0) {
          fields.push(new SetField(args[i].substring(0, at), args[i].substring(at + 1)));
        }
      }
      await ClockService.apply(dev.ip, fields);
    }
    const c: ClockConfig = await ClockService.fetchConfig(dev.ip);
    hilog.info(0x0001, 'ClockSkill', '%{public}s %{public}s', fn, JSON.stringify(c));
  } catch (e) {
    hilog.warn(0x0001, 'ClockSkill', '%{public}s failed: %{public}s', fn, JSON.stringify(e));
  }
}
