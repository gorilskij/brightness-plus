#!/bin/sh
# Builds build/Brightness+.app from the Swift package and signs it.
#   scripts/build-app.sh            build only
#   scripts/build-app.sh --install  also copy it to /Applications
# Signs with the "Apple Development" identity when the keychain has one (a stable identity keeps the
# Accessibility permission across rebuilds), otherwise ad hoc. Override with SIGN_IDENTITY=...
set -eu
cd "$(dirname "$0")/.."
swift build -c release
APP="build/Brightness+.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/BrightnessPlus" "$APP/Contents/MacOS/BrightnessPlus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [ -z "${SIGN_IDENTITY:-}" ]; then
    if security find-identity -v -p codesigning 2>/dev/null | grep -q '"Apple Development'; then
        SIGN_IDENTITY="Apple Development"
    else
        SIGN_IDENTITY="-"
    fi
fi
codesign --force --timestamp=none --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP (signed: $( [ "$SIGN_IDENTITY" = "-" ] && echo "ad hoc" || echo "$SIGN_IDENTITY" ))"

if [ "${1:-}" = "--install" ]; then
    rm -rf "/Applications/Brightness+.app"
    ditto "$APP" "/Applications/Brightness+.app"
    echo "Installed /Applications/Brightness+.app"
fi
