#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST=${1:-"$ROOT/.blood/mutator"}
if [ ! -d "$DEST/.git" ]; then
  mkdir -p "$(dirname "$DEST")"
  git clone --depth 1 https://github.com/mizchi/mutator.git "$DEST"
fi
export PATH="$HOME/.cargo/bin:$PATH"
export RUSTUP_TOOLCHAIN=${RUSTUP_TOOLCHAIN:-stable}
( cd "$DEST" && cargo build --release --locked -p script-mutator --bin mutator-exec )
echo "mutator-exec: $DEST/target/release/mutator-exec" >&2
