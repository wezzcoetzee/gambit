#!/bin/zsh
# Renders the app icon and writes App/Assets.xcassets/AppIcon.appiconset: one full-bleed 1024 px
# image for iOS, and the macOS squircle at every size the Mac asks for. The output is checked in.
set -euo pipefail
cd "$(dirname "$0")/../.."
TMP=build/icon
ASSETS=App/Assets.xcassets
SET=$ASSETS/AppIcon.appiconset
mkdir -p "$TMP" "$SET"

swiftc -O -o "$TMP/render" scripts/icon/render.swift
"$TMP/render" ios "$SET/ios-1024.png"
"$TMP/render" mac "$TMP/mac-1024.png"

images=('    { "idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "ios-1024.png" }')
for s in 16 32 128 256 512; do
  for scale in 1 2; do
    file="mac-${s}@${scale}x.png"
    sips -z $((s * scale)) $((s * scale)) "$TMP/mac-1024.png" --out "$SET/$file" >/dev/null
    images+=("    { \"idiom\": \"mac\", \"scale\": \"${scale}x\", \"size\": \"${s}x${s}\", \"filename\": \"$file\" }")
  done
done

print '{ "info": { "author": "xcode", "version": 1 } }' > "$ASSETS/Contents.json"
{
  print '{\n  "images": ['
  print -l -- "${(j:,\n:)images}"
  print '  ],\n  "info": { "author": "xcode", "version": 1 }\n}'
} > "$SET/Contents.json"
echo "wrote $SET"
