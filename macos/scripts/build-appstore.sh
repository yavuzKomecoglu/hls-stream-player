#!/usr/bin/env bash
# Builds the sandboxed Mac App Store version.
#   scripts/build-appstore.sh                                          ad-hoc build, to try the sandbox locally
#   DEVELOPMENT_TEAM=ABCDE12345 scripts/build-appstore.sh --package    signed .pkg for App Store Connect
#   DEVELOPMENT_TEAM=ABCDE12345 scripts/build-appstore.sh --upload     the same, sent to App Store Connect
# --package and --upload let Xcode create the App IDs, certificates and profiles they need in the team's account.
# Each upload needs a higher build number: BUILD_NUMBER=… or CURRENT_PROJECT_VERSION in project.yml.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="dist/appstore"
MODE="${1:-}"

[ -d Vendor/VLCKit.xcframework ] || scripts/fetch-vlckit.sh
xcodegen generate --quiet
mkdir -p "$OUT"
COMMON=(-project HLSStreamPlayer.xcodeproj -scheme HLSStreamPlayer -configuration AppStore -derivedDataPath .xcbuild
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO)
[ -z "${BUILD_NUMBER:-}" ] || COMMON+=(CURRENT_PROJECT_VERSION="$BUILD_NUMBER")
FILTER="error:|warning: .*HLSStreamPlayer/|(BUILD|ARCHIVE|EXPORT) (SUCCEEDED|FAILED)|Upload"

if [ -z "$MODE" ]; then
  rm -rf "$OUT/HLSStreamPlayer.app"
  xcodebuild "${COMMON[@]}" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build | grep -E "$FILTER"
  mv .xcbuild/Build/Products/AppStore/HLSStreamPlayer.app "$OUT/"
  echo "Built $OUT/HLSStreamPlayer.app"
  exit
fi
: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to your Apple Developer team ID}"
case "$MODE" in --package) DESTINATION=export ;; --upload) DESTINATION=upload ;; *) echo "Unknown option $MODE" >&2; exit 2 ;; esac

rm -rf "$OUT/HLSStreamPlayer.xcarchive" "$OUT/package"
xcodebuild "${COMMON[@]}" -archivePath "$OUT/HLSStreamPlayer.xcarchive" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CODE_SIGN_STYLE=Automatic archive | grep -E "$FILTER"
cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINATION</string>
  <key>teamID</key><string>$DEVELOPMENT_TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$OUT/HLSStreamPlayer.xcarchive" -exportPath "$OUT/package" \
  -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates | grep -E "$FILTER"
ls -lh "$OUT/package"
