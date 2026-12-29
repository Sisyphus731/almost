#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
    SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
else
    SDK_PATH="$(xcrun --show-sdk-path)"
fi
APP_NAME="almost"
BUNDLE_ID="com.sisyphus731.almost"
APP_VERSION="$(sed -nE 's/.*appShortVersion[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$PROJECT_DIR/Sources/almost/Core/FeatureToggles.swift" | head -n 1)"
if [[ -z "$APP_VERSION" ]]; then
    echo "Error: Failed to extract appShortVersion from Sources/almost/Core/FeatureToggles.swift" >&2
    exit 1
fi
BUILD_OUT_DIR="$PROJECT_DIR/build"
FINAL_APP_PATH="$BUILD_OUT_DIR/$APP_NAME.app"
INSTALL_APP_PATH="/Applications/$APP_NAME.app"

INSTALL_TO_APPLICATIONS=0
for arg in "$@"; do
    case "$arg" in
        --install)
            INSTALL_TO_APPLICATIONS=1
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            echo "Usage: $0 [--install]" >&2
            exit 1
            ;;
    esac
done

STAGE_DIR="$(mktemp -d /tmp/almost-stage.XXXXXX)"
cleanup() {
    if [[ -n "${STAGE_DIR:-}" && -d "$STAGE_DIR" ]]; then
        rm -rf "$STAGE_DIR"
    fi
}
trap cleanup EXIT INT TERM HUP

echo "▸ [1/5] Building $APP_NAME v${APP_VERSION} (release)..."
SDKROOT="$SDK_PATH" swift build -c release --package-path "$PROJECT_DIR"

BIN_DIR="$(SDKROOT="$SDK_PATH" swift build -c release --package-path "$PROJECT_DIR" --show-bin-path)"
EXECUTABLE_PATH="$BIN_DIR/$APP_NAME"

if [[ ! -f "$EXECUTABLE_PATH" ]]; then
    echo "Error: Built executable not found at $EXECUTABLE_PATH" >&2
    exit 1
fi

echo "▸ [2/5] Generating Liquid Glass AppIcon.icns..."
STAGED_ICNS="$STAGE_DIR/AppIcon.icns"
SDKROOT="$SDK_PATH" swift "$PROJECT_DIR/scripts/generate-icon.swift" "$STAGED_ICNS"

echo "▸ [3/5] Assembling $APP_NAME.app in temporary staging directory ($STAGE_DIR)..."
STAGED_APP="$STAGE_DIR/$APP_NAME.app"
mkdir -p "$STAGED_APP/Contents/MacOS"
mkdir -p "$STAGED_APP/Contents/Resources"

cp "$EXECUTABLE_PATH" "$STAGED_APP/Contents/MacOS/$APP_NAME"
chmod +x "$STAGED_APP/Contents/MacOS/$APP_NAME"
cp "$STAGED_ICNS" "$STAGED_APP/Contents/Resources/AppIcon.icns"

SHUTTER_SOUNDS_SRC="$PROJECT_DIR/Sources/almost/Resources/ShutterSounds"
if [[ -d "$SHUTTER_SOUNDS_SRC" ]]; then
    mkdir -p "$STAGED_APP/Contents/Resources/ShutterSounds"
    cp "$SHUTTER_SOUNDS_SRC"/*.wav "$STAGED_APP/Contents/Resources/ShutterSounds/"
fi

cat > "$STAGED_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSAccessibilityUsageDescription</key>
    <string>almost 需要「辅助功能」权限以支持键盘屏幕清洁模式防误触拦截及 Dock 窗口悬停感知。</string>
    <key>NSInputMonitoringUsageDescription</key>
    <string>almost 需要「输入监控」权限以监听连按 6 次 Command 键安全解除清洁模式。</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>almost 需要「屏幕录制」权限以在鼠标悬停 Dock 图标时实时渲染应用窗口高清预览缩略图。</string>
</dict>
</plist>
EOF

echo -n "APPL????" > "$STAGED_APP/Contents/PkgInfo"

echo "▸ [4/5] Stripping extended attributes and signing $APP_NAME.app in /tmp..."
chmod +x "$PROJECT_DIR/scripts/setup-signing.sh"
SIGN_IDENTITY="-"
if /bin/zsh "$PROJECT_DIR/scripts/setup-signing.sh"; then
    security unlock-keychain -p "almost-signing" "$HOME/Library/Keychains/almost-signing.keychain-db" 2>/dev/null || true
    SIGN_IDENTITY="Almost Local Signing"
fi

xattr -cr "$STAGED_APP"
/usr/bin/codesign --force --deep --strip-disallowed-xattrs --sign "$SIGN_IDENTITY" "$STAGED_APP"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$STAGED_APP"

echo "▸ [5/5] Copying signed bundle to $FINAL_APP_PATH..."
mkdir -p "$BUILD_OUT_DIR"
rm -rf "$FINAL_APP_PATH"
ditto --noextattr "$STAGED_APP" "$FINAL_APP_PATH"
cp "$STAGED_ICNS" "$BUILD_OUT_DIR/AppIcon.icns"

if [[ "$INSTALL_TO_APPLICATIONS" -eq 1 ]]; then
    echo "▸ Installing $APP_NAME.app to $INSTALL_APP_PATH..."
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
        echo "  ↳ Quitting running $APP_NAME.app instance before updating bundle..."
        osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
        for _ in {1..15}; do
            pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
            sleep 0.1
        done
        if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
            pkill -TERM -x "$APP_NAME" >/dev/null 2>&1 || true
            sleep 0.2
        fi
    fi
    rm -rf "$INSTALL_APP_PATH"
    ditto --noextattr "$STAGED_APP" "$INSTALL_APP_PATH"
    xattr -cr "$INSTALL_APP_PATH"
    /usr/bin/codesign --force --deep --strip-disallowed-xattrs --sign "$SIGN_IDENTITY" "$INSTALL_APP_PATH"
    /usr/bin/codesign --verify --deep --strict --verbose=2 "$INSTALL_APP_PATH"
    echo "✓ Installed and verified at $INSTALL_APP_PATH (signed with '$SIGN_IDENTITY')"
fi

echo "✓ Build complete: $FINAL_APP_PATH"
