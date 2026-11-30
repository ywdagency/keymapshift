#!/usr/bin/env bash
# Default mode produces a notarized DMG; --preview never submits or installs anything.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/notarization.sh"
VERSION="${1:-}"
BUILD_NUMBER="${2:-}"
MODE="${3:-}"
if [[ $# -lt 2 || $# -gt 3 || ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ || ( -n "$MODE" && "$MODE" != --preview ) ]]; then
    echo 'Usage: scripts/build-release.sh X.Y.Z BUILD_NUMBER [--preview]' >&2
    exit 1
fi

SIGN_FOR_DISTRIBUTION=1
SUFFIX=""
if [[ "$MODE" == --preview ]]; then
    CODE_SIGN_IDENTITY="-"
    SIGN_FOR_DISTRIBUTION=0
    SUFFIX="-preview"
elif [[ "${CODE_SIGN_IDENTITY:-}" != 'Developer ID Application:'* || -z "${NOTARYTOOL_PROFILE:-}" ]]; then
    echo 'A Developer ID Application identity and NOTARYTOOL_PROFILE are required. Use --preview only for local packaging checks.' >&2
    exit 1
fi

export VERSION BUILD_NUMBER CODE_SIGN_IDENTITY SIGN_FOR_DISTRIBUTION
export CONFIGURATION=release BUILD_UNIVERSAL=1
export APP_VARIANT=release
NOTARY_ARGS=(--keychain-profile "${NOTARYTOOL_PROFILE:-}")
if [[ -n "${NOTARYTOOL_KEYCHAIN:-}" ]]; then
    NOTARY_ARGS+=(--keychain "$NOTARYTOOL_KEYCHAIN")
fi
"$ROOT_DIR/scripts/build-app.sh"
APP_PATH="$ROOT_DIR/.build/KeymapShift.app"
for architecture in arm64 x86_64; do
    lipo "$APP_PATH/Contents/MacOS/KeymapShift" -verify_arch "$architecture"
done
DIST_DIR="$ROOT_DIR/dist"
mkdir -p "$DIST_DIR"
WORK_DIR="$(mktemp -d "$DIST_DIR/.package.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
DMG_NAME="KeymapShift-$VERSION-macOS-universal$SUFFIX.dmg"

if [[ "$MODE" != --preview ]]; then
    # Reject another team's certificate before notarizing a new identity.
    python3 "$ROOT_DIR/scripts/install-app.py" "$APP_PATH" --verify-only
    ditto -c -k --keepParent "$APP_PATH" "$WORK_DIR/KeymapShift.zip"
    xcrun notarytool submit "$WORK_DIR/KeymapShift.zip" "${NOTARY_ARGS[@]}" --wait
    stapler_with_retry staple "$APP_PATH"
    stapler_with_retry validate "$APP_PATH"
    spctl --assess --type execute --verbose=2 "$APP_PATH"
fi

mkdir "$WORK_DIR/image"
ditto "$APP_PATH" "$WORK_DIR/image/KeymapShift.app"
ln -s /Applications "$WORK_DIR/image/Applications"
cp "$ROOT_DIR/docs/installation.md" "$WORK_DIR/image/Read Me.md"
if [[ "$MODE" == --preview ]]; then
    printf 'LOCAL PACKAGING PREVIEW\nAd-hoc signed; not notarized. Not a public installation release.\n' > "$WORK_DIR/image/PREVIEW.txt"
fi
hdiutil create -volname "KeymapShift $VERSION" -srcfolder "$WORK_DIR/image" -format UDZO -ov "$WORK_DIR/$DMG_NAME"
if [[ "$MODE" != --preview ]]; then
    codesign --sign "$CODE_SIGN_IDENTITY" --timestamp "$WORK_DIR/$DMG_NAME"
    xcrun notarytool submit "$WORK_DIR/$DMG_NAME" "${NOTARY_ARGS[@]}" --wait
    stapler_with_retry staple "$WORK_DIR/$DMG_NAME"
    stapler_with_retry validate "$WORK_DIR/$DMG_NAME"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$WORK_DIR/$DMG_NAME"
fi
hdiutil verify "$WORK_DIR/$DMG_NAME"
mv -f "$WORK_DIR/$DMG_NAME" "$DIST_DIR/$DMG_NAME"
cd "$DIST_DIR"
shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256"
echo "$DIST_DIR/$DMG_NAME"
