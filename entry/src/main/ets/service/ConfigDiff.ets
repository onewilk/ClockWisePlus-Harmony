import { ClockConfig, SetField } from '../model/ClockConfig';

/**
 * 只提交发生变化的字段。
 * 固件支持部分更新，这样既能减少写入量，也能避免把只读字段一起发过去。
 * 注意：autoBright / 时区三件套是"组合字段"，任一变化就要整组提交。
 */
export class ConfigDiff {
  static build(a: ClockConfig, b: ClockConfig): SetField[] {
    const out: SetField[] = [];

    if (a.displayBright !== b.displayBright) {
      out.push(new SetField('displayBright', `${b.displayBright}`));
    }
    if (a.brightMethod !== b.brightMethod) {
      out.push(new SetField('brightMethod', `${b.brightMethod}`));
    }
    if (a.autoBrightMin !== b.autoBrightMin || a.autoBrightMax !== b.autoBrightMax) {
      const min: string = ConfigDiff.pad4(b.autoBrightMin);
      const max: string = ConfigDiff.pad4(b.autoBrightMax);
      out.push(new SetField('autoBright', `${min},${max}`));
    }
    if (a.nightLevel !== b.nightLevel) {
      out.push(new SetField('nightLevel', `${b.nightLevel}`));
    }
    if (a.nightStarth !== b.nightStarth) {
      out.push(new SetField('nightStarth', `${b.nightStarth}`));
    }
    if (a.nightStartm !== b.nightStartm) {
      out.push(new SetField('nightStartm', `${b.nightStartm}`));
    }
    if (a.nightEndh !== b.nightEndh) {
      out.push(new SetField('nightEndh', `${b.nightEndh}`));
    }
    if (a.nightEndm !== b.nightEndm) {
      out.push(new SetField('nightEndm', `${b.nightEndm}`));
    }
    if (a.nightMode !== b.nightMode) {
      out.push(new SetField('nightMode', `${b.nightMode}`));
    }
    if (a.superColor !== b.superColor) {
      out.push(new SetField('superColor', `${b.superColor}`));
    }
    if (a.use24hFormat !== b.use24hFormat) {
      out.push(new SetField('use24hFormat', `${b.use24hFormat}`));
    }
    if (a.ntpServer !== b.ntpServer) {
      out.push(new SetField('ntpServer', b.ntpServer));
    }
    if (a.ntpFailRestart !== b.ntpFailRestart) {
      out.push(new SetField('ntpFailRestart', `${b.ntpFailRestart}`));
    }
    if (a.timemode !== b.timemode || a.sqtext !== b.sqtext || a.posix !== b.posix) {
      out.push(new SetField('timemode', `${b.timemode}`));
      out.push(new SetField('sqtext', b.sqtext));
      out.push(new SetField('posix', b.posix));
    }
    if (a.clockFace !== b.clockFace) {
      out.push(new SetField('clockFace', `${b.clockFace}`));
    }
    if (a.displayRotation !== b.displayRotation) {
      out.push(new SetField('displayRotation', `${b.displayRotation}`));
    }
    if (a.autoChange !== b.autoChange) {
      out.push(new SetField('autoChange', `${b.autoChange}`));
    }
    if (a.autoInterval !== b.autoInterval) {
      out.push(new SetField('autoInterval', `${b.autoInterval}`));
    }
    if (a.faceControl !== b.faceControl) {
      out.push(new SetField('faceControl', b.faceControl));
    }
    if (a.specialLed !== b.specialLed) {
      out.push(new SetField('specialLed', `${b.specialLed}`));
    }
    if (a.reversePhase !== b.reversePhase) {
      out.push(new SetField('reversePhase', `${b.reversePhase}`));
    }
    if (a.language !== b.language) {
      out.push(new SetField('language', `${b.language}`));
    }
    return out;
  }

  private static pad4(n: number): string {
    let s: string = `${Math.round(n)}`;
    while (s.length < 4) {
      s = '0' + s;
    }
    return s;
  }
}
