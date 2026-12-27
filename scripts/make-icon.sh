#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=/tmp/screamshot-make-icon
ICONSET="$TMP/Screamshot.iconset"
rm -rf "$TMP"
mkdir -p "$ICONSET"
xcrun swiftc -O scripts/make-icon.swift -o "$TMP/mask-icon"
render() {
  local svg=$1
  local size=$2
  local out=$3
  local raw="$TMP/raw-${size}.png"
  sips -s format png -z "$size" "$size" "$svg" --out "$raw" >/dev/null
  "$TMP/mask-icon" "$raw" "$out"
}
render assets/final.svg 1024 assets/icon-1024.png
render assets/small.svg 16 "$ICONSET/icon_16x16.png"
render assets/small.svg 32 "$ICONSET/icon_16x16@2x.png"
render assets/small.svg 32 "$ICONSET/icon_32x32.png"
render assets/final.svg 64 "$ICONSET/icon_32x32@2x.png"
render assets/final.svg 128 "$ICONSET/icon_128x128.png"
render assets/final.svg 256 "$ICONSET/icon_128x128@2x.png"
render assets/final.svg 256 "$ICONSET/icon_256x256.png"
render assets/final.svg 512 "$ICONSET/icon_256x256@2x.png"
render assets/final.svg 512 "$ICONSET/icon_512x512.png"
render assets/final.svg 1024 "$ICONSET/icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o assets/AppIcon.icns
echo "icon: assets/icon-1024.png + assets/AppIcon.icns (final.svg / small.svg)"
