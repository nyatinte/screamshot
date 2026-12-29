#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
INSTALL_DIR=${1:-/Applications}
if [ -z "$INSTALL_DIR" ]; then
  echo "install-app: INSTALL_DIR is empty" >&2
  exit 2
fi
scripts/build-app.sh --prod
mkdir -p "$INSTALL_DIR"
rm -rf "$INSTALL_DIR/Screamshot.app"
ditto dist/Screamshot.app "$INSTALL_DIR/Screamshot.app"
echo "installed: $INSTALL_DIR/Screamshot.app"
echo "Signed with a stable identity when available, so Screen Recording permission survives rebuilds. First install on a new machine: run scripts/lib/setup-signing.sh once, then grant Screen Recording after the first launch and restart Screamshot."
