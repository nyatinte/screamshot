#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=/tmp/screamshot-make-icon
ICONSET="$TMP/Screamshot.iconset"
rm -rf "$TMP"
mkdir -p "$ICONSET"
xcrun swiftc -O scripts/make-icon.swift -o "$TMP/mask-icon"
sips -s format png -z 2048 2048 assets/final.svg --out "$TMP/final-2048.png" >/dev/null
sips -s format png -z 2048 2048 assets/small.svg --out "$TMP/small-2048.png" >/dev/null
mask() {
  "$TMP/mask-icon" "$1" "$2" "$3"
}
mask "$TMP/final-2048.png" assets/icon-1024.png 1024
mask "$TMP/small-2048.png" "$ICONSET/icon_16x16.png" 16
mask "$TMP/small-2048.png" "$ICONSET/icon_16x16@2x.png" 32
mask "$TMP/small-2048.png" "$ICONSET/icon_32x32.png" 32
mask "$TMP/final-2048.png" "$ICONSET/icon_32x32@2x.png" 64
mask "$TMP/final-2048.png" "$ICONSET/icon_128x128.png" 128
mask "$TMP/final-2048.png" "$ICONSET/icon_128x128@2x.png" 256
mask "$TMP/final-2048.png" "$ICONSET/icon_256x256.png" 256
mask "$TMP/final-2048.png" "$ICONSET/icon_256x256@2x.png" 512
mask "$TMP/final-2048.png" "$ICONSET/icon_512x512.png" 512
mask "$TMP/final-2048.png" "$ICONSET/icon_512x512@2x.png" 1024
sips -s format png -z 24 24 assets/menubar.svg --out assets/menubar.png >/dev/null
sips -s format png -z 48 48 assets/menubar.svg --out assets/menubar@2x.png >/dev/null
iconutil -c icns "$ICONSET" -o assets/AppIcon.icns
echo "icon: assets/icon-1024.png + assets/AppIcon.icns + assets/menubar.png (final.svg / small.svg, inset art)"
