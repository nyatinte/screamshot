#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"
BLOOD=${BLOOD:-blood}
BIN=${BIN:-/tmp/screamshot-bin}
FAST=0
case "${1:-}" in
  --fast) FAST=1 ;;
  "") ;;
  *)
    echo "usage: scripts/verify.sh [--fast]" >&2
    exit 2
    ;;
esac
"$BLOOD" check
"$BLOOD" lint
python3 scripts/check_rules.py
"$BLOOD" test
"$BLOOD" build --release -o "$BIN"
scripts/smoke.sh "$BIN"
if [ "$FAST" = "0" ]; then
  "$BLOOD" bench --samples 5
fi
