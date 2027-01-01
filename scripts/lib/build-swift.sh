#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
SRC="native/screamshot_iterseg.swift"
OUT_DIR="native/build"
OBJ="$OUT_DIR/screamshot_iterseg.o"
LIB="$OUT_DIR/libscream_iterseg.a"
mkdir -p "$OUT_DIR"
if [ ! -f "$LIB" ] || [ "$SRC" -nt "$LIB" ]; then
  swiftc -O -target arm64-apple-macos15.0 -parse-as-library -emit-object "$SRC" -o "$OBJ"
  rm -f "$LIB"
  ar rcs "$LIB" "$OBJ"
  rm -f "$OBJ"
fi
