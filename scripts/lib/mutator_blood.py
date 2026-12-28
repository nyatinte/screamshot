"""Blood mutation-testing adapter for mizchi/mutator's external runner protocol.

Usage (via the Rust host built from https://github.com/mizchi/mutator):

    mutator-exec --all --json -- python3 scripts/lib/mutator_blood.py

The host runs `describe`, `fingerprint`, `baseline`, `discover`, `execute` as
separate stdin/stdout JSON exchanges. This adapter:
  * discovers comparison / logical / boolean mutants in selected Blood source files,
  * runs the project's Blood tests against each mutant (serially; in-place edit and restore),
  * reports CaughtMutant / MissedMutant / Unviable / Timeout per ID.

Scope and operators are intentionally curated for fast, meaningful runs on the
pure-logic modules. Override with BLOOD_MUTATOR_TARGETS (comma-separated).
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

DEFAULT_TARGETS = [
    "core/viewport.blood",
    "core/scroll.blood",
    "annotate/annotations.blood",
    "url/url.blood",
]

TESTS = {
    "core/viewport.blood": ["core/viewport.blood"],
    "core/scroll.blood": ["core/scroll.blood", "core/tests/scroll_tests.blood"],
    "annotate/annotations.blood": ["annotate/annotations.blood"],
    "url/url.blood": ["url/url.blood"],
    "settings/core.blood": ["settings/core.blood"],
    "cli/cli.blood": ["cli/cli.blood"],
    "vision/ocr.blood": ["vision/ocr.blood"],
    "cli/annotate_cmd.blood": ["cli/annotate_cmd.blood"],
}

OPERATORS = [
    ("==", "!=", "cmp_eq_to_ne"),
    ("!=", "==", "cmp_ne_to_eq"),
    ("<=", "<", "cmp_le_to_lt"),
    (">=", ">", "cmp_ge_to_gt"),
    ("&&", "||", "and_to_or"),
    ("||", "&&", "or_to_and"),
    ("<", "<=", "cmp_lt_to_le"),
    (">", ">=", "cmp_gt_to_ge"),
    ("true", "false", "bool_true_to_false"),
    ("false", "true", "bool_false_to_true"),
]

OP_RE = re.compile("|".join(re.escape(old) for old, _, _ in OPERATORS))
OP_MAP = {old: (new, name) for old, new, name in OPERATORS}


def blood_bin() -> str:
    b = os.environ.get("BLOOD", "")
    if b:
        return b
    for cand in (Path.home() / ".local/blood/blood", Path.home() / ".blood/bin/blood"):
        if cand.exists():
            return str(cand)
    found = shutil.which("blood")
    return found or "blood"


def targets() -> list[str]:
    env = os.environ.get("BLOOD_MUTATOR_TARGETS", "").strip()
    names = [x.strip() for x in env.split(",") if x.strip()] if env else list(DEFAULT_TARGETS)
    return [n for n in names if (ROOT / n).exists() and n in TESTS]


def mask_non_code(text: str) -> str:
    """Replace characters inside strings/comments with spaces so operator scanning
    cannot touch comments or string contents (including interpolations). Line breaks
    are preserved so line/column mapping is unchanged."""
    out = list(text)
    n = len(text)
    i = 0

    def blank(a: int, b: int) -> None:
        for k in range(a, b):
            if out[k] != "\n":
                out[k] = " "

    while i < n:
        c = text[i]
        if c == "/" and i + 1 < n and text[i + 1] == "/":
            j = text.find("\n", i)
            if j < 0:
                j = n
            blank(i, j)
            i = j
            continue
        if c == '"':
            if text.startswith('"""', i):
                j = text.find('"""', i + 3)
                j = n if j < 0 else j + 3
            else:
                j = i + 1
                while j < n:
                    if text[j] == "\\":
                        j += 2
                        continue
                    if text[j] == '"':
                        j += 1
                        break
                    j += 1
                j = min(j, n)
            blank(i, j)
            i = j
            continue
        if c == "'":
            j = i + 1
            if j < n and text[j] == "\\":
                j += 2
            else:
                j += 1
            if j < n and text[j] == "'":
                j += 1
                blank(i, j)
                i = j
                continue
        i += 1
    return "".join(out)



def test_block_lines(text: str, masked: str) -> set[int]:
    """1-based line numbers inside `test "..." { ... }` blocks (tests themselves are not
    mutated; mutating test code measures nothing useful)."""
    skip: set[int] = set()
    orig_lines = text.splitlines()
    mask_lines = masked.splitlines()
    in_test = False
    depth = 0
    for idx, (orig, mask) in enumerate(zip(orig_lines, mask_lines), 1):
        if not in_test:
            if re.match(r'^\s*test\s+"', orig):
                in_test = True
                depth = 0
                skip.add(idx)
                depth += mask.count("{") - mask.count("}")
                if depth <= 0 and "{" in mask:
                    in_test = False
                continue
        if in_test:
            skip.add(idx)
            depth += mask.count("{") - mask.count("}")
            if depth <= 0:
                in_test = False
    return skip


def test_fixture_lines(text: str) -> set[int]:
    """Lines in a `// ---- ... test fixtures ...` region up to the next `// ----`
    banner. Helpers there exist only to feed tests and are not production code."""
    skip: set[int] = set()
    in_fixtures = False
    for idx, line in enumerate(text.splitlines(), 1):
        if line.startswith("// ----"):
            if "test fixtures" in line.lower():
                in_fixtures = True
                skip.add(idx)
                continue
            if in_fixtures:
                in_fixtures = False
        if in_fixtures:
            skip.add(idx)
    return skip

def test_helper_lines(text: str, masked: str) -> set[int]:
    """Top-level `priv fn test_*` / `priv fn expect_*` fixture helpers. They only feed
    tests, so mutating them measures test-fixture changes, not product behaviour."""
    skip: set[int] = set()
    in_helper = False
    depth = 0
    for idx, (orig, mask) in enumerate(zip(text.splitlines(), masked.splitlines()), 1):
        if not in_helper:
            if re.match(r'^priv\s+fn\s+(?:test_|expect_)', orig):
                in_helper = True
                depth = 0
                skip.add(idx)
                depth += mask.count("{") - mask.count("}")
                if depth <= 0 and "{" in mask:
                    in_helper = False
                continue
        if in_helper:
            skip.add(idx)
            depth += mask.count("{") - mask.count("}")
            if depth <= 0:
                in_helper = False
    return skip


def discover_sites() -> list[dict]:
    records: list[dict] = []
    for name in targets():
        path = ROOT / name
        text = path.read_text(encoding="utf-8")
        masked = mask_non_code(text)
        skip_lines = test_block_lines(text, masked) | test_fixture_lines(text) | test_helper_lines(text, masked)
        line_no = 1
        line_start = 0
        for idx, ch in enumerate(text):
            if ch == "\n":
                line_no += 1
                line_start = idx + 1
        for line_no, (orig, mask) in enumerate(zip(text.splitlines(), masked.splitlines()), 1):
            if line_no in skip_lines:
                continue
            for m in OP_RE.finditer(mask):
                old = m.group(0)
                new, opname = OP_MAP[old]
                start = m.start()
                if old in ("<", ">"):
                    before = orig[start - 1] if start > 0 else ""
                    after = orig[m.end()] if m.end() < len(orig) else ""
                    if before in "-=<>" or after in "<>":
                        continue
                    if before and not before.isspace():
                        continue
                if old in ("true", "false"):
                    before = orig[start - 1] if start > 0 else ""
                    after = orig[m.end()] if m.end() < len(orig) else ""
                    if (before.isalnum() or before == "_") or (after.isalnum() or after == "_"):
                        continue
                if orig[start:m.end()] != old:
                    continue
                rec_id = f"{name}#L{line_no}C{start + 1}:{opname}"
                records.append(
                    {
                        "id": rec_id,
                        "file": name,
                        "line": line_no,
                        "end": line_no,
                        "scope": [line_no, line_no],
                        "operator": opname,
                        "_col": start,
                        "_old": old,
                        "_new": new,
                        "_op": opname,
                    }
                )
    records.sort(key=lambda r: (r["file"], r["line"], r["_col"], r["operator"]))
    return records


def public_record(r: dict) -> dict:
    return {k: r[k] for k in ("id", "file", "line", "end", "scope", "operator")}


def run(cmd: list[str], timeout: float | None = None) -> tuple[int, str, bool]:
    try:
        p = subprocess.run(
            cmd,
            cwd=str(ROOT),
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout,
        )
        return p.returncode, p.stdout or "", False
    except subprocess.TimeoutExpired as e:
        out = e.stdout or ""
        if isinstance(out, bytes):
            out = out.decode("utf-8", "replace")
        return 124, out, True


def classify(rc: int, output: str, timed_out: bool) -> str:
    if timed_out:
        return "Timeout"
    failed = 0
    refused = 0
    m = re.search(r"failed=(\d+)", output)
    if m:
        failed = int(m.group(1))
    m = re.search(r"refused=(\d+)", output)
    if m:
        refused = int(m.group(1))
    if rc == 0:
        return "MissedMutant"
    if refused > 0 or "[load] rejected" in output or "definition(s) refused" in output or "rejected " in output and "error:" in output:
        return "Unviable"
    if failed > 0 or "blood failure" in output or "fail cases=" in output:
        return "CaughtMutant"
    return "Unviable"


def execute(req: dict, sites: list[dict]) -> list[dict]:
    by_id = {r["id"]: r for r in sites}
    inventory = req.get("inventory", [])
    by_id.update({r["id"]: {**r, **by_id.get(r["id"], {})} for r in inventory if r["id"] in by_id})
    pending = req.get("ids", [])
    test_timeout = float(os.environ.get("BLOOD_MUTATOR_TIMEOUT", "30"))
    results: list[dict] = []
    files = sorted({s["file"] for s in sites})
    originals = {f: (ROOT / f).read_text(encoding="utf-8") for f in files}
    try:
        for rec_id in pending:
            rec = by_id.get(rec_id)
            if rec is None or "_col" not in rec:
                raise RuntimeError(f"unknown mutant id {rec_id}")
            path = ROOT / rec["file"]
            text = originals[rec["file"]]
            lines = text.splitlines(keepends=True)
            li = rec["line"] - 1
            line = lines[li]
            col = rec["_col"]
            old = rec["_old"]
            new = rec["_new"]
            if line[col : col + len(old)] != old:
                raise RuntimeError(f"stale mutation site {rec_id}")
            lines[li] = line[:col] + new + line[col + len(old) :]
            path.write_text("".join(lines), encoding="utf-8")
            try:
                tgt = TESTS[rec["file"]]
                cmd = [blood_bin(), "test", *tgt]
                rc, out, timed = run(cmd, timeout=test_timeout)
                outcome = classify(rc, out, timed)
            finally:
                path.write_text(originals[rec["file"]], encoding="utf-8")
            results.append({**public_record(rec), "outcome": outcome})
            print(
                f"[mutator] {rec_id} -> {outcome} (rc={rc}{', timeout' if timed else ''})",
                file=sys.stderr,
            )
    finally:
        for f, text in originals.items():
            (ROOT / f).write_text(text, encoding="utf-8")
    return results


def main() -> int:
    req = json.load(sys.stdin)
    op = req.get("op")
    out: dict = {"protocol": 1, "op": op}
    if op == "describe":
        out.update(
            name="blood",
            extension=".blood",
            globalPaths=["scripts/", "package.blood", "package.lock"],
        )
    elif op == "fingerprint":
        h = hashlib.sha256()
        h.update(Path(__file__).read_bytes())
        h.update(" ".join(targets()).encode())
        h.update(" ".join(old for old, _, _ in OPERATORS).encode())
        rc, ver, _ = run([blood_bin(), "--version"], timeout=10)
        h.update(f"{rc}:{ver.strip()}".encode())
        out.update(stamp=h.hexdigest()[:32])
    elif op == "baseline":
        rc, text, timed = run([blood_bin(), "test"], timeout=120)
        out.update(passed=(rc == 0 and not timed))
        print(f"[mutator] baseline rc={rc} timed_out={timed}", file=sys.stderr)
    elif op == "discover":
        sites = discover_sites()
        out["records"] = [public_record(r) for r in sites]
        print(f"[mutator] discovered {len(sites)} mutants in {', '.join(targets())}", file=sys.stderr)
    elif op == "execute":
        sites = discover_sites()
        out["records"] = execute(req, sites)
    else:
        raise RuntimeError(f"unsupported op {op}")
    json.dump(out, sys.stdout)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        print(f"mutator_blood adapter error: {e}", file=sys.stderr)
        sys.exit(1)
