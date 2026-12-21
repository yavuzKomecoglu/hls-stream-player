#!/usr/bin/env bash
# Builds an UNSIGNED widget for sideloading tools: out/HLSStreamPlayer-<version>-Tizen.wgt
#
# Apps2Samsung (https://apps2samsung.com) and similar installers re-sign every package with the user's own
# Samsung certificate, so the release only needs a plain .wgt (a zip with config.xml at its root). This file
# is attached to each GitHub Release; the Apps2Samsung catalog entry (tizen/apps2samsung/) picks it from there.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(node -p 'require("./package.json").version')
WGT="out/HLSStreamPlayer-$VERSION-Tizen.wgt"
npm run build --silent
mkdir -p out && rm -f "$WGT"
# -D: no directory entries, -X: no extra attributes; config.xml must sit at the archive root.
(cd dist && zip -qr -X -D "../$WGT" . -x '.*' -x '*/.*' -x 'author-signature.xml' -x 'signature*.xml')
LISTING=$(unzip -Z1 "$WGT")
printf '%s\n' "$LISTING" | grep -qx 'config.xml' || { echo "config.xml missing from $WGT" >&2; exit 1; }
ls -lh "$WGT"
