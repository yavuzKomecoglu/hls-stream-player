#!/usr/bin/env bash
# Builds dist/ and packs it into a signed out/HLSStreamPlayer.wgt with the Tizen Studio CLI.
# Usage: scripts/package.sh                    (certificate profile "HLSStreamPlayer", see docs/USER_GUIDE.md)
#        TIZEN_PROFILE=other scripts/package.sh
set -euo pipefail
cd "$(dirname "$0")/.."

TIZEN_HOME="${TIZEN_HOME:-$HOME/tizen-studio}"
TIZEN="$TIZEN_HOME/tools/ide/bin/tizen"
PROFILE="${TIZEN_PROFILE:-HLSStreamPlayer}"
[ -x "$TIZEN" ] || { echo "Tizen CLI not found: $TIZEN (install Tizen Studio or set TIZEN_HOME)" >&2; exit 1; }

npm run build --silent
# Sign a copy: `tizen package` writes signature files into the folder it packs.
rm -rf out/build out/*.wgt && mkdir -p out/build
cp -R dist/. out/build/
"$TIZEN" package -t wgt -s "$PROFILE" -o out -- out/build
rm -rf out/build
# `tizen package` names the file after <name> ("HLS Stream Player.wgt"); use a name without spaces.
for f in out/*.wgt; do [ "$f" = out/HLSStreamPlayer.wgt ] || mv "$f" out/HLSStreamPlayer.wgt; done
ls -lh out/HLSStreamPlayer.wgt
