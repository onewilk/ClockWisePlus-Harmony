import { UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { WebParam } from '../model/Route';
import { tr } from './I18n';

/**
 * 页面里常用的几个操作，统一走 UIContext（全局 router / promptAction / getContext 已弃用）。
 */
export class Ui {
  static toast(ui: UIContext, msg: string, duration: number = 2000): void {
    try {
      ui.getPromptAction().showToast({ message: msg, duration: duration });
    } catch (e) {
      // 页面已销毁时忽略
    }
  }

  static push(ui: UIContext, url: string, params?: Object): void {
    ui.getRouter().pushUrl({ url: url, params: params }).catch(() => {
      // 页面栈满等异常，忽略
    });
  }

  static back(ui: UIContext): void {
    ui.getRouter().back();
  }

  static params(ui: UIContext): Object | undefined {
    const p: Object = ui.getRouter().getParams();
    return p === null ? undefined : p;
  }

  static abilityContext(ui: UIContext): common.UIAbilityContext {
    return ui.getHostContext() as common.UIAbilityContext;
  }

  /**
   * 在应用内的网页页面（DeviceWebPage）打开外部网页。应用里看网页都走这里；
   * 网页页面右上角保留「浏览器打开」，由用户自己选择。
   */
  static openWeb(ui: UIContext, url: string, title: string): void {
    Ui.push(ui, 'pages/DeviceWebPage', new WebParam(url, title, tr('web_fail_hint')));
  }

  /** 网页里点到的非网页链接（mailto:、tel:、其他应用的链接）交给系统处理 */
  static openExternal(ui: UIContext, url: string): void {
    try {
      Ui.abilityContext(ui).openLink(url, { appLinkingOnly: false }).catch(() => {
        Ui.toast(ui, tr('common_no_app_for_link'));
      });
    } catch (e) {
      Ui.toast(ui, tr('common_no_app_for_link'));
    }
  }

  /** 用系统浏览器打开网页：只给网页页面右上角的「浏览器打开」用，其他地方用 openWeb */
  static openUrl(ui: UIContext, url: string): void {
    try {
      Ui.abilityContext(ui).openLink(url, { appLinkingOnly: false }).catch(() => {
        Ui.toast(ui, tr('common_browser_failed'));
      });
    } catch (e) {
      Ui.toast(ui, tr('common_browser_failed'));
    }
  }
}
