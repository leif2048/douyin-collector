#!/bin/bash
# 把 SPM 编译产物打成 macOS .app bundle,然后启动
# 用法: ./build-app.sh [debug|release]   默认 debug
set -euo pipefail

CONFIG="${1:-debug}"

cd "$(dirname "$0")"

APP_NAME="DouyinCollector"
BUNDLE_ID="com.local.douyincollector"
DEST_DIR="$HOME/Applications"
APP_PATH="$DEST_DIR/${APP_NAME}.app"

echo "==> Building ($CONFIG)..."
swift build -c "$CONFIG"

BIN_PATH=".build/$CONFIG/$APP_NAME"
if [ ! -x "$BIN_PATH" ]; then
    echo "✗ Binary not found: $BIN_PATH" >&2
    exit 1
fi

# douyin_sign/ 不进仓库(逆向产物,有版权风险),从 ~/.leif/douyin-collector/douyin_sign/ 拷过来
SIGN_SRC="$HOME/.leif/douyin-collector/douyin_sign"
SIGN_DST="Sources/DouyinCollector/Resources/douyin_sign"
if [ ! -f "$SIGN_DST/sign_cli.js" ]; then
    if [ -d "$SIGN_SRC" ] && [ -f "$SIGN_SRC/sign_cli.js" ]; then
        echo "==> Restoring douyin_sign/ from $SIGN_SRC ..."
        rm -rf "$SIGN_DST"
        mkdir -p "$SIGN_DST"
        cp -R "$SIGN_SRC/." "$SIGN_DST/"
        chmod -R go-rwx "$SIGN_DST"
        echo "    + restored"
    else
        echo "⚠ $SIGN_DST 不完整且未找到 $SIGN_SRC,签名功能将不可用" >&2
    fi
fi

echo "==> Assembling bundle at $APP_PATH..."
rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS"
mkdir -p "$APP_PATH/Contents/Resources"

cp "$BIN_PATH" "$APP_PATH/Contents/MacOS/$APP_NAME"
cp "Sources/DouyinCollector/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"

# Python 桥接脚本 + Node.js 签名文件
if [ -f "Sources/DouyinCollector/Resources/douyin_api.py" ]; then
    cp "Sources/DouyinCollector/Resources/douyin_api.py" "$APP_PATH/Contents/Resources/douyin_api.py"
    echo "    + douyin_api.py"
fi
if [ -d "Sources/DouyinCollector/Resources/douyin_sign" ] && [ -f "Sources/DouyinCollector/Resources/douyin_sign/sign_cli.js" ]; then
    cp -r "Sources/DouyinCollector/Resources/douyin_sign" "$APP_PATH/Contents/Resources/douyin_sign"
    echo "    + douyin_sign/"
fi

# App icon (icon.icns)
if [ -f "Sources/DouyinCollector/Resources/icon.icns" ]; then
    cp "Sources/DouyinCollector/Resources/icon.icns" "$APP_PATH/Contents/Resources/icon.icns"
    echo "    + icon.icns"
else
    echo "    ⚠ icon.icns 不存在,运行 ./tools/generate-icon.sh 生成"
fi

# PkgInfo: 8 bytes,告诉 Finder 这是 APPL(application)
printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

# Code sign(防止 Gatekeeper 拦截 SPM 编译的 Mach-O)
echo "==> Ad-hoc signing..."
codesign --force --deep --sign - "$APP_PATH" 2>&1 | sed 's/^/    /'

echo "==> Launching..."
open "$APP_PATH"

echo ""
echo "✓ Done. App should appear in Dock momentarily."
echo "  Bundle: $APP_PATH"