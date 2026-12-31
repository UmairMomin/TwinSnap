#!/bin/sh
# Builds and signs build/TwinSnap.app. A stable signature keeps the Accessibility grant across rebuilds.
set -e
cd "$(dirname "$0")/.."
swift build -c release
app=build/TwinSnap.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/TwinSnap" "$app/Contents/MacOS/"
# Hardened runtime: other code cannot be injected to borrow TwinSnap's permissions.
codesign --force --options runtime --sign "${SIGN_IDENTITY:-Apple Development}" "$app"
echo "Built $app"
