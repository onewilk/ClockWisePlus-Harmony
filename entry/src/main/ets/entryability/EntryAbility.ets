import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { systemShare } from '@kit.ShareKit';
import { CwfFiles, INCOMING_CWF_KEY } from '../common/CwfFiles';
import { FaceLibrary } from '../service/FaceLibrary';

const TAG: string = 'ClockWise';
const DOMAIN: number = 0x0001;
const WINDOW_BG: string = '#0B0E14';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 界面只有深色一套配色，固定深色模式，状态栏文字也随之变成浅色
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setColorMode failed: %{public}s', JSON.stringify(e));
    }
    FaceLibrary.init(this.context);
    this.handleIncoming(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.handleIncoming(want);
  }

  /** 缓存文件尽量沿用原文件名（导入弹窗里显示），取不到或不像表盘文件时用 incoming_时间戳.cwf */
  private static cacheName(uri: string): string {
    let name: string = '';
    try {
      name = decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1));
    } catch (e) {
      name = '';
    }
    if (!name.toLowerCase().endsWith('.cwf') || name.length > 120 || name === 'editing.cwf') {
      return `incoming_${Date.now()}.cwf`;
    }
    return name;
  }

  /** 文件管理「打开方式」(viewData) 或系统分享 (sendData) 传来的 .cwf */
  private async handleIncoming(want: Want): Promise<void> {
    const uris: string[] = [];
    try {
      if (want.action === 'ohos.want.action.sendData') {
        const data: systemShare.SharedData = await systemShare.getSharedData(want);
        const records: systemShare.SharedRecord[] = data.getRecords();
        for (let i = 0; i < records.length; i++) {
          const u: string | undefined = records[i].uri;
          if (u !== undefined && u.length > 0) {
            uris.push(u);
          }
        }
      } else if (want.uri !== undefined && want.uri.length > 0) {
        uris.push(want.uri);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'parse incoming want failed: %{public}s', JSON.stringify(e));
    }
    if (uris.length === 0) {
      return;
    }
    try {
      // 其他应用给的读取授权可能是临时的，马上读出来存进缓存
      const bytes: Uint8Array = CwfFiles.read(uris[0]);
      const path: string = CwfFiles.writeCache(this.context, bytes, EntryAbility.cacheName(uris[0]));
      AppStorage.setOrCreate<string>(INCOMING_CWF_KEY, path);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'read incoming file failed: %{public}s', JSON.stringify(e));
      AppStorage.setOrCreate<string>(INCOMING_CWF_KEY, 'error');
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      // 状态栏和底部导航条区域露出的是窗口背景，和页面背景保持一致（要在 loadContent 之后设置才生效）
      try {
        const win: window.Window = windowStage.getMainWindowSync();
        win.setWindowBackgroundColor(WINDOW_BG);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'setWindowBackgroundColor failed: %{public}s', JSON.stringify(e));
      }
    });
  }
}
