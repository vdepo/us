#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/us.app"

cd "$ROOT_DIR"

# CLT macOS 27.3 SDK turns @State into SwiftUIMacros.StateMacro, whose plugin
# is only bundled in full Xcode. Fall back to MacOSX26.5.sdk when building with CLT.
if [ -z "${SDKROOT:-}" ]; then
    CLT_26_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    if [ -d "$CLT_26_SDK" ] && ! xcodebuild -version >/dev/null 2>&1; then
        export SDKROOT="$CLT_26_SDK"
    fi
fi

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
BIN_PATH="$BIN_DIR/us"

if [ -z "${APP_VERSION:-}" ]; then
    GIT_TAG="$(git -C "$ROOT_DIR/.." describe --tags --abbrev=0 2>/dev/null || true)"
    APP_VERSION="${GIT_TAG#v}"
    if [ -z "$APP_VERSION" ]; then
        APP_VERSION="0.0.0"
    fi
fi
APP_BUILD="${APP_BUILD:-$APP_VERSION}"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/Frameworks"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/us"
chmod +x "$APP_DIR/Contents/MacOS/us"

# SwiftPM stamps LC_BUILD_VERSION sdk=15.0 from Package.swift platforms(.v15),
# which forces macOS 26/27 into macOS 15 compatibility mode (legacy traffic lights/chrome).
# Stamp the actual SDK version when building with macOS 26+ SDK while keeping minos=15.0.
SDK_VER="$(xcrun --show-sdk-version 2>/dev/null || true)"
SDK_MAJOR="${SDK_VER%%.*}"
if [ -n "$SDK_MAJOR" ] && [ "$SDK_MAJOR" -ge 26 ] 2>/dev/null && command -v vtool >/dev/null 2>&1; then
    vtool -set-build-version macos 15.0 "$SDK_VER" -replace \
        -output "$APP_DIR/Contents/MacOS/us" "$APP_DIR/Contents/MacOS/us"
fi

SPARKLE_FRAMEWORK=""
if [ -d "$BIN_DIR/Sparkle.framework" ]; then
    SPARKLE_FRAMEWORK="$BIN_DIR/Sparkle.framework"
else
    SPARKLE_FRAMEWORK="$(find "$ROOT_DIR/.build" -path "*macos*/Sparkle.framework" -type d 2>/dev/null | head -n 1 || true)"
fi
if [ -z "$SPARKLE_FRAMEWORK" ] || [ ! -d "$SPARKLE_FRAMEWORK" ]; then
    echo "Missing Sparkle.framework in SwiftPM build output" >&2
    exit 1
fi
ditto "$SPARKLE_FRAMEWORK" "$APP_DIR/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_DIR/Contents/MacOS/us" 2>/dev/null || true

if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
if [ -d "$ROOT_DIR/Resources/Icons" ]; then
    mkdir -p "$APP_DIR/Contents/Resources/Icons"
    cp "$ROOT_DIR/Resources/Icons/"*.png "$APP_DIR/Contents/Resources/Icons/"
fi

BRIDGE_JS="$ROOT_DIR/../shared/direct_site_bridge.js"
if [ ! -f "$BRIDGE_JS" ]; then
    echo "Missing shared bridge script: $BRIDGE_JS" >&2
    exit 1
fi
cp "$BRIDGE_JS" "$APP_DIR/Contents/Resources/direct_site_bridge.js"

cat > "$APP_DIR/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleExecutable</key>
    <string>us</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>dev.uswatch.us</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>us</string>
    <key>CFBundleDisplayName</key>
    <string>us</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_BUILD}</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>SUFeedURL</key>
    <string>https://github.com/vdepo/us/releases/latest/download/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string>+5ZgIJTzcm83BdZIVLrcdO5d8RRrl/l2bNzLuaaI39A=</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR"
echo "Built: $APP_DIR (version ${APP_VERSION}, build ${APP_BUILD})"
file "$APP_DIR/Contents/MacOS/us"
