import { common } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * 多语言：只提供简体中文和英文。界面文字都在 resources/<语言>/element/strings_*.json 里，代码里用 tr('键名', 参数...) 取。
 * - base = English（兜底，其他语言的系统也显示英文），zh_CN = 简体中文
 * - 占位符一律用 %s，参数先转成字符串再传
 * - 跟随系统语言，App 里不单独设置；系统语言在运行中变了，EntryAbility 会重新加载首页
 * - 模块顶层的常量在 initI18n 之前就会求值，所以带文字的选项都写成函数，用到时再取
 * - 检查中英键是否一致：python3 tools/i18n_check.py
 */

let manager: resourceManager.ResourceManager | null = null;

/** EntryAbility.onCreate 和小艺 Skill 入口各调一次 */
export function initI18n(ctx: common.Context): void {
  manager = ctx.resourceManager;
}

export function tr(name: string, ...args: string[]): string {
  if (manager === null) {
    return name;
  }
  try {
    return args.length > 0 ? manager.getStringByNameSync(name, ...args) : manager.getStringByNameSync(name);
  } catch (e) {
    hilog.warn(0x0001, 'ClockWise', 'missing string: %{public}s', name);
    return name;
  }
}
