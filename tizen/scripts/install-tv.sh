#!/usr/bin/env bash
# Installs out/HLSStreamPlayer.wgt on a Samsung TV in Developer Mode and starts it.
# Usage: scripts/install-tv.sh <TV-IP>      e.g. scripts/install-tv.sh 192.168.1.50
set -euo pipefail
cd "$(dirname "$0")/.."

TV_IP="${1:-${TV_IP:-}}"
[ -n "$TV_IP" ] || { echo "Usage: $0 <TV-IP>" >&2; exit 1; }
TIZEN_HOME="${TIZEN_HOME:-$HOME/tizen-studio}"
SDB="$TIZEN_HOME/tools/sdb"
TIZEN="$TIZEN_HOME/tools/ide/bin/tizen"
APP_ID="HLSStrmPly.HLSStreamPlayer"
SERIAL="$TV_IP:26101"
WGT="$(ls out/*.wgt 2>/dev/null | head -1 || true)"
[ -n "$WGT" ] || { echo "No out/*.wgt: run npm run package first" >&2; exit 1; }

"$SDB" connect "$TV_IP"
"$SDB" -s "$SERIAL" get-state >/dev/null || { echo "Could not reach the TV ($SERIAL). Check Developer Mode and the Host PC IP." >&2; exit 1; }
"$TIZEN" install -s "$SERIAL" -n "$(basename "$WGT")" -- "$(dirname "$WGT")"
"$TIZEN" run -s "$SERIAL" -p "$APP_ID"
