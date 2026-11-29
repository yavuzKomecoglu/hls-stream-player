#!/usr/bin/env bash
# Builds HLSStreamPlayer.app (release, universal) with its widget extension into macos/dist/.
# Usage: scripts/build-app.sh [--open | --install]   (--install copies it to /Applications and opens it)
#
# Signed with your "Apple Development" identity when DEVELOPMENT_TEAM=<your team id> is set and the identity is in
# the keychain (needed so the widgets can share data with the app and for Handoff); otherwise ad-hoc (widgets then
# stay empty, everything else works).
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="HLSStreamPlayer"
DIST="dist"
APP="$DIST/$APP_NAME.app"
DERIVED=".xcbuild"

[ -d Vendor/VLCKit.xcframework ] || scripts/fetch-vlckit.sh
command -v xcodegen >/dev/null || { echo "xcodegen gerekli: brew install xcodegen" >&2; exit 1; }
xcodegen generate --quiet

SIGN_ARGS=(CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=)
if [ -n "${DEVELOPMENT_TEAM:-}" ] && security find-identity -v -p codesigning | grep -q "Apple Development"; then
  SIGN_ARGS=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
else
  echo "DEVELOPMENT_TEAM yok: ad-hoc imzalanıyor (widget verisi paylaşılamaz)." >&2
fi

BUILT="$DERIVED/Build/Products/Release/$APP_NAME.app"
rm -rf "$BUILT"
xcodebuild -project HLSStreamPlayer.xcodeproj -scheme "$APP_NAME" -configuration Release \
  -derivedDataPath "$DERIVED" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO ${SIGN_ARGS[@]+"${SIGN_ARGS[@]}"} build \
  | grep -E "error:|warning: .*HLSStreamPlayer/|BUILD (SUCCEEDED|FAILED)" || true

[ -d "$BUILT" ] || { echo "Derleme başarısız" >&2; exit 1; }
rm -rf "$APP"
mkdir -p "$DIST"
ditto "$BUILT" "$APP"
# Only one copy may stay on disk, or the widget gallery lists HLS Stream Player twice.
pluginkit -r "$BUILT/Contents/PlugIns/HLSStreamPlayerWidgets.appex" 2>/dev/null || true
rm -rf "$BUILT"
echo "Built $APP ($(defaults read "$PWD/$APP/Contents/Info.plist" CFBundleShortVersionString))"

case "${1:-}" in
  --open) open "$APP" ;;
  --install)
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP" /Applications/
    echo "Installed /Applications/$APP_NAME.app"
    open "/Applications/$APP_NAME.app" ;;
esac
