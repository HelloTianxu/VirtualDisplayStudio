#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="VirtualDisplayStudio"
APP_BUNDLE_DIST="$ROOT_DIR/dist/${APP_NAME}.app"
INSTALL_APP="/Applications/${APP_NAME}.app"
INSTALL_CLI="/opt/homebrew/bin/vdctl"

echo "==> [1/4] 编译 Release 版本 (${APP_NAME} + vdctl)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
APP_BIN="$BIN_DIR/${APP_NAME}"
CLI_BIN="$BIN_DIR/vdctl"

echo "==> [2/4] 组装 macOS .app 应用包..."
rm -rf "$APP_BUNDLE_DIST"
mkdir -p "$APP_BUNDLE_DIST/Contents/MacOS" "$APP_BUNDLE_DIST/Contents/Resources"
cp "$APP_BIN" "$APP_BUNDLE_DIST/Contents/MacOS/${APP_NAME}"
cp "$CLI_BIN" "$APP_BUNDLE_DIST/Contents/MacOS/vdctl"
chmod +x "$APP_BUNDLE_DIST/Contents/MacOS/${APP_NAME}" "$APP_BUNDLE_DIST/Contents/MacOS/vdctl"

cat > "$APP_BUNDLE_DIST/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>VirtualDisplayStudio</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.virtualdisplaystudio</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>VirtualDisplay Studio</string>
    <key>CFBundleDisplayName</key>
    <string>VirtualDisplay Studio</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> [3/4] Ad-hoc 代码签名..."
codesign --force --deep --sign - "$APP_BUNDLE_DIST"

echo "==> [4/4] 安装到 /Applications 与 CLI PATH..."
if [[ "${SKIP_INSTALL:-0}" != "1" ]]; then
    rm -rf "$INSTALL_APP"
    cp -R "$APP_BUNDLE_DIST" "$INSTALL_APP"
    if [[ -d "/opt/homebrew/bin" ]]; then
        ln -sf "$INSTALL_APP/Contents/MacOS/vdctl" "$INSTALL_CLI"
        echo "    CLI 已链接: $INSTALL_CLI"
    elif [[ -d "/usr/local/bin" ]]; then
        ln -sf "$INSTALL_APP/Contents/MacOS/vdctl" "/usr/local/bin/vdctl"
        echo "    CLI 已链接: /usr/local/bin/vdctl"
    fi
    echo "    App 已安装: $INSTALL_APP"
fi

echo "==> 构建完成！"
