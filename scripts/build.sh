#!/usr/bin/env bash
# 命令行构建脚本（用 DevEco Studio 打开工程也能直接构建运行，本脚本给命令行/CI 用）。
# 复用 DevEco Studio 自带的 hvigor、node、JBR 和 SDK，不需要联网。
#
# 用法：
#   ./scripts/build.sh                         # debug HAP
#   ./scripts/build.sh default release         # release HAP
#   TASK=assembleApp ./scripts/build.sh default release      # 提审用的 .app（需先在本地配好发布签名）
#
# DevEco 不在默认位置时，用 DEVECO_HOME 指定 .app 路径（macOS）或安装目录（Windows）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRODUCT="${1:-default}"
MODE="${2:-debug}"
TASK="${TASK:-assembleHap}"

if [ -n "${DEVECO_HOME:-}" ]; then
  BASE="$DEVECO_HOME"
elif [ -d "/Applications/DevEco-Studio.app" ]; then
  BASE="/Applications/DevEco-Studio.app"
else
  BASE="/c/Program Files/Huawei/DevEco Studio"
fi
# macOS 的 .app 包里实际内容在 Contents 下
[ -d "$BASE/Contents/tools" ] && BASE="$BASE/Contents"
if [ ! -d "$BASE/tools/hvigor" ]; then
  echo "找不到 DevEco Studio：$BASE"
  echo "请通过环境变量 DEVECO_HOME 指定安装位置"
  exit 1
fi

JBR="$BASE/jbr"
[ -d "$JBR/Contents/Home" ] && JBR="$JBR/Contents/Home"
export PATH="$JBR/bin:$BASE/tools/node/bin:$BASE/tools/node:$PATH"
export DEVECO_SDK_HOME="$BASE/sdk"

cd "$ROOT"
echo "→ hvigor $TASK  product=$PRODUCT  buildMode=$MODE"
"$BASE/tools/hvigor/bin/hvigorw" "$TASK" -p product="$PRODUCT" -p buildMode="$MODE" --no-daemon
find "$ROOT/entry/build/$PRODUCT/outputs" "$ROOT/build/outputs" -maxdepth 3 \( -name "*.hap" -o -name "*.app" \) 2>/dev/null || true
