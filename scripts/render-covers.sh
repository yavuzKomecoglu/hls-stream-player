#!/usr/bin/env bash
# Renders the promo covers in docs/covers/ from docs/covers/src/cover.html
# with headless Google Chrome. Run again after updating the screenshots.
#
#   scripts/render-covers.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/docs/covers/src/cover.html"
OUT="$ROOT/docs/covers"

CHROME="${CHROME:-}"
if [[ -z "$CHROME" ]]; then
  for c in "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
           "$(command -v google-chrome || true)" "$(command -v chromium || true)"; do
    [[ -n "$c" && -x "$c" ]] && CHROME="$c" && break
  done
fi
[[ -n "$CHROME" ]] || { echo "Google Chrome / Chromium not found (set CHROME=...)" >&2; exit 1; }

# layout:width:height
LAYOUTS=(hero:1920:1080 social:1280:640 square:1080:1080 features:1920:1080)
PROFILE="$(mktemp -d)"
trap 'rm -rf "$PROFILE"' EXIT

for lang in en tr; do
  for entry in "${LAYOUTS[@]}"; do
    IFS=: read -r layout w h <<<"$entry"
    file="$OUT/cover-$layout-$lang.png"
    "$CHROME" --headless=new --disable-gpu --hide-scrollbars --allow-file-access-from-files \
      --user-data-dir="$PROFILE" --force-device-scale-factor=1 \
      --window-size="$w,$h" --virtual-time-budget=3000 \
      --screenshot="$file" "file://$SRC?layout=$layout&lang=$lang" >/dev/null 2>&1
    echo "✓ ${file#$ROOT/}"
  done
done
