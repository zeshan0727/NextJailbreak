#!/bin/bash
set -euo pipefail
stage="$1"
app="$(find "$stage" -type d -name Nexio.app -print -quit)"
test -n "$app"
ext="$app/PlugIns/NexioAction.appex"
mkdir -p "$ext"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos clang -arch arm64 -isysroot "$sdk" -miphoneos-version-min=16.0 -fobjc-arc -fapplication-extension -Os -framework Foundation -framework UIKit -framework UniformTypeIdentifiers Action.m -o "$ext/NexioAction"
cp ActionInfo.plist "$ext/Info.plist"
chmod 755 "$ext/NexioAction"
plutil -lint "$ext/Info.plist"
ldid -Sentitlements.plist "$ext/NexioAction"
echo "Action extension dependencies:"
otool -L "$ext/NexioAction"
if otool -L "$ext/NexioAction" | grep -Ei 'libroothide|\.jbroot'; then
    echo "Unexpected RootHide dependency at launch" >&2
    exit 1
fi
test -f "$ext/Info.plist"
test -x "$ext/NexioAction"
echo "Embedded native action extension: $ext"
