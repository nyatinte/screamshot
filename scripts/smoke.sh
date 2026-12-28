#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${1:-/tmp/screamshot-bin}
if [ ! -x "$BIN" ]; then
  echo "smoke: binary not found: $BIN (run 'blood build --release -o /tmp/screamshot-bin' first)" >&2
  exit 2
fi
BASE=${TMPDIR:-/tmp}
BASE=${BASE%/}
WORK=$(mktemp -d "$BASE/screamshot-smoke.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home"
mkdir -p "$HOME"

fail() { echo "smoke: FAIL: $*" >&2; exit 1; }

"$BIN" --version | grep -qx 'screamshot 1\.0\.0' || fail "--version mismatch"
"$BIN" --help | grep -q 'screamshot annotate' || fail "--help missing annotate"
"$BIN" annotate --help | grep -q -- '--ops' || fail "annotate --help missing --ops"
"$BIN" capture --help | grep -q -- '--area' || fail "capture --help missing --area"
"$BIN" ocr --help | grep -q -- '--strip-newlines' || fail "ocr --help missing --strip-newlines"
"$BIN" config --help | grep -q 'config set' || fail "config --help missing set"

python3 - "$WORK" <<'PY'
import sys
from pathlib import Path
work = Path(sys.argv[1])
w, h = 200, 120
row = bytearray()
for x in range(w):
    row += bytes(((x * 255) // w, 80, 200 - (x * 200) // w))
with open(work / "in.ppm", "wb") as f:
    f.write(b"P6\n%d %d\n255\n" % (w, h))
    for y in range(h):
        f.write(row)
ops = {
    "backdrop": {"enabled": True, "mode": "gradient", "color": "#0b1220", "color2": "#334155", "margin": 10, "radius": 6, "shadow": True},
    "ops": [
        {"op": "rect", "x": 10, "y": 10, "w": 40, "h": 25, "color": "#ff3b30", "fill": "#ff3b3080", "width": 4},
        {"op": "ellipse", "x": 60, "y": 10, "w": 40, "h": 25, "color": "#34c759", "fill": "#34c75940"},
        {"op": "line", "x1": 10, "y1": 50, "x2": 45, "y2": 65, "color": "#0a84ff"},
        {"op": "arrow", "x1": 55, "y1": 50, "x2": 95, "y2": 70, "color": "#ffd60a"},
        {"op": "text", "x": 110, "y": 15, "text": "SMOKE 123", "color": "#ffffff", "size": 14},
        {"op": "highlight", "x": 105, "y": 40, "w": 70, "h": 10, "color": "#ffeb3b", "opacity": 0.4},
        {"op": "freehand", "points": [[10, 85], [30, 78], [50, 92], [70, 80]], "color": "#ff375f", "width": 3},
        {"op": "spotlight", "x": 100, "y": 60, "w": 50, "h": 30, "opacity": 0.5},
        {"op": "blur", "x": 160, "y": 60, "w": 25, "h": 25, "radius": 4},
        {"op": "pixelate", "x": 160, "y": 90, "w": 25, "h": 22, "block": 5},
    ],
}
import json
(work / "ops.json").write_text(json.dumps(ops))
PY

"$BIN" annotate --in "$WORK/in.ppm" --ops "$WORK/ops.json" --out "$WORK/out.png" --json > "$WORK/ann.json" 2>"$WORK/ann.err" || { cat "$WORK/ann.err" >&2; fail "annotate PNG exited non-zero"; }
python3 - "$WORK" <<'PY'
import json, struct, sys
from pathlib import Path
work = Path(sys.argv[1])
r = json.loads((work / "ann.json").read_text())
assert r["ok"] is True, r
assert r["format"] == "png" and r["ops"] == 10, r
assert (r["width"], r["height"]) == (220, 140), r
assert r["bytes"] > 1000 and r["timings_ms"]["total"] >= 0, r
data = (work / "out.png").read_bytes()
assert data[:8] == b"\x89PNG\r\n\x1a\n"
assert struct.unpack(">II", data[16:24]) == (220, 140)
PY

"$BIN" annotate --in "$WORK/in.ppm" --ops "$WORK/ops.json" --out "$WORK/out.jpg" --format jpeg --quality 80 --json > "$WORK/ann-jpg.json" 2>"$WORK/ann-jpg.err" || { cat "$WORK/ann-jpg.err" >&2; fail "annotate JPEG exited non-zero"; }
python3 - "$WORK" <<'PY'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
r = json.loads((work / "ann-jpg.json").read_text())
assert r["ok"] is True and r["format"] == "jpeg" and r["ops"] == 10, r
data = (work / "out.jpg").read_bytes()
assert data[:2] == b"\xff\xd8", "not a JPEG"
PY

"$BIN" config set save.format jpeg --json > "$WORK/set.json" 2>"$WORK/set.err" || { cat "$WORK/set.err" >&2; fail "config set failed"; }
python3 - "$WORK" <<'PY'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
r = json.loads((work / "set.json").read_text())
assert r == {"ok": True, "path": str(work / "home" / ".config" / "screamshot" / "config.toml"), "key": "save.format", "value": "jpeg"}, r
PY
[ "$("$BIN" config get save.format)" = "jpeg" ] || fail "config get mismatch"
"$BIN" config set general.window_background TRANSPARENT --json > "$WORK/setbg.json" 2>"$WORK/setbg.err" || fail "config set window_background failed"
"$BIN" config set general.window_background_color '#A1B2C3' --json > "$WORK/setbgc.json" 2>"$WORK/setbgc.err" || fail "config set window_background_color failed"
"$BIN" config set general.window_background_preset MIDNIGHT --json > "$WORK/setbgp.json" 2>"$WORK/setbgp.err" || fail "config set window_background_preset failed"
python3 - "$WORK" <<'PY'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
for name, key, value in [("setbg", "general.window_background", "transparent"), ("setbgc", "general.window_background_color", "#a1b2c3"), ("setbgp", "general.window_background_preset", "midnight")]:
    r = json.loads((work / f"{name}.json").read_text())
    assert r["ok"] is True and r["key"] == key and r["value"] == value, r
PY
[ "$("$BIN" config get general.window_background)" = "transparent" ] || fail "config get window_background mismatch"
[ "$("$BIN" config get general.window_background_color)" = "#a1b2c3" ] || fail "config get window_background_color mismatch"
[ "$("$BIN" config get general.window_background_preset)" = "midnight" ] || fail "config get window_background_preset mismatch"
"$BIN" config list --json > "$WORK/list.json" 2>"$WORK/list.err" || fail "config list failed"
python3 - "$WORK" <<'PY'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
r = json.loads((work / "list.json").read_text())
assert r["ok"] is True and len(r["entries"]) == 43, r
keys = {e["key"] for e in r["entries"]}
assert "scroll.max_height" in keys and "hotkeys.area" in keys
assert "general.window_background" in keys and "general.window_background_color" in keys
assert "general.window_background_preset" in keys
entries = {e["key"]: e["value"] for e in r["entries"]}
assert entries["general.window_background"] == "transparent", entries["general.window_background"]
assert entries["general.window_background_color"] == "#a1b2c3", entries["general.window_background_color"]
assert entries["general.window_background_preset"] == "midnight", entries["general.window_background_preset"]
PY

set +e
"$BIN" config set save.format gif --json > "$WORK/bad.json" 2>/dev/null
rc_bad=$?
printf 'save.format = "gif"\n' > "$HOME/.config/screamshot/config.toml"
"$BIN" config get save.format --json > "$WORK/corrupt.json" 2>/dev/null
rc_corrupt=$?
set -e
[ "$rc_bad" -eq 2 ] || fail "invalid config set should exit 2 (got $rc_bad)"
[ "$rc_corrupt" -eq 1 ] || fail "corrupt config should exit 1 (got $rc_corrupt)"
python3 - "$WORK" <<'PY'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
bad = json.loads((work / "bad.json").read_text())
assert bad["ok"] is False and bad["error"]["code"] == "usage", bad
corrupt = json.loads((work / "corrupt.json").read_text())
assert corrupt["ok"] is False and corrupt["error"]["code"] == "config_failed", corrupt
PY

python3 - "$WORK" <<'PY'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
w, h = 40, 30
row = bytearray()
for x in range(w):
    row += bytes((255, (x * 255) // w, 40))
with open(work / "ov.ppm", "wb") as f:
    f.write(b"P6\n%d %d\n255\n" % (w, h))
    for _ in range(h):
        f.write(row)
base = {"x": 10, "y": 10, "w": 20, "h": 12, "color": "#ff3b30", "fill": "#ff3b3080", "width": 2}
overlay = {"op": "overlay", "x": 50, "y": 20, "w": 30, "h": 20, "src": str(work / "ov.ppm"), "opacity": 0.9}
(work / "ops-overlay.json").write_text(json.dumps({"ops": [{"op": "rect", **base}, overlay]}))
(work / "ops-canvas.json").write_text(json.dumps({
    "canvas": {"crop": [20, 10, 100, 60], "rotate": 90, "resize": [120, 80]},
    "ops": [{"op": "rect", "x": 5, "y": 6, "w": 10, "h": 8, "color": "#0a84ff"}],
}))
(work / "ops-bad.json").write_text(json.dumps({"ops": [{"op": "bogus"}]}))
(work / "ops-bad-overlay.json").write_text(json.dumps({"ops": [{"op": "overlay", "src": str(work / "missing.ppm"), "x": 0, "y": 0, "w": 10, "h": 10}]}))
(work / "not-an-image.txt").write_text("this is not an image")
PY

"$BIN" annotate --in "$WORK/in.ppm" --ops "$WORK/ops-overlay.json" --out "$WORK/overlay.png" --json > "$WORK/overlay.json" 2>"$WORK/overlay.err" || { cat "$WORK/overlay.err" >&2; fail "overlay annotate failed"; }
python3 - "$WORK" <<'PY'
import json, struct, sys
from pathlib import Path
work = Path(sys.argv[1])
r = json.loads((work / "overlay.json").read_text())
assert r["ok"] is True and (r["width"], r["height"]) == (200, 120) and r["ops"] == 2, r
data = (work / "overlay.png").read_bytes()
assert struct.unpack(">II", data[16:24]) == (200, 120)
assert data != (work / "out.png").read_bytes()
PY

"$BIN" annotate --in "$WORK/in.ppm" --ops "$WORK/ops-canvas.json" --out "$WORK/canvas.png" --json > "$WORK/canvas.json" 2>"$WORK/canvas.err" || { cat "$WORK/canvas.err" >&2; fail "canvas annotate failed"; }
python3 - "$WORK" <<'PY'
import json, struct, sys
from pathlib import Path
work = Path(sys.argv[1])
r = json.loads((work / "canvas.json").read_text())
assert r["ok"] is True and (r["width"], r["height"]) == (120, 80) and r["ops"] == 1, r
data = (work / "canvas.png").read_bytes()
assert struct.unpack(">II", data[16:24]) == (120, 80)
PY

run_err() {
  local want_rc="$1" want_code="$2" out="$3"; shift 3
  set +e
  "$BIN" "$@" > "$out" 2>/dev/null
  local rc=$?
  set -e
  [ "$rc" -eq "$want_rc" ] || fail "expected exit $want_rc, got $rc for: $*"
  python3 - "$out" "$want_code" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("ok") is False and d["error"]["code"] == sys.argv[2], d
PY
}
run_err 2 usage "$WORK/e-badop.json" annotate --in "$WORK/in.ppm" --ops "$WORK/ops-bad.json" --out "$WORK/e-badop.png" --json
run_err 1 io_failed "$WORK/e-missing.json" annotate --in "$WORK/nope.ppm" --ops "$WORK/ops.json" --out "$WORK/e.png" --json
run_err 1 decode_failed "$WORK/e-decode.json" annotate --in "$WORK/not-an-image.txt" --ops "$WORK/ops.json" --out "$WORK/e.png" --json
run_err 1 io_failed "$WORK/e-overlay.json" annotate --in "$WORK/in.ppm" --ops "$WORK/ops-bad-overlay.json" --out "$WORK/e.png" --json

echo "smoke: OK (help/version, annotate 10 ops + overlay + canvas + 4 error paths, config 43 keys + errors)"
