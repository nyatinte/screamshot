#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${BIN:-/tmp/screamshot-bin}
DEV_BIN=${DEV_BIN:-/tmp/screamshot-dev-bin}
FAST=0
for a in "$@"; do [ "$a" = "--fast" ] && FAST=1; done
BLOOD=${BLOOD:-blood}
export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"
scripts/lib/build-swift.sh
"$BLOOD" check
"$BLOOD" lint
"$BLOOD" build --release -o "$BIN"
"$BLOOD" build --release -o "$DEV_BIN" devtool_main.blood
"$DEV_BIN" check-rules
"$BLOOD" test
"$DEV_BIN" smoke --bin "$BIN"
if [ "$FAST" = "0" ]; then
  "$BLOOD" bench --samples 5
fi
