#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
INSTALL_DIR=${1:-/Applications}
if [ -z "$INSTALL_DIR" ]; then
  echo "install-app: INSTALL_DIR is empty" >&2
  exit 2
fi
scripts/build-app.sh
mkdir -p "$INSTALL_DIR"
rm -rf "$INSTALL_DIR/Screamshot.app"
ditto dist/Screamshot.app "$INSTALL_DIR/Screamshot.app"
echo "installed: $INSTALL_DIR/Screamshot.app"
echo "First launch or after reinstall: grant Screen Recording in System Settings > Privacy & Security > Screen Recording, then restart Screamshot (ad-hoc signature changes on rebuild)."
