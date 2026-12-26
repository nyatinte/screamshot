#!/bin/bash
# Build dist/Sanguine.app from the current sources (single Blood binary + Info.plist + icon).
# Usage: scripts/build-app.sh [output-app-path]
set -euo pipefail
cd "$(dirname "$0")/.."
BLOOD=${BLOOD:-blood}
OUT=${1:-dist/Sanguine.app}
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
"$BLOOD" build --release -o "$OUT/Contents/MacOS/sanguine"
cp packaging/Info.plist "$OUT/Contents/Info.plist"
cp assets/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
# Ad-hoc signature lets local TCC prompts name the bundle; not required for running.
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$OUT" >/dev/null 2>&1 || true
fi
echo "built $OUT"
