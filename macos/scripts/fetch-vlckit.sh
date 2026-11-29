#!/usr/bin/env bash
# Downloads VLCKit 4 (pinned by checksum) into macos/Vendor, keeping only the macOS and iOS slices.
set -euo pipefail
cd "$(dirname "$0")/.."
URL="https://github.com/rursache/VLCKitSPM/releases/download/v4.0.0a19/VLCKit.xcframework.zip"
SUM="abe793c3c33dd3df76d73153c97780a22f2116f03ad370bc7ca12efadcb29417"
[ -d Vendor/VLCKit.xcframework ] && { echo "VLCKit already present"; exit 0; }
TMP=$(mktemp -d)
curl -L -o "$TMP/vlc.zip" "$URL"
echo "$SUM  $TMP/vlc.zip" | shasum -a 256 -c -
mkdir -p Vendor && unzip -q "$TMP/vlc.zip" -d Vendor && rm -rf "$TMP"
cd Vendor/VLCKit.xcframework
rm -rf tvos-* watchos-* xros-* ._*
python3 - <<'PY'
import plistlib
d = plistlib.load(open("Info.plist", "rb"))
d["AvailableLibraries"] = [l for l in d["AvailableLibraries"] if l["LibraryIdentifier"].startswith(("ios-", "macos-"))]
plistlib.dump(d, open("Info.plist", "wb"))
PY
echo "VLCKit ready in macos/Vendor"
