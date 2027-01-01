#!/usr/bin/env bash
# Builds both apps and collects the files for a GitHub Release into release/v<version>/.
# Usage: scripts/package-release.sh [--skip-build]
#
#   release/v1.0.0/HLSStreamPlayer-1.0.0-macOS.zip          universal macOS app (arm64 + x86_64)
#   release/v1.0.0/HLSStreamPlayer-1.0.0-webOS.ipk          LG webOS TV package
#   release/v1.0.0/HLSStreamPlayer-1.0.0-Tizen.zip          Samsung Tizen TV app (unsigned) + sign-and-install script
#   release/v1.0.0/HLSStreamPlayer-1.0.0-Tizen.wgt          Samsung Tizen TV widget (unsigned), for Apps2Samsung
#   release/v1.0.0/demo-playlist.m3u                        demo playlist
#   release/v1.0.0/SHA256SUMS.txt                           checksums
#   release/v1.0.0/com.hlsstreamplayer.tv.manifest.json     webOS Homebrew manifest (hash and URL of the .ipk)
set -euo pipefail
cd "$(dirname "$0")/.."

MAC_VERSION=$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' macos/project.yml)
TV_VERSION=$(node -p 'require("./webos/package.json").version')
TIZEN_VERSION=$(node -p 'require("./tizen/package.json").version')
[ "$MAC_VERSION" = "$TV_VERSION" ] && [ "$MAC_VERSION" = "$TIZEN_VERSION" ] ||
  { echo "Version mismatch: macOS $MAC_VERSION, webOS $TV_VERSION, Tizen $TIZEN_VERSION" >&2; exit 1; }
VERSION="$MAC_VERSION"
OUT="release/v$VERSION"

if [ "${1:-}" != "--skip-build" ]; then
  (cd macos && swift test && scripts/build-app.sh)
  (cd webos && npm ci && npm test && npm run package)
  (cd tizen && npm ci && npm test && npm run package:unsigned && npm run package:wgt)
fi

rm -rf "$OUT" && mkdir -p "$OUT"
ditto -c -k --sequesterRsrc --keepParent macos/dist/HLSStreamPlayer.app "$OUT/HLSStreamPlayer-$VERSION-macOS.zip"
cp "webos/out/com.hlsstreamplayer.tv_${VERSION}_all.ipk" "$OUT/HLSStreamPlayer-$VERSION-webOS.ipk"
cp "tizen/out/HLSStreamPlayer-$VERSION-Tizen.zip" "tizen/out/HLSStreamPlayer-$VERSION-Tizen.wgt" "$OUT/"
cp demo/demo-playlist.m3u "$OUT/"
(cd "$OUT" && shasum -a 256 -- * > SHA256SUMS.txt)
node webos/scripts/webosbrew-manifest.mjs "$OUT/HLSStreamPlayer-$VERSION-webOS.ipk"
# The Homebrew cask points at this zip; commit it after the release is published (docs/RELEASING.md).
MAC_SHA=$(shasum -a 256 "$OUT/HLSStreamPlayer-$VERSION-macOS.zip" | cut -d' ' -f1)
sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$MAC_SHA\"/" Casks/hls-stream-player.rb
ls -lh "$OUT"
