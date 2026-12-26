#!/bin/zsh
# Builds a release BootForge.app into ./build. Ad-hoc signed by default;
# set SIGN_IDENTITY="Developer ID Application: …" to sign for distribution (then notarize).
set -euo pipefail
cd "$(dirname "$0")/.."
# Universal (arm64 + x86_64) builds need full Xcode; with only Command Line Tools build the native arch.
ARCHS=()
[[ "$(xcode-select -p)" == *Xcode* ]] && ARCHS=(--arch arm64 --arch x86_64)
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/BootForge"
APP=build/BootForge.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BootForge"
strip -S "$APP/Contents/MacOS/BootForge"   # debug symbols contain local paths, including the user name
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Built $APP"
