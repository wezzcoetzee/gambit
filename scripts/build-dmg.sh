#!/bin/zsh
# Builds a Release Gambit.app for macOS and packages it as dist/Gambit-<version>.dmg with an Applications shortcut.
# Usage: build-dmg.sh [version]. Without a version, MARKETING_VERSION from project.yml is used.
# Ad-hoc signed, so it runs on this Mac without a developer account but is not notarized.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION_OVERRIDE=(${1:+MARKETING_VERSION=$1})

xcodegen generate >/dev/null
xcodebuild -project Gambit.xcodeproj -scheme Gambit -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  "${VERSION_OVERRIDE[@]}" build | grep -E "error|BUILD"

APP=build/DerivedData/Build/Products/Release/Gambit.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
STAGE=build/dmg
DMG=dist/Gambit-$VERSION.dmg

rm -rf "$STAGE" && mkdir -p "$STAGE" dist
ditto "$APP" "$STAGE/Gambit.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Gambit" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "Built $DMG ($(du -h "$DMG" | cut -f1))"
