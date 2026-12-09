#!/usr/bin/env bash
# 自定义表盘兼容性测试：把 model/CustomFace.ets 和时钟固件的编辑器脚本放在一起跑同样的输入，
# 逐字节比对 .cwf 编码、照片量化、字体顺序，逐像素比对 2400 帧预览（含动画和翻页）。
# 时钟编辑器脚本从 topyuan.top 下载，需要联网。用法：./tools/cwf_compat_test.sh [本地 js 文件]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEVECO="${DEVECO_HOME:-/Applications/DevEco-Studio.app}/Contents"
NODE="$DEVECO/tools/node/bin/node"
TSC="$DEVECO/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript/bin/tsc"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
JS="${1:-}"
if [ -z "$JS" ]; then
  JS="$TMP/custom-clockface-v1.js"
  curl -sfL -m 30 -o "$JS" https://topyuan.top/clock/custom-clockface-v1.js
fi
python3 "$ROOT/tools/cwf_extract_reference.py" "$JS" "$TMP/orig.js"
# 多语言取字符串依赖系统资源，测试里换成直接返回键名的桩
printf '%s\n' 'export function tr(name: string, ...args: string[]): string { return name; }' > "$TMP/I18n.ts"
sed -e "s#from '../common/I18n'#from './I18n'#" "$ROOT/entry/src/main/ets/model/CustomFace.ets" > "$TMP/CustomFace.ts"
cp "$ROOT/tools/cwf_compat_test.ts" "$TMP/cmp.ts"
"$NODE" "$TSC" --target es2020 --module commonjs --outDir "$TMP/out" --skipLibCheck --downlevelIteration "$TMP/CustomFace.ts" "$TMP/cmp.ts"
cp "$TMP/orig.js" "$TMP/out/"
"$NODE" "$TMP/out/cmp.js"
