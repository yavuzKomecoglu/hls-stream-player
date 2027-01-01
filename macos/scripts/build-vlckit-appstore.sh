#!/usr/bin/env bash
# Builds the VLCKit of the Mac App Store version from source into macos/Vendor/AppStore: the same VLCKit 4.0.0a19 as in
# fetch-vlckit.sh, but with no cryptography of its own. See macos/vlckit-appstore/README.md.
#   scripts/build-vlckit-appstore.sh [work folder]      needs Xcode, about 15 GB and some patience
set -euo pipefail
cd "$(dirname "$0")/.."
MAC="$PWD"
KIT_COMMIT=5d8547e    # VLCKit
VLC_COMMIT=85a537d694 # libVLC
WORK="${1:-$MAC/Vendor/AppStore/src}"
# Only the system's tools: libraries from Homebrew must not get into the build.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
unset CFLAGS CPPFLAGS LDFLAGS PKG_CONFIG_PATH || true

[ ! -e "$WORK" ] || { echo "$WORK exists already; remove it first" >&2; exit 1; }
mkdir -p "$WORK"
git clone -q https://code.videolan.org/videolan/VLCKit.git "$WORK/VLCKit"
cd "$WORK/VLCKit"
git checkout -q "$KIT_COMMIT"
# Current Xcode versions do not build for macOS 10.11 any more.
sed -i '' 's/MACOSX_DEPLOYMENT_TARGET = 10.11;/MACOSX_DEPLOYMENT_TARGET = 14.0;/' VLCKit.xcodeproj/project.pbxproj
git clone -q --filter=blob:none https://code.videolan.org/videolan/vlc.git libvlc/vlc
cd libvlc/vlc
git checkout -q -B localBranch "$VLC_COMMIT"
git -c user.name=build -c user.email=build@localhost am -q ../patches/*.patch
git apply "$MAC/vlckit-appstore/vlc-system-crypto.patch"
rm -r contrib/src/gcrypt contrib/src/gpg-error # built even when they are switched off
cd "$WORK/VLCKit"
echo "Building, log: $WORK/build.log"
./compileAndBuildVLCKit.sh -r -x -a all -v -n -e "$PWD/libvlc/vlc" > "$WORK/build.log" 2>&1
rm -rf "$MAC/Vendor/AppStore/VLCKit.xcframework"
ditto build/macOS/VLCKit.xcframework "$MAC/Vendor/AppStore/VLCKit.xcframework"
"$MAC/scripts/check-crypto.py" "$MAC/Vendor/AppStore/VLCKit.xcframework/macos-arm64_x86_64/VLCKit.framework/Versions/A/VLCKit"
echo "Ready. $WORK can be deleted."
