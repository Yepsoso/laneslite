#!/usr/bin/env bash
# 在 Mac 上把 SwiftPM 可执行文件包成 LanesLite.app 并签名。
# 用法：
#   ./Scripts/build-app.sh                 # ad-hoc 签名（每次重编后都要重新授权辅助功能）
#   SIGN_IDENTITY="LanesLite Dev" ./Scripts/build-app.sh   # 用钥匙串里的自签证书，授权能保留
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "$(uname)" == "Darwin" ]] || { echo "只能在 macOS 上运行"; exit 1; }

CONFIG="${CONFIG:-release}"
# 本包没有外部依赖或构建插件。缓存留在项目内，兼容只允许项目目录写入的构建环境。
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/clang-cache}"
BUILD_ARGS=(--disable-sandbox --cache-path "$PWD/.build/cache" --config-path "$PWD/.build/config" --security-path "$PWD/.build/security")
swift build "${BUILD_ARGS[@]}" -debug-info-format none -c "$CONFIG"
BIN="$(swift build "${BUILD_ARGS[@]}" -debug-info-format none -c "$CONFIG" --show-bin-path)/LanesLite"

APP="build/LanesLite.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/LanesLite"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [ -z "${SIGN_IDENTITY:-}" ] && security find-certificate -c "LanesLite Dev" >/dev/null 2>&1; then SIGN_IDENTITY="LanesLite Dev"; fi
IDENTITY="${SIGN_IDENTITY:--}"
codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
codesign --verify --verbose "$APP"
echo "✅ 已生成 ${APP}（签名身份：${IDENTITY}）"
echo "运行：open $APP   或拷到 /Applications 后再打开"
