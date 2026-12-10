#!/bin/zsh
# Builds LuckyStock.app and wraps it in a drag-to-install DMG: dist/LuckyStock-<version>.dmg
set -e
cd "$(dirname "$0")/.."

./build.sh
APP=dist/LuckyStock.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG=dist/LuckyStock-$VERSION.dmg
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "LuckyStock" -srcfolder "$STAGE" -ov -format UDZO -imagekey zlib-level=9 "$DMG" >/dev/null
echo "Built $DMG ($(du -h "$DMG" | cut -f1))"
