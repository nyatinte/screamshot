#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BLOOD=${BLOOD:-blood}
OUT=${1:-dist/Screamshot.app}
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
"$BLOOD" build --release -o "$OUT/Contents/MacOS/screamshot"
if [ ! -s assets/AppIcon.icns ]; then
  echo "build-app: missing assets/AppIcon.icns (the .app needs its icon)" >&2
  exit 1
fi
cp packaging/Info.plist "$OUT/Contents/Info.plist"
cp assets/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
cp assets/icon-1024.png "$OUT/Contents/Resources/icon-1024.png"
rm -rf "$OUT/Contents/Resources/ja.lproj" "$OUT/Contents/Resources/en.lproj"
cp -R packaging/ja.lproj "$OUT/Contents/Resources/ja.lproj"
cp -R packaging/en.lproj "$OUT/Contents/Resources/en.lproj"
SIGN_IDENTITY=${SCREAMSHOT_SIGN_IDENTITY:-"Screamshot Local Signing"}
SIGN_KEYCHAIN=${SCREAMSHOT_SIGN_KEYCHAIN:-"$HOME/Library/Keychains/login.keychain-db"}
signed=0
if command -v codesign >/dev/null 2>&1; then
  if command -v security >/dev/null 2>&1 && security find-identity -p codesigning 2>/dev/null | grep -qF "\"$SIGN_IDENTITY\""; then
    if codesign --force --deep --sign "$SIGN_IDENTITY" --keychain "$SIGN_KEYCHAIN" "$OUT" >/dev/null 2>&1; then
      echo "signed: $SIGN_IDENTITY"
      signed=1
    fi
  fi
  if [ "$signed" = "0" ]; then
    echo "build-app: '$SIGN_IDENTITY' not available; falling back to ad-hoc (TCC resets on each rebuild). Run scripts/lib/setup-signing.sh once." >&2
    codesign --force --deep --sign - "$OUT" >/dev/null 2>&1 || true
  fi
fi
echo "built $OUT"
