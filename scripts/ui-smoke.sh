#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${1:-/tmp/screamshot-bin}
[ -x "$BIN" ] || { echo "ui-smoke: binary not found: $BIN (run 'blood build --release -o /tmp/screamshot-bin')" >&2; exit 2; }
BASE=${TMPDIR:-/tmp}
BASE=${BASE%/}
WORK=$(mktemp -d "$BASE/screamshot-ui-smoke.XXXXXX")
LOG="$WORK/gui.log"
PID=""
cleanup() {
  if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() {
  echo "ui-smoke: FAIL: $*" >&2
  if [ -f "$LOG" ]; then echo "--- gui.log (tail) ---" >&2; tail -25 "$LOG" >&2; fi
  exit 1
}
wait_for() {
  local pat="$1" limit="$2" file="$3" i=0
  while [ "$i" -lt $((limit * 10)) ]; do
    grep -q "$pat" "$file" 2>/dev/null && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}
wait_count() {
  local pat="$1" want="$2" limit="$3" file="$4" i=0 c=0
  while [ "$i" -lt $((limit * 10)) ]; do
    c=$(grep -c "$pat" "$file" 2>/dev/null || true)
    [ "${c:-0}" -ge "$want" ] && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

if command -v caffeinate >/dev/null 2>&1; then caffeinate -u -t 1 || true; sleep 0.5; fi

if ! "$BIN" capture --fullscreen --out "$WORK/tcc.png" --json > "$WORK/tcc.json" 2>"$WORK/tcc.err"; then
  echo "ui-smoke: SKIPPED (capture preflight failed: display asleep/locked or Screen Recording not granted)"
  if [ -s "$WORK/tcc.json" ]; then sed -n '1p' "$WORK/tcc.json" >&2 || true; fi
  echo "          wake the display / grant Screen Recording, then rerun 'scripts/ui-smoke.sh'"
  exit 0
fi
EXPECT=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["width"], d["height"])' "$WORK/tcc.json")
EXPECT_W=${EXPECT% *}
EXPECT_H=${EXPECT#* }

TOOLS_DIR="$PWD/.blood/dev"
mkdir -p "$TOOLS_DIR"
PROBE="$TOOLS_DIR/ui_probe"
if [ ! -x "$PROBE" ] || [ scripts/lib/ui_probe.swift -nt "$PROBE" ]; then
  command -v swiftc >/dev/null 2>&1 || fail "swiftc not found (install Xcode Command Line Tools)"
  swiftc -O scripts/lib/ui_probe.swift -o "$PROBE" 2>"$WORK/swiftc.err" || { cat "$WORK/swiftc.err" >&2; fail "could not compile scripts/lib/ui_probe.swift"; }
fi

export HOME="$WORK/home"
mkdir -p "$HOME"
export SCREAMSHOT_CONFIG="$WORK/config.toml"
RETINA_1X=${UI_SMOKE_RETINA_1X:-0}
{
  printf 'save.dir = "%s"\nsave.format = "png"\nsave.jpeg_quality = 90\n' "$WORK/out"
  if [ "$RETINA_1X" = "1" ]; then printf 'save.retina_1x = true\n'; fi
} > "$SCREAMSHOT_CONFIG"
SAVE_W=$EXPECT_W
SAVE_H=$EXPECT_H
if [ "$RETINA_1X" = "1" ]; then SAVE_W=$((EXPECT_W / 2)); SAVE_H=$((EXPECT_H / 2)); fi

"$BIN" > "$LOG" 2>&1 &
PID=$!
wait_for 'window_open' 10 "$LOG" || fail "GUI window did not open"
wait_for 'resident hidden=1' 5 "$LOG" || fail "GUI did not start in resident mode"
sleep 0.6
"$PROBE" hotkey 3 cmd+shift+opt
if ! wait_for 'capture_fullscreen ok=1' 25 "$LOG"; then
  if grep -q 'capture_fullscreen ok=0' "$LOG" 2>/dev/null; then fail "GUI fullscreen capture failed (capture_fullscreen ok=0)"; fi
  fail "GUI fullscreen capture did not finish within 25s"
fi
CAP_LINE=$(grep 'capture_fullscreen ok=1' "$LOG" | tail -1)
echo "$CAP_LINE" | grep -Eq "width=${EXPECT_W} height=${EXPECT_H}" || fail "unexpected capture dimensions (expected ${EXPECT_W}x${EXPECT_H}): $CAP_LINE"
sleep 1.0

COPY_COUNT=$(grep -c 'screamshot\[gui\]: copy ok=1' "$LOG" 2>/dev/null || true)
COPY_COUNT=${COPY_COUNT:-0}
HIDE_COUNT=$(grep -c 'launcher hide=1' "$LOG" 2>/dev/null || true)
HIDE_COUNT=${HIDE_COUNT:-0}
"$PROBE" keyto "$PID" c cmd
wait_count 'screamshot\[gui\]: copy ok=1' $((COPY_COUNT + 1)) 10 "$LOG" || fail "GUI copy did not complete within 10s"
COPY_LINE=$(grep 'copy ok=1' "$LOG" | tail -1)
wait_count 'launcher hide=1' $((HIDE_COUNT + 1)) 5 "$LOG" || fail "copy did not close the editor window"

CAP_REOPEN_COUNT=$(grep -c 'screamshot\[gui\]: capture_fullscreen ok=1' "$LOG" 2>/dev/null || true)
CAP_REOPEN_COUNT=${CAP_REOPEN_COUNT:-0}
sleep 0.5
"$PROBE" hotkey 3 cmd+shift+opt
wait_count 'screamshot\[gui\]: capture_fullscreen ok=1' $((CAP_REOPEN_COUNT + 1)) 25 "$LOG" || fail "capture after copy auto-close did not finish"
sleep 0.8

CLIP_COUNT=$(grep -c 'screamshot\[gui\]: load_clipboard ok=1' "$LOG" 2>/dev/null || true)
CLIP_COUNT=${CLIP_COUNT:-0}
"$PROBE" keyto "$PID" l cmd+shift
wait_count 'screamshot\[gui\]: load_clipboard ok=1' $((CLIP_COUNT + 1)) 10 "$LOG" || fail "clipboard load shortcut produced no load_clipboard ok=1 log"
CLIP_LINE=$(grep 'screamshot\[gui\]: load_clipboard ok=1' "$LOG" | tail -1)
echo "$CLIP_LINE" | grep -q "width=${EXPECT_W} height=${EXPECT_H}" || fail "expected full-resolution clipboard image ${EXPECT_W}x${EXPECT_H}, got: $CLIP_LINE"

ZOOM_COUNT=$(grep -c 'screamshot\[gui\]: zoom ok=1' "$LOG" 2>/dev/null || true)
ZOOM_COUNT=${ZOOM_COUNT:-0}
"$PROBE" keyto "$PID" = cmd
wait_count 'screamshot\[gui\]: zoom ok=1' $((ZOOM_COUNT + 1)) 5 "$LOG" || fail "zoom-in shortcut produced no log"
ZOOM_LINE=$(grep 'screamshot\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | grep -q 'zoom_rel=125 ' || fail "expected zoom_rel=125 after Cmd+=, got: $ZOOM_LINE"
"$PROBE" keyto "$PID" 0 cmd
wait_count 'screamshot\[gui\]: zoom ok=1' $((ZOOM_COUNT + 2)) 5 "$LOG" || fail "fit shortcut produced no log"
ZOOM_LINE=$(grep 'screamshot\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | grep -q 'zoom_rel=100 ' || fail "expected zoom_rel=100 after Cmd+0, got: $ZOOM_LINE"
"$PROBE" keyto "$PID" 1 cmd
wait_count 'screamshot\[gui\]: zoom ok=1' $((ZOOM_COUNT + 3)) 5 "$LOG" || fail "1:1 shortcut produced no log"
ZOOM_LINE=$(grep 'screamshot\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | grep -q 'zoom_pct=100 ' || fail "expected zoom_pct=100 after Cmd+1 (1:1), got: $ZOOM_LINE"
"$PROBE" keyto "$PID" 0 cmd
wait_count 'screamshot\[gui\]: zoom ok=1' $((ZOOM_COUNT + 4)) 5 "$LOG" || fail "fit shortcut after 1:1 produced no log"
ZOOM_LINE=$(grep 'screamshot\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | grep -q 'zoom_rel=100 ' || fail "expected zoom_rel=100 after second Cmd+0, got: $ZOOM_LINE"

TOOL_LOG_COUNT=$(grep -c 'screamshot\[gui\]: tool ok=1' "$LOG" 2>/dev/null || true)
TOOL_LOG_COUNT=${TOOL_LOG_COUNT:-0}
for key in v p r e l a t h f s b m u i c; do
  "$PROBE" keyto "$PID" "$key"
  sleep 0.12
done
wait_count 'screamshot\[gui\]: tool ok=1' $((TOOL_LOG_COUNT + 14)) 8 "$LOG" || fail "tool shortcuts did not all trigger"
TOOL_SEQ=$(grep 'screamshot\[gui\]: tool ok=1' "$LOG" | tail -14 | sed -E 's/.* key=([^ ]+).*/\1/' | tr '\n' ' ')
[ "$TOOL_SEQ" = "V R E L A T H F S B M U I C " ] || fail "unexpected tool shortcut sequence: $TOOL_SEQ"
"$PROBE" keyto "$PID" v
sleep 0.2

"$PROBE" keyto "$PID" , cmd
wait_for 'screamshot\[gui\]: settings open=1' 5 "$LOG" || fail "settings shortcut did not open Preferences"
sleep 0.3
CAP_SET_COUNT=$(grep -c 'screamshot\[gui\]: capture_fullscreen ok=1' "$LOG" 2>/dev/null || true)
CAP_SET_COUNT=${CAP_SET_COUNT:-0}
"$PROBE" keyto "$PID" r cmd
wait_count 'screamshot\[gui\]: capture_fullscreen ok=1' $((CAP_SET_COUNT + 1)) 25 "$LOG" || fail "capture from Preferences did not finish"
sleep 0.5
OCR_COUNT=$(grep -c 'screamshot\[gui\]: ocr ok=1' "$LOG" 2>/dev/null || true)
OCR_COUNT=${OCR_COUNT:-0}
"$PROBE" keyto "$PID" o cmd+shift
wait_count 'screamshot\[gui\]: ocr ok=1' $((OCR_COUNT + 1)) 25 "$LOG" || fail "OCR shortcut produced no ocr ok=1 log"
OCR_LINE=$(grep 'screamshot\[gui\]: ocr ok=1' "$LOG" | tail -1)

SAVE_COUNT=$(grep -c 'screamshot\[gui\]: save ok=1' "$LOG" 2>/dev/null || true)
SAVE_COUNT=${SAVE_COUNT:-0}
HIDE_SAVE_COUNT=$(grep -c 'launcher hide=1' "$LOG" 2>/dev/null || true)
HIDE_SAVE_COUNT=${HIDE_SAVE_COUNT:-0}
"$PROBE" keyto "$PID" s cmd
wait_count 'screamshot\[gui\]: save ok=1' $((SAVE_COUNT + 1)) 10 "$LOG" || fail "GUI save did not complete within 10s"
SAVE_LINE=$(grep 'save ok=1' "$LOG" | tail -1)
SAVE_PATH=$(echo "$SAVE_LINE" | sed -E 's/.* path=([^ ]+) bytes=.*/\1/')
[ -f "$SAVE_PATH" ] || fail "save log reported a path that does not exist: $SAVE_PATH"
python3 - "$SAVE_PATH" "$SAVE_W" "$SAVE_H" <<'PY'
import struct, sys
p = sys.argv[1]
ew, eh = int(sys.argv[2]), int(sys.argv[3])
data = open(p, "rb").read()
assert data[:8] == b"\x89PNG\r\n\x1a\n", "saved file is not PNG"
w, h = struct.unpack(">II", data[16:24])
assert (w, h) == (ew, eh), (w, h, ew, eh, p)
assert len(data) > 10000, len(data)
print(f"ui-smoke: saved PNG {w}x{h}, {len(data)} bytes")
PY
wait_count 'launcher hide=1' $((HIDE_SAVE_COUNT + 1)) 5 "$LOG" || fail "save did not close the editor window"

CAP_AFTER_SAVE=$(grep -c 'screamshot\[gui\]: capture_fullscreen ok=1' "$LOG" 2>/dev/null || true)
CAP_AFTER_SAVE=${CAP_AFTER_SAVE:-0}
sleep 0.5
"$PROBE" hotkey 3 cmd+shift+opt
wait_count 'screamshot\[gui\]: capture_fullscreen ok=1' $((CAP_AFTER_SAVE + 1)) 25 "$LOG" || fail "capture after save auto-close did not finish"
sleep 0.8
"$PROBE" activate "$PID" >/dev/null 2>&1 || true
sleep 0.2

PIN_COUNT=$(grep -c 'screamshot\[gui\]: pin ok=1' "$LOG" 2>/dev/null || true)
PIN_COUNT=${PIN_COUNT:-0}
"$PROBE" keyto "$PID" p cmd+shift
wait_count 'screamshot\[gui\]: pin ok=1' $((PIN_COUNT + 1)) 8 "$LOG" || fail "pin shortcut produced no pin ok=1 log"
PIN_LINE=$(grep 'screamshot\[gui\]: pin ok=1' "$LOG" | tail -1)

kill "$PID" 2>/dev/null || true
wait "$PID" 2>/dev/null || true
PID=""
echo "ui-smoke: OK (save.retina_1x=$RETINA_1X, saved ${SAVE_W}x${SAVE_H})"
echo "  $CAP_LINE"
echo "  $SAVE_LINE"
echo "  $COPY_LINE"
echo "  $ZOOM_LINE"
echo "  $PIN_LINE"
echo "  $OCR_LINE"
LOCKED=$(ioreg -n Root -d1 2>/dev/null | grep -o '"CGSSessionScreenIsLocked"=[A-Za-z]*' | head -1 || true)
case "$LOCKED" in
  *Yes*) echo "  NOTE: the session is locked; captured frames are the lock screen. Functional checks ran; visual/clean-capture checks need an unlocked session." ;;
esac
echo "  clean-capture is not asserted automatically (log/file checks only); verify visually when changing capture hide logic."
