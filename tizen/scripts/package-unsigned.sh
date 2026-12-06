#!/usr/bin/env bash
# Builds the release package for Samsung TVs: out/HLSStreamPlayer-<version>-Tizen.zip
#
# Samsung only installs apps signed with a certificate that lists the TV's DUID, so a single signed .wgt
# cannot be published for everyone. The zip holds the unsigned app plus a script that signs it with the
# user's own Samsung certificate and installs it (see release-kit/INSTALL.txt).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(node -p 'require("./package.json").version')
NAME="HLSStreamPlayer-$VERSION-Tizen"
npm run build --silent
rm -rf "out/$NAME" "out/$NAME.zip" && mkdir -p "out/$NAME"
cp -R dist "out/$NAME/app"
cp release-kit/INSTALL.txt release-kit/sign-and-install.sh "out/$NAME/"
chmod +x "out/$NAME/sign-and-install.sh"
(cd out && zip -qr -X "$NAME.zip" "$NAME")
rm -rf "out/$NAME"
ls -lh "out/$NAME.zip"
