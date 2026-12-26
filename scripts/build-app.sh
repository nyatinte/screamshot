#!/bin/bash
# Build dist/Sanguine.app from the current sources (single Blood binary + Info.plist + icon).
# Usage: scripts/build-app.sh [output-app-path]
set -euo pipefail
cd "$(dirname "$0")/.."
BLOOD=${BLOOD:-blood}
OUT=${1:-dist/Sanguine.app}
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
"$BLOOD" build --release -o "$OUT/Contents/MacOS/sanguine"
if [ ! -s assets/AppIcon.icns ]; then
  echo "build-app: missing assets/AppIcon.icns (the .app needs its icon)" >&2
  exit 1
fi
cp packaging/Info.plist "$OUT/Contents/Info.plist"
cp assets/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
# Localization markers: ja is the primary UI language; system menus/panels follow it.
rm -rf "$OUT/Contents/Resources/ja.lproj" "$OUT/Contents/Resources/en.lproj"
cp -R packaging/ja.lproj "$OUT/Contents/Resources/ja.lproj"
cp -R packaging/en.lproj "$OUT/Contents/Resources/en.lproj"
# Ad-hoc signature lets local TCC prompts name the bundle; not required for running.
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$OUT" >/dev/null 2>&1 || true
fi
echo "built $OUT"
