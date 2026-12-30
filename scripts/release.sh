#!/bin/bash
set -euo pipefail
PUBLISH=0
NOTES=""
while [ $# -gt 0 ]; do
  case "$1" in
    --publish)
      PUBLISH=1
      [ -s "${2:-}" ] || { echo "release: --publish needs a non-empty release notes file" >&2; exit 2; }
      NOTES="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
      shift
      ;;
    -h|--help)
      echo "usage: scripts/release.sh [--publish <notes.md>]"
      echo "  builds and verifies dist/release/Screamshot-<version>-arm64.{dmg,zip} and SHA256SUMS.txt"
      echo "  --publish  also tag the pushed main commit and create the GitHub release with these notes"
      exit 0
      ;;
    *) echo "release: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
cd "$(dirname "$0")/.."
fail() { echo "release: $1" >&2; exit 1; }

VERSION=$(sed -n 's/^pub const VERSION: str = "\(.*\)"$/\1/p' core/version.blood)
[ -n "$VERSION" ] || fail "no version in core/version.blood"
TAG="v$VERSION"
IDENTITY=${SCREAMSHOT_SIGN_IDENTITY:-"Screamshot Local Signing"}
grep -qF "version: \"$VERSION\"" package.blood || fail "package.blood is not $VERSION"
for readme in README.md README.en.md; do
  grep -qF "version-$VERSION-" "$readme" || fail "the $readme badge is not $VERSION"
done
for plist in packaging/Info.plist packaging/Info-dev.plist; do
  [ "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$VERSION" ] || fail "$plist is not $VERSION"
done

if [ "$PUBLISH" = "1" ]; then
  [ -z "$(git status --porcelain --untracked-files=no)" ] || fail "commit or stash your changes first"
  git fetch --quiet origin main
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "HEAD is not the pushed main"
  [ -z "$(git ls-remote --tags origin "refs/tags/$TAG")" ] || fail "$TAG already exists"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/screamshot-release.XXXXXX")
MOUNT="$WORK/mount"
cleanup() {
  if [ -d "$MOUNT" ]; then hdiutil detach "$MOUNT" -quiet || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

BIN="$WORK/screamshot" DEV_BIN="$WORK/screamshot-dev" scripts/verify.sh --fast

APP="$WORK/stage/Screamshot.app"
scripts/build-app.sh --prod "$APP"

check_app() {
  codesign --verify --deep --strict "$1" || fail "$2: broken signature"
  local signature
  signature=$(codesign -dv --verbose=2 "$1" 2>&1)
  grep -qxF "Authority=$IDENTITY" <<<"$signature" || fail "$2: not signed by $IDENTITY"
  [ "$(lipo -archs "$1/Contents/MacOS/screamshot")" = "arm64" ] || fail "$2: not an arm64 binary"
  [ "$("$1/Contents/MacOS/screamshot" --version)" = "screamshot $VERSION" ] || fail "$2: wrong --version"
}
check_app "$APP" "app"

OUT=dist/release
NAME="Screamshot-$VERSION-arm64"
mkdir -p "$OUT"
rm -f "$OUT/$NAME.dmg" "$OUT/$NAME.zip" "$OUT/SHA256SUMS.txt"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/$NAME.zip"
ln -s /Applications "$WORK/stage/Applications"
hdiutil create -quiet -volname "Screamshot $VERSION" -srcfolder "$WORK/stage" -fs HFS+ -format UDZO "$OUT/$NAME.dmg"

mkdir "$WORK/unzipped" "$MOUNT"
ditto -x -k "$OUT/$NAME.zip" "$WORK/unzipped"
check_app "$WORK/unzipped/Screamshot.app" "zip"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MOUNT" "$OUT/$NAME.dmg"
check_app "$MOUNT/Screamshot.app" "dmg"
[ "$(readlink "$MOUNT/Applications")" = "/Applications" ] || fail "dmg: no Applications link"
(cd "$OUT" && shasum -a 256 "$NAME.dmg" "$NAME.zip" | tee SHA256SUMS.txt)
echo "release: built $OUT/$NAME.{dmg,zip}"

if [ "$PUBLISH" = "1" ]; then
  gh release create "$TAG" "$OUT/$NAME.dmg" "$OUT/$NAME.zip" "$OUT/SHA256SUMS.txt" \
    --target "$(git rev-parse HEAD)" --title "Screamshot $VERSION" --notes-file "$NOTES" --latest
fi
