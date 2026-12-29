#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"
BLOOD_BIN=${BLOOD:-$(command -v blood || true)}
if [ -z "$BLOOD_BIN" ] && [ -x "$HOME/.local/blood/blood" ]; then
  BLOOD_BIN="$HOME/.local/blood/blood"
fi
BLOOD_BIN=${BLOOD_BIN:-blood}
MUTATOR_DIR=${MUTATOR_DIR:-.blood/mutator}
MUTATOR_EXEC="$MUTATOR_DIR/target/release/mutator-exec"
MUTATOR_TARGETS=${MUTATOR_TARGETS:-core/viewport.blood,core/scroll.blood}
DEV_BIN=${DEV_BIN:-/tmp/screamshot-dev-bin}
MODE=${1:-run}
case "$MODE" in
  setup)
    scripts/mutator-setup.sh "$MUTATOR_DIR"
    exit 0
    ;;
  run|list) ;;
  *)
    echo "usage: scripts/mutation.sh [run|list|setup]" >&2
    exit 2
    ;;
esac
if [ ! -x "$MUTATOR_EXEC" ]; then
  scripts/mutator-setup.sh "$MUTATOR_DIR"
fi
"$BLOOD_BIN" build --release -o "$DEV_BIN" devtool_main.blood >&2
if [ "$MODE" = "list" ]; then
  BLOOD="$BLOOD_BIN" BLOOD_MUTATOR_TARGETS="$MUTATOR_TARGETS" "$MUTATOR_EXEC" --all --list --json -- "$DEV_BIN" mutator
else
  BLOOD="$BLOOD_BIN" BLOOD_MUTATOR_TARGETS="$MUTATOR_TARGETS" "$MUTATOR_EXEC" --all --json -- "$DEV_BIN" mutator
fi
