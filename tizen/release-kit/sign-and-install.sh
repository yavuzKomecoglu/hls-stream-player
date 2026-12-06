#!/usr/bin/env bash
# HLS Stream Player for Samsung Tizen TV: signs app/ with your Samsung certificate and installs it.
# Usage: ./sign-and-install.sh <TV-IP> [certificate-profile]
#   e.g. ./sign-and-install.sh 192.168.1.50 HLSStreamPlayer
# Needs Tizen Studio (~/tizen-studio, or set TIZEN_HOME) and the TV in Developer Mode — see INSTALL.txt.
set -euo pipefail
cd "$(dirname "$0")"

TV_IP="${1:-}"
PROFILE="${2:-${TIZEN_PROFILE:-HLSStreamPlayer}}"
[ -n "$TV_IP" ] || { echo "Usage: $0 <TV-IP> [certificate-profile]" >&2; exit 1; }
TIZEN_HOME="${TIZEN_HOME:-$HOME/tizen-studio}"
SDB="$TIZEN_HOME/tools/sdb"
TIZEN="$TIZEN_HOME/tools/ide/bin/tizen"
[ -x "$TIZEN" ] || { echo "Tizen CLI not found: $TIZEN (install Tizen Studio or set TIZEN_HOME)" >&2; exit 1; }
SERIAL="$TV_IP:26101"

# Sign a copy: `tizen package` writes signature files into the folder it packs.
rm -rf build wgt && mkdir -p build wgt
cp -R app/. build/
"$TIZEN" package -t wgt -s "$PROFILE" -o wgt -- build
rm -rf build
for f in wgt/*.wgt; do [ "$f" = wgt/HLSStreamPlayer.wgt ] || mv "$f" wgt/HLSStreamPlayer.wgt; done

"$SDB" connect "$TV_IP"
"$SDB" -s "$SERIAL" get-state >/dev/null || { echo "Could not reach the TV ($SERIAL). Check Developer Mode and the Host PC IP." >&2; exit 1; }
"$TIZEN" install -s "$SERIAL" -n HLSStreamPlayer.wgt -- wgt
"$TIZEN" run -s "$SERIAL" -p HLSStrmPly.HLSStreamPlayer
echo "Done. The signed package is in wgt/HLSStreamPlayer.wgt"
