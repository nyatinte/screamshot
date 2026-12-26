#!/usr/bin/env python3
"""Time macOS's built-in screencapture as the incumbent capture baseline.

Needs Screen Recording permission for the process that runs it (TCC).
Writes JSON to stdout: median/min/p95 milliseconds and PNG byte sizes,
or the tool's error when permission is missing.
"""
import json, os, statistics, subprocess, sys, tempfile, time

SCREENCAPTURE = "/usr/sbin/screencapture"
TRIALS = int(os.environ.get("TRIALS", "10"))

CASES = {
    "fullscreen": [],
    "area_800x600": ["-R", "100,100,800,600"],
}

def run_case(name, extra):
    times, sizes, error = [], [], None
    with tempfile.TemporaryDirectory(prefix="bloodshot-cap-") as d:
        out = os.path.join(d, "shot.png")
        # one warm-up attempt
        subprocess.run([SCREENCAPTURE, "-x", "-t", "png", *extra, out], capture_output=True)
        perms = subprocess.run([SCREENCAPTURE, "-x", "-t", "png", *extra, out], capture_output=True)
        if perms.returncode != 0:
            msg = (perms.stderr or perms.stdout).decode(errors="replace").strip()
            return {"ok": False, "error": msg or f"exit {perms.returncode}"}
        for _ in range(TRIALS):
            if os.path.exists(out):
                os.remove(out)
            t0 = time.perf_counter()
            p = subprocess.run([SCREENCAPTURE, "-x", "-t", "png", *extra, out], capture_output=True)
            dt = (time.perf_counter() - t0) * 1000.0
            if p.returncode != 0 or not os.path.exists(out):
                return {"ok": False, "error": (p.stderr or p.stdout).decode(errors="replace").strip()}
            times.append(dt)
            sizes.append(os.path.getsize(out))
    times.sort()
    return {
        "ok": True,
        "trials": TRIALS,
        "median_ms": round(statistics.median(times), 2),
        "min_ms": round(times[0], 2),
        "p95_ms": round(times[min(len(times) - 1, int(len(times) * 0.95))], 2),
        "median_png_bytes": int(statistics.median(sizes)),
    }

def main():
    print(json.dumps({name: run_case(name, extra) for name, extra in CASES.items()}, indent=2))

if __name__ == "__main__":
    main()
