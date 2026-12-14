#!/usr/bin/env bash
# 纯逻辑单元测试：时区偏移 / POSIX 生成与校验、保存前校验、差量提交、RGB565、地址校验、小艺 Skill 参数解析、手绘像素画、外部显示与时钟动画。
# 用 DevEco 自带的 node 和 typescript 编译后运行，不需要模拟器。
# 用法：./tools/logic_test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEVECO="${DEVECO_HOME:-/Applications/DevEco-Studio.app}/Contents"
NODE="$DEVECO/tools/node/bin/node"
TSC="$DEVECO/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript/bin/tsc"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/model" "$TMP/service"
# 多语言取字符串依赖系统资源，测试里换成直接返回键名的桩
mkdir -p "$TMP/common"
printf '%s\n' 'export function tr(name: string, ...args: string[]): string { return name; }' > "$TMP/common/I18n.ts"
cp "$ROOT/entry/src/main/ets/model/ClockConfig.ets" "$TMP/model/ClockConfig.ts"
# 小艺 Skill 的参数解析，依赖表盘列表和 .cwf 编解码
sed -e 's#\.\./\.\./\.\./src/main/ets/model/#./#' "$ROOT/entry/skills/clockwise-plus-pixel-clock/scripts/SkillArgs.ets" > "$TMP/model/SkillArgs.ts"
cp "$ROOT/entry/src/main/ets/model/Faces.ets" "$TMP/model/Faces.ts"
cp "$ROOT/entry/src/main/ets/model/CustomFace.ets" "$TMP/model/CustomFace.ts"
cp "$ROOT/entry/src/main/ets/model/PixelArt.ets" "$TMP/model/PixelArt.ts"
cp "$ROOT/entry/src/main/ets/model/DisplayFrame.ets" "$TMP/model/DisplayFrame.ts"
cp "$ROOT/entry/src/main/ets/service/ConfigDiff.ets" "$TMP/service/ConfigDiff.ts"
# ClockService 只测纯函数 isValidHost，把 HTTP 依赖替换成空实现
sed -e "s#import { BusinessError } from '@kit.BasicServicesKit';#interface BusinessError { code: number; message: string; }#" \
  -e "s#import { ClockHttp, HttpResult } from './ClockHttp';#class HttpResult { code = 0; header: Record<string, string> = {}; ok() { return true; } } const ClockHttp: any = {};#" \
  "$ROOT/entry/src/main/ets/service/ClockService.ets" > "$TMP/service/ClockService.ts"
cp "$ROOT/tools/logic_test.ts" "$TMP/test.ts"
"$NODE" "$TSC" --target es2020 --module commonjs --outDir "$TMP/out" --skipLibCheck "$TMP/test.ts"
"$NODE" "$TMP/out/test.js"
