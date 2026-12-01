#!/usr/bin/env bash
# Assemble an app without installing or launching it.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-debug}"
VERSION="${VERSION:-0.2.8}"
BUILD_NUMBER="${BUILD_NUMBER:-11}"
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}"
APP_VARIANT="${APP_VARIANT:-release}"
case "$APP_VARIANT" in
    release)
        APP_NAME="KeymapShift"
        APP_BUNDLE_ID="com.dmvishnyak.typeswitch"
        ;;
    development)
        APP_NAME="KeymapShift Dev"
        APP_BUNDLE_ID="com.dmvishnyak.typeswitch.dev"
        ;;
    *) echo 'APP_VARIANT must be release or development.' >&2; exit 1 ;;
esac
APP_PATH="$ROOT_DIR/.build/$APP_NAME.app"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo 'VERSION must be X.Y.Z and BUILD_NUMBER must be a positive integer.' >&2
    exit 1
fi
if [[ "$CONFIGURATION" != debug && "$CONFIGURATION" != release ]]; then
    echo 'CONFIGURATION must be debug or release.' >&2
    exit 1
fi

BUILD_ARGS=(--configuration "$CONFIGURATION" --product KeymapShift)
if [[ "${BUILD_UNIVERSAL:-0}" == 1 ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi
cd "$ROOT_DIR"
swift build "${BUILD_ARGS[@]}"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
test -d "$BIN_DIR/KeymapShift_KeymapShiftApp.bundle"

rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources/Legal/docs"
SPARKLE_PACKAGE="$ROOT_DIR/.build/artifacts/sparkle/Sparkle"
FRAMEWORK="$APP_PATH/Contents/Frameworks/Sparkle.framework"
mkdir -p "$APP_PATH/Contents/Frameworks"
ditto "$SPARKLE_PACKAGE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$FRAMEWORK"
cp "$BIN_DIR/KeymapShift" "$APP_PATH/Contents/MacOS/KeymapShift"
chmod +x "$APP_PATH/Contents/MacOS/KeymapShift"
install_name_tool -add_rpath '@executable_path/../Frameworks' "$APP_PATH/Contents/MacOS/KeymapShift"
ditto "$BIN_DIR/KeymapShift_KeymapShiftApp.bundle" "$APP_PATH/Contents/Resources/KeymapShift_KeymapShiftApp.bundle"
cp "$ROOT_DIR/Sources/KeymapShiftApp/Resources/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/LICENSE" "$APP_PATH/Contents/Resources/Legal/LICENSE"
cp "$ROOT_DIR/docs/third-party-notices.md" "$APP_PATH/Contents/Resources/Legal/docs/third-party-notices.md"
ditto "$ROOT_DIR/LICENSES" "$APP_PATH/Contents/Resources/Legal/LICENSES"
cat > "$APP_PATH/Contents/Resources/Legal/SOURCE.txt" <<SOURCE
KeymapShift $VERSION (build $BUILD_NUMBER, $CONFIGURATION configuration)
Source, bundled dictionary inputs, transformation scripts, and license notices:
https://github.com/ywdagency/keymapshift
Release source: https://github.com/ywdagency/keymapshift/tree/v$VERSION
Release tags become available after publication.
Build revision: $(git rev-parse HEAD)
SOURCE

cat > "$APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>KeymapShift</string>
    <key>CFBundleIdentifier</key><string>$APP_BUNDLE_ID</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 KeymapShift contributors.</string>
</dict></plist>
PLIST
printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"
if [[ "$APP_VARIANT" == release && "${SIGN_FOR_DISTRIBUTION:-0}" == 1 ]]; then
    INFO="$APP_PATH/Contents/Info.plist"
    PUBLIC_KEY="$(cat "$ROOT_DIR/scripts/lib/sparkle-public-key.txt")"
    [[ "$PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]
    plutil -insert SUFeedURL -string 'https://github.com/ywdagency/keymapshift/releases/latest/download/appcast.xml' "$INFO"
    plutil -insert SUPublicEDKey -string "$PUBLIC_KEY" "$INFO"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$INFO"
    plutil -insert SURequireSignedFeed -bool YES "$INFO"
    plutil -insert SUAutomaticallyUpdate -bool YES "$INFO"
    plutil -insert SUScheduledCheckInterval -integer 3600 "$INFO"
fi
plutil -lint "$APP_PATH/Contents/Info.plist"
SIGN_ARGS=(--force --sign "$CODE_SIGN_IDENTITY")
if [[ "${SIGN_FOR_DISTRIBUTION:-0}" == 1 ]]; then
    SIGN_ARGS+=(--options runtime --timestamp)
else
    SIGN_ARGS+=(--timestamp=none)
fi
# This app is unsandboxed. Sparkle runs its own installer and UI helpers.
FRAMEWORK_VERSION="$FRAMEWORK/Versions/B"
rm -r "$FRAMEWORK_VERSION/XPCServices"
rm "$FRAMEWORK/XPCServices"
codesign "${SIGN_ARGS[@]}" "$FRAMEWORK_VERSION/Autoupdate"
codesign "${SIGN_ARGS[@]}" "$FRAMEWORK_VERSION/Updater.app"
codesign "${SIGN_ARGS[@]}" "$FRAMEWORK"
codesign "${SIGN_ARGS[@]}" "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"
echo "$APP_PATH"
