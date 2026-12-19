#!/bin/sh
# Builds "build/Tedography Frame.app".
set -e
cd "$(dirname "$0")/.."
swift build -c release --product TedographyFrame
APP="build/Tedography Frame.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/TedographyFrame" "$APP/Contents/MacOS/"
cp scripts/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
