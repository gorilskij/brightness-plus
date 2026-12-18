#!/bin/sh
# Builds build/brightness+.app from the Swift package (ad-hoc signed).
set -eu
cd "$(dirname "$0")/.."
swift build -c release
APP="build/brightness+.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/BrightnessPlus" "$APP/Contents/MacOS/BrightnessPlus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
