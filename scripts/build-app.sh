#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BLOOD=${BLOOD:-blood}
MODE=dev
OUT=""
for arg in "$@"; do
  case "$arg" in
    --dev) MODE=dev ;;
    --prod) MODE=prod ;;
    -h|--help)
      echo "usage: scripts/build-app.sh [--dev|--prod] [OUT]"
      echo "  --dev   development bundle (default; dist/Screamshot Dev.app, dev icon, own bundle id)"
      echo "  --prod  production bundle (dist/Screamshot.app)"
      exit 0
      ;;
    -*) echo "build-app: unknown option $arg" >&2; exit 2 ;;
    *) OUT="$arg" ;;
  esac
done
if [ -z "$OUT" ]; then
  if [ "$MODE" = "dev" ]; then OUT="dist/Screamshot Dev.app"; else OUT="dist/Screamshot.app"; fi
fi
if [ "$MODE" = "dev" ]; then
  PLIST=packaging/Info-dev.plist
  ICON=assets/AppIcon-Dev.icns
  ICON1024=assets/icon-1024-dev.png
  ICON_RES=AppIcon-Dev.icns
  ICON1024_RES=icon-1024-dev.png
else
  PLIST=packaging/Info.plist
  ICON=assets/AppIcon.icns
  ICON1024=assets/icon-1024.png
  ICON_RES=AppIcon.icns
  ICON1024_RES=icon-1024.png
fi
rm -rf "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
scripts/lib/build-swift.sh
"$BLOOD" build --release -o "$OUT/Contents/MacOS/screamshot"
if [ ! -s "$ICON" ]; then
  echo "build-app: missing $ICON (the .app needs its icon)" >&2
  exit 1
fi
if [ ! -s "$ICON1024" ]; then
  echo "build-app: missing $ICON1024 (the launcher mark)" >&2
  exit 1
fi
cp "$PLIST" "$OUT/Contents/Info.plist"
cp "$ICON" "$OUT/Contents/Resources/$ICON_RES"
cp "$ICON1024" "$OUT/Contents/Resources/$ICON1024_RES"
cp assets/menubar.png assets/menubar@2x.png "$OUT/Contents/Resources/"
rm -rf "$OUT/Contents/Resources/ja.lproj" "$OUT/Contents/Resources/en.lproj"
if [ "$MODE" = "dev" ]; then
  mkdir -p "$OUT/Contents/Resources/ja.lproj" "$OUT/Contents/Resources/en.lproj"
  sed 's/Screamshot/Screamshot Dev/g' packaging/ja.lproj/InfoPlist.strings > "$OUT/Contents/Resources/ja.lproj/InfoPlist.strings"
  sed 's/Screamshot/Screamshot Dev/g' packaging/en.lproj/InfoPlist.strings > "$OUT/Contents/Resources/en.lproj/InfoPlist.strings"
else
  cp -R packaging/ja.lproj "$OUT/Contents/Resources/ja.lproj"
  cp -R packaging/en.lproj "$OUT/Contents/Resources/en.lproj"
fi
rm -rf "$OUT/Contents/Resources/licenses"
cp -R licenses "$OUT/Contents/Resources/licenses"
cp LICENSE "$OUT/Contents/Resources/licenses/LICENSE"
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
echo "built $OUT (${MODE})"
