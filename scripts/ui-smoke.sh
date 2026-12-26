#!/bin/bash
# Fast GUI smoke test: launch the unbundled binary, capture fullscreen with Cmd+R,
# save with Cmd+S, copy with Cmd+C, and verify via structured stderr logs + files.
# No screenshots are read and no user config/Pictures directory is touched.
#
# Requirements: Screen Recording + Accessibility permission for the launching terminal,
# Xcode CLT (swiftc), and a built binary (make build). Without Screen Recording it
# prints SKIPPED and exits 0 so headless environments are not broken.
#
# Warm-ish runtime: ~10–12 s (warm build + worker capture hide pump + launch + checks).
# When the macOS session is locked, key events addressed to the PID still drive the app;
# capture/save/copy/zoom are checked, but the captured frames are the lock screen. Visual
# and mouse-driven checks need an unlocked session.
# The expected capture dimensions are read from the CLI preflight, so it works on
# any display instead of assuming 3420x2214.
# Usage: scripts/ui-smoke.sh [/tmp/sanguine-bin]
#        UI_SMOKE_RETINA_1X=1 scripts/ui-smoke.sh [/tmp/sanguine-bin]  # expect half-size saved PNG
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${1:-/tmp/sanguine-bin}
[ -x "$BIN" ] || { echo "ui-smoke: binary not found: $BIN (run 'make build')" >&2; exit 2; }
BASE=${TMPDIR:-/tmp}
BASE=${BASE%/}
WORK=$(mktemp -d "$BASE/sanguine-ui-smoke.XXXXXX")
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
wait_for() { # wait_for <pattern> <seconds> <file>
  local pat="$1" limit="$2" file="$3" i=0
  while [ "$i" -lt $((limit * 10)) ]; do
    grep -q "$pat" "$file" 2>/dev/null && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}
wait_count() { # wait_count <pattern> <minimum-count> <seconds> <file>
  local pat="$1" want="$2" limit="$3" file="$4" i=0 c=0
  while [ "$i" -lt $((limit * 10)) ]; do
    c=$(grep -c "$pat" "$file" 2>/dev/null || true)
    [ "${c:-0}" -ge "$want" ] && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

# Wake the display if it went to sleep; screen capture fails without an NSError while asleep.
if command -v caffeinate >/dev/null 2>&1; then caffeinate -u -t 1 || true; sleep 0.5; fi

# TCC/display preflight through the shared CLI capture core (short-lived, no GUI).
if ! "$BIN" capture --fullscreen --out "$WORK/tcc.png" --json > "$WORK/tcc.json" 2>"$WORK/tcc.err"; then
  echo "ui-smoke: SKIPPED (capture preflight failed: display asleep/locked or Screen Recording not granted)"
  if [ -s "$WORK/tcc.json" ]; then sed -n '1p' "$WORK/tcc.json" >&2 || true; fi
  echo "          wake the display / grant Screen Recording, then rerun 'make ui-smoke'"
  exit 0
fi
EXPECT=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["width"], d["height"])' "$WORK/tcc.json")
EXPECT_W=${EXPECT% *}
EXPECT_H=${EXPECT#* }

# Compile the CGEvent probe once into .blood/dev (git-ignored, incremental by mtime).
TOOLS_DIR="$PWD/.blood/dev"
mkdir -p "$TOOLS_DIR"
PROBE="$TOOLS_DIR/ui_probe"
if [ ! -x "$PROBE" ] || [ scripts/ui_probe.swift -nt "$PROBE" ]; then
  command -v swiftc >/dev/null 2>&1 || fail "swiftc not found (install Xcode Command Line Tools)"
  swiftc -O scripts/ui_probe.swift -o "$PROBE" 2>"$WORK/swiftc.err" || { cat "$WORK/swiftc.err" >&2; fail "could not compile scripts/ui_probe.swift"; }
fi

# Isolated HOME + config so the user's ~/.config, last-area and ~/Pictures are untouched.
export HOME="$WORK/home"
mkdir -p "$HOME"
export SANGUINE_CONFIG="$WORK/config.toml"
RETINA_1X=${UI_SMOKE_RETINA_1X:-0}
{
  printf 'save.dir = "%s"\nsave.format = "png"\nsave.jpeg_quality = 90\n' "$WORK/out"
  if [ "$RETINA_1X" = "1" ]; then printf 'save.retina_1x = true\n'; fi
} > "$SANGUINE_CONFIG"
SAVE_W=$EXPECT_W
SAVE_H=$EXPECT_H
if [ "$RETINA_1X" = "1" ]; then SAVE_W=$((EXPECT_W / 2)); SAVE_H=$((EXPECT_H / 2)); fi

"$BIN" > "$LOG" 2>&1 &
PID=$!
wait_for 'window_open' 10 "$LOG" || fail "GUI window did not open"
sleep 0.6
# Activate (do NOT click the window center: the empty-state hero buttons now sit there;
# a focus click could press "Capture Area" and open an overlay instead of the editor).
"$PROBE" activate "$PID" >/dev/null 2>&1 || true
sleep 0.2
"$PROBE" keyto "$PID" r cmd
if ! wait_for 'capture_fullscreen ok=1' 25 "$LOG"; then
  if grep -q 'capture_fullscreen ok=0' "$LOG" 2>/dev/null; then fail "GUI fullscreen capture failed (capture_fullscreen ok=0)"; fi
  fail "GUI fullscreen capture did not finish within 25s"
fi
CAP_LINE=$(grep 'capture_fullscreen ok=1' "$LOG" | tail -1)
echo "$CAP_LINE" | grep -Eq "width=${EXPECT_W} height=${EXPECT_H}" || fail "unexpected capture dimensions (expected ${EXPECT_W}x${EXPECT_H}): $CAP_LINE"
sleep 1.0

"$PROBE" activate "$PID" >/dev/null 2>&1 || true
sleep 0.2
"$PROBE" keyto "$PID" s cmd
wait_for 'save ok=1' 10 "$LOG" || fail "GUI save did not complete within 10s"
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

"$PROBE" keyto "$PID" c cmd
wait_for 'copy ok=1' 10 "$LOG" || fail "GUI copy did not complete within 10s"
COPY_LINE=$(grep 'copy ok=1' "$LOG" | tail -1)

# Zoom shortcuts: Cmd+= (in -> 125% of fit), Cmd+0 (fit -> 100%), Cmd+1 (1:1 -> ~395%), Cmd+0.
ZOOM_COUNT=$(grep -c 'sanguine\[gui\]: zoom ok=1' "$LOG" 2>/dev/null || true)
ZOOM_COUNT=${ZOOM_COUNT:-0}
"$PROBE" keyto "$PID" = cmd
wait_count 'sanguine\[gui\]: zoom ok=1' $((ZOOM_COUNT + 1)) 5 "$LOG" || fail "zoom-in shortcut produced no log"
ZOOM_LINE=$(grep 'sanguine\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | grep -q 'zoom=125 ' || fail "expected zoom=125 after Cmd+=, got: $ZOOM_LINE"
"$PROBE" keyto "$PID" 0 cmd
wait_count 'sanguine\[gui\]: zoom ok=1' $((ZOOM_COUNT + 2)) 5 "$LOG" || fail "fit shortcut produced no log"
ZOOM_LINE=$(grep 'sanguine\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | grep -q 'zoom=100 ' || fail "expected zoom=100 after Cmd+0, got: $ZOOM_LINE"
"$PROBE" keyto "$PID" 1 cmd
wait_count 'sanguine\[gui\]: zoom ok=1' $((ZOOM_COUNT + 3)) 5 "$LOG" || fail "1:1 shortcut produced no log"
ZOOM_LINE=$(grep 'sanguine\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | awk '{ for (i=1;i<=NF;i++) if ($i ~ /^zoom=/) { split($i,a,"="); exit !(a[2] >= 300) } }' || fail "expected zoom >= 300% after Cmd+1 (1:1), got: $ZOOM_LINE"
"$PROBE" keyto "$PID" 0 cmd
wait_count 'sanguine\[gui\]: zoom ok=1' $((ZOOM_COUNT + 4)) 5 "$LOG" || fail "fit shortcut after 1:1 produced no log"
ZOOM_LINE=$(grep 'sanguine\[gui\]: zoom ok=1' "$LOG" | tail -1)
echo "$ZOOM_LINE" | grep -q 'zoom=100 ' || fail "expected zoom=100 after second Cmd+0, got: $ZOOM_LINE"

# OCR (Cmd+Shift+O) then Pin (Cmd+Shift+P); both are verified through structured logs.
# OCR runs before Pin because the pin window becomes key and would swallow the editor shortcut.
OCR_COUNT=$(grep -c 'sanguine\[gui\]: ocr ok=1' "$LOG" 2>/dev/null || true)
OCR_COUNT=${OCR_COUNT:-0}
"$PROBE" keyto "$PID" o cmd+shift
wait_count 'sanguine\[gui\]: ocr ok=1' $((OCR_COUNT + 1)) 25 "$LOG" || fail "OCR shortcut produced no ocr ok=1 log"
OCR_LINE=$(grep 'sanguine\[gui\]: ocr ok=1' "$LOG" | tail -1)

PIN_COUNT=$(grep -c 'sanguine\[gui\]: pin ok=1' "$LOG" 2>/dev/null || true)
PIN_COUNT=${PIN_COUNT:-0}
"$PROBE" keyto "$PID" p cmd+shift
wait_count 'sanguine\[gui\]: pin ok=1' $((PIN_COUNT + 1)) 8 "$LOG" || fail "pin shortcut produced no pin ok=1 log"
PIN_LINE=$(grep 'sanguine\[gui\]: pin ok=1' "$LOG" | tail -1)

# Quit cleanly (the window-close path is not required for this smoke test).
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
