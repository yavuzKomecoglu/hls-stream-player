#!/usr/bin/env bash
# Renders the Mac App Store screenshots (2560 x 1600) from docs/screenshots into macos/appstore/screenshots/<lang>/.
set -euo pipefail
cd "$(dirname "$0")/.."
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
PROFILE=$(mktemp -d); trap 'rm -rf "$PROFILE"' EXIT
for lang in en tr; do
  mkdir -p "macos/appstore/screenshots/$lang"; n=0
  for shot in home guide movies series-progress transfer; do
    n=$((n + 1)); out="macos/appstore/screenshots/$lang/$n-$shot"
    "$CHROME" --headless=new --allow-file-access-from-files --hide-scrollbars --user-data-dir="$PROFILE" --window-size=2560,1600 \
      --screenshot="$PWD/$out.png" "file://$PWD/macos/appstore/src/screenshot.html?shot=$shot&lang=$lang" 2>/dev/null
    sips -s format jpeg -s formatOptions 92 "$out.png" --out "$out.jpg" >/dev/null && rm "$out.png"
    echo "✓ $out.jpg"
  done
done
