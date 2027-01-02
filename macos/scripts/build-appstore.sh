#!/usr/bin/env bash
# Builds the sandboxed Mac App Store version.
#   scripts/build-appstore.sh                                          ad-hoc build, to try the sandbox locally
#   DEVELOPMENT_TEAM=ABCDE12345 scripts/build-appstore.sh --package    signed .pkg for App Store Connect
#   … ASC_KEY=AuthKey_XXXX.p8 ASC_KEY_ID=XXXX ASC_ISSUER=… scripts/build-appstore.sh --upload     the same, uploaded
# --package lets Xcode create the App IDs and profiles it needs in the team's account. The keychain must hold an
# "Apple Distribution" and a "Mac Installer Distribution" certificate (Xcode › Settings › Accounts › Manage Certificates).
# Each upload needs a higher build number: BUILD_NUMBER=… or CURRENT_PROJECT_VERSION in project.yml.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="dist/appstore"
MODE="${1:-}"

# The App Store version has its own VLCKit, without cryptography besides the system's.
[ -d Vendor/AppStore/VLCKit.xcframework ] || { echo "Run scripts/build-vlckit-appstore.sh first" >&2; exit 1; }
[ -d Vendor/VLCKit.xcframework ] || scripts/fetch-vlckit.sh
trap 'xcodegen generate --quiet' EXIT # back to the usual VLCKit
xcodegen generate --quiet
sed -i '' -e 's,Vendor/VLCKit\.xcframework,Vendor/AppStore/VLCKit.xcframework,g' -e 's,\$(PROJECT_DIR)/Vendor",$(PROJECT_DIR)/Vendor/AppStore",g' HLSStreamPlayer.xcodeproj/project.pbxproj
grep -q "Vendor/AppStore/VLCKit.xcframework" HLSStreamPlayer.xcodeproj/project.pbxproj
mkdir -p "$OUT"
COMMON=(-project HLSStreamPlayer.xcodeproj -scheme HLSStreamPlayer -configuration AppStore -derivedDataPath .xcbuild/appstore
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO)
[ -z "${BUILD_NUMBER:-}" ] || COMMON+=(CURRENT_PROJECT_VERSION="$BUILD_NUMBER")
check_crypto() { find "$1" -type f -perm +111 -not -name "*.sh" -print0 | xargs -0 scripts/check-crypto.py; }
FILTER="error:|warning: .*HLSStreamPlayer/|(BUILD|ARCHIVE|EXPORT) (SUCCEEDED|FAILED)"

if [ -z "$MODE" ]; then
  rm -rf "$OUT/HLSStreamPlayer.app"
  xcodebuild "${COMMON[@]}" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build | grep -E "$FILTER"
  mv .xcbuild/appstore/Build/Products/AppStore/HLSStreamPlayer.app "$OUT/"
  check_crypto "$OUT/HLSStreamPlayer.app"
  echo "Built $OUT/HLSStreamPlayer.app"
  exit
fi
: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to your Apple Developer team ID}"
case "$MODE" in
  --package) ;;
  --upload) : "${ASC_KEY:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER:?}" ;;
  *) echo "Unknown option $MODE" >&2; exit 2 ;;
esac
# By hash: the name may contain letters that codesign cannot match.
identity() { security find-identity -v | grep -v REVOKED | grep "$1" | grep "($DEVELOPMENT_TEAM)" | awk '{print $2; exit}'; }
APP_CERT=$(identity "Apple Distribution")
PKG_CERT=$(identity "3rd Party Mac Developer Installer")
[ -n "$APP_CERT" ] && [ -n "$PKG_CERT" ] || { echo "Apple Distribution or Mac Installer Distribution certificate missing in the keychain" >&2; exit 1; }

rm -rf "$OUT/HLSStreamPlayer.xcarchive" "$OUT/package" "$OUT/HLSStreamPlayer.pkg"
xcodebuild "${COMMON[@]}" -archivePath "$OUT/HLSStreamPlayer.xcarchive" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CODE_SIGN_STYLE=Automatic archive | grep -E "$FILTER"
cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>teamID</key><string>$DEVELOPMENT_TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>signingCertificate</key><string>$APP_CERT</string>
  <key>installerSigningCertificate</key><string>$PKG_CERT</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$OUT/HLSStreamPlayer.xcarchive" -exportPath "$OUT/package" \
  -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates | grep -E "$FILTER"

# Xcode's signature asks for the certificate's name. If that has accented letters, codesign writes them in another
# Unicode form than the certificate, the signature never matches itself and App Store Connect rejects the upload
# ("App sandbox not enabled", ITMS-90296). So everything is signed again with the team ID instead of the name.
WORK=$(mktemp -d); trap 'rm -rf "$WORK"; xcodegen generate --quiet' EXIT
pkgutil --expand-full "$OUT/package/"*.pkg "$WORK/pkg"
APP=$(find "$WORK/pkg" -maxdepth 4 -name "HLSStreamPlayer.app" -print -quit)
# The profile must list the certificate used here.
security cms -D -i "$APP/Contents/embedded.provisionprofile" > "$WORK/profile.plist"
python3 -I - "$WORK/profile.plist" "$APP_CERT" <<'PY'
import hashlib, plistlib, sys
certs = plistlib.load(open(sys.argv[1], "rb"))["DeveloperCertificates"]
sys.exit(0 if sys.argv[2].lower() in [hashlib.sha1(c).hexdigest() for c in certs] else "The provisioning profile does not list the Apple Distribution certificate in the keychain")
PY
sign() {
  local id; id=$(codesign -d --verbose=1 "$1" 2>&1 | sed -n 's/^Identifier=//p')
  printf 'designated => anchor apple generic and identifier "%s" and certificate leaf[subject.OU] = "%s" and certificate 1[field.1.2.840.113635.100.6.2.1] exists\n' \
    "$id" "$DEVELOPMENT_TEAM" > "$WORK/requirement"
  codesign -d --entitlements "$WORK/entitlements" --xml "$1" 2>/dev/null
  if [ -s "$WORK/entitlements" ]; then
    codesign --force --sign "$APP_CERT" --requirements "$WORK/requirement" --entitlements "$WORK/entitlements" "$1"
  else
    codesign --force --sign "$APP_CERT" --requirements "$WORK/requirement" "$1"
  fi
  rm -f "$WORK/entitlements"
}
for part in "$APP"/Contents/Frameworks/*.framework "$APP"/Contents/PlugIns/*.appex "$APP"; do sign "$part"; done
codesign --verify --deep --strict --verbose=1 "$APP"
check_crypto "$APP"
productbuild --component "$APP" /Applications --sign "$PKG_CERT" "$OUT/HLSStreamPlayer.pkg"
ls -lh "$OUT/HLSStreamPlayer.pkg"

if [ "$MODE" = --upload ]; then
  xcrun altool --upload-package "$OUT/HLSStreamPlayer.pkg" --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER" --p8-file-path "$ASC_KEY"
fi
