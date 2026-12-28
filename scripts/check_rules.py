#!/usr/bin/env python3
"""Repository rules (pstack no-comments policy, semantic UI colors, module size/boundaries, icon/packaging guards).
Run directly with `python3 scripts/check_rules.py` (also part of scripts/verify.sh).

Rules enforced:
1. Code comments are limited to public API doc comments:
   - Blood: only `///` docs attached to a `pub` item/field/variant. No other `//` comments.
   - Objective-C: only `///` docs. No other `//` comments.
   - Shell/Python: no `#` comments (shebang and Python docstrings allowed).
   - Swift: no `//` comments. Shell/Python: no `#` comments (shebang/docstring excepted).
2. No TODO/FIXME/XXX/HACK or "do not remove/change", IMPORTANT, "too risky",
   "fine for now" notes in comments.
3. Every `.blood` file (sources and tests) must be at most 1000 lines; split feature areas
   around 800 lines. Over-limit files fail the check.
4. Directory hygiene: at most 10 code files (`.blood`, `.m`, `.swift`, `.sh`, `.py`, `.c`, `.h`)
   directly in one directory; deepen the tree by feature instead of growing one folder.
5. Module boundaries: `blood map <module> --deps --json` (rolled up to top-level modules) must
   only report the edges in ALLOWED_MODULE_DEPS, every top-level project module must be in that
   table, and the resulting module graph must be acyclic. New cross-module edges or cycles fail.
6. UI colors are semantic: `ui.Color.from_rgb` may appear only in `gui/editor/theme.blood`.
   Everything else (toolbar, editor, tooltip, settings, panes) reads Palette tokens.
7. The app icon asset and Info.plist pointer exist, build-app.sh ships it, and the bundle
   names (display name, executable, identifier, URL scheme) use `Screamshot` / `screamshot`.
8. User-visible legacy names are gone: `/tmp/sanguine-bin` and `dist/Sanguine.app` must not
   exist anywhere in scripts, docs, or build output.
"""
import concurrent.futures
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKIP_DIRS = {".git", ".blood", "dist", ".agents", "docs", "__pycache__"}
BANNED = re.compile(
    r"\b(TODO|FIXME|XXX|HACK|IMPORTANT)\b|do not (?:remove|change)|too risky|fine for now",
    re.IGNORECASE,
)
errors = []
warnings = []
MAX_FILE_LINES = 1000
MAX_CODE_FILES_PER_DIR = 10
CODE_SUFFIXES = {".blood", ".m", ".swift", ".sh", ".py", ".c", ".h"}
ALLOWED_MODULE_DEPS = {
    "core": set(),
    "settings": set(),
    "annotate": set(),
    "vision": set(),
    "url": set(),
    "raster": {"annotate", "core"},
    "tools": {"annotate", "settings"},
    "gui": {"annotate", "core", "raster", "settings", "tools", "url", "vision"},
    "cli": {"annotate", "core", "raster", "settings", "vision"},
    "bench": {"annotate", "core", "raster"},
}


def err(path, line, msg):
    errors.append(f"{path.relative_to(ROOT)}:{line}: {msg}")


def warn(path, line, msg):
    warnings.append(f"{path.relative_to(ROOT)}:{line}: {msg}")


def find_comment(line, doc_ok=True):
    """Return (comment_start_index, is_doc) for // outside C/ObjC strings, or (-1, False)."""
    i, n = 0, len(line)
    in_s = None
    esc = False
    while i < n:
        c = line[i]
        if in_s:
            if esc:
                esc = False
                i += 1
                continue
            if c == "\\":
                esc = True
                i += 1
                continue
            if c == in_s:
                in_s = None
            i += 1
            continue
        if c == '"' or c == "'":
            if c == "'":
                j = i + 1
                if j < n and line[j] == "\\":
                    j += 2
                else:
                    j += 1
                if j < n and line[j] == "'":
                    i = j + 1
                    continue
            in_s = c
            i += 1
            continue
        if c == "/" and i + 1 < n and line[i + 1] == "/":
            return i, line.startswith("///", i)
        i += 1
    return -1, False


def scan_blood(path, lines):
    depth = 0
    pub_depth = None
    inside_pub = [False] * len(lines)
    pub_decl = re.compile(r"^\s*pub\s+(?:struct|enum)\b")
    for idx, line in enumerate(lines):
        inside_pub[idx] = pub_depth is not None and depth >= pub_depth
        ci, is_doc = find_comment(line)
        code = line if ci < 0 else line[:ci]
        code = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
        before = depth
        depth += code.count("{") - code.count("}")
        if pub_decl.search(code) and "{" in code:
            pub_depth = before + 1
        if pub_depth is not None and depth < pub_depth:
            pub_depth = None
    i = 0
    while i < len(lines):
        line = lines[i]
        ci, is_doc = find_comment(line)
        if ci >= 0 and line[:ci].strip() == "" and is_doc:
            j = i
            while j < len(lines):
                cj, dj = find_comment(lines[j])
                if cj >= 0 and lines[j][:cj].strip() == "" and dj:
                    j += 1
                else:
                    break
            k = j
            while k < len(lines) and lines[k].lstrip().startswith("@"):
                k += 1
            target = lines[k] if k < len(lines) else ""
            ck, _ = find_comment(target)
            tcode = (target if ck < 0 else target[:ck]).strip()
            keep = tcode.startswith("pub ") or (k < len(lines) and inside_pub[k] and tcode != "" and not tcode.startswith("}"))
            if not keep:
                err(path, i + 1, "Blood doc comment must document a public API item/field/variant")
            i = j
            continue
        if ci >= 0 and not is_doc:
            err(path, i + 1, "non-doc comment in Blood (use a test/assert/rule or public API `///` docs instead)")
        i += 1


def scan_c(path, lines):
    for idx, line in enumerate(lines):
        ci, is_doc = find_comment(line)
        if ci < 0:
            continue
        if not is_doc:
            err(path, idx + 1, "comment in Objective-C/Swift; keep only public `///` API docs")
        elif line[:ci].strip() != "":
            err(path, idx + 1, "inline doc comment; put `///` on its own line above the FFI declaration")


def scan_hash(path, lines, shell):
    if shell:
        for idx, line in enumerate(lines):
            if idx == 0 and line.startswith("#!"):
                continue
            i, n = 0, len(line)
            in_s = None
            esc = False
            while i < n:
                c = line[i]
                if in_s:
                    if in_s == '"' and esc:
                        esc = False
                        i += 1
                        continue
                    if in_s == '"' and c == "\\":
                        esc = True
                        i += 1
                        continue
                    if c == in_s:
                        in_s = None
                    i += 1
                    continue
                if c == "'" or c == '"':
                    in_s = c
                    i += 1
                    continue
                if c == "#" and (i == 0 or line[i - 1] in " \t"):
                    err(path, idx + 1, "shell comment; move the rule into a test/lint or docs")
                    break
                i += 1
    else:
        in_triple = False
        triple = '"""'
        for idx, line in enumerate(lines):
            if idx == 0 and line.startswith("#!"):
                continue
            i, n = 0, len(line)
            in_s = None
            esc = False
            while i < n:
                c = line[i]
                if in_triple:
                    if line.startswith(triple, i):
                        in_triple = False
                        i += 3
                        continue
                    i += 1
                    continue
                if in_s:
                    if esc:
                        esc = False
                        i += 1
                        continue
                    if c == "\\":
                        esc = True
                        i += 1
                        continue
                    if c == in_s:
                        in_s = None
                    i += 1
                    continue
                if line.startswith('"""', i) or line.startswith("'''", i):
                    triple = line[i:i + 3]
                    in_triple = True
                    i += 3
                    continue
                if c == '"' or c == "'":
                    in_s = c
                    i += 1
                    continue
                if c == "#":
                    err(path, idx + 1, "Python comment; move the rule into a test/lint or docs")
                    break
                i += 1


for p in sorted(ROOT.rglob("*")):
    if not p.is_file() or any(part in SKIP_DIRS for part in p.parts):
        continue
    if p.name == "package.blood":
        continue
    try:
        text = p.read_text(encoding="utf-8")
    except Exception:
        continue
    lines = text.splitlines()
    if p.suffix == ".blood":
        scan_blood(p, lines)
    elif p.suffix == ".m":
        scan_c(p, lines)
    elif p.suffix == ".swift":
        scan_c(p, lines)
    elif p.suffix == ".sh":
        scan_hash(p, lines, True)
    elif p.suffix == ".py":
        scan_hash(p, lines, False)
    else:
        continue
    for idx, line in enumerate(lines):
        ci, _ = find_comment(line) if p.suffix in (".blood", ".m", ".swift") else (-1, False)
        if p.suffix in (".sh", ".py") and "#" in line and not line.startswith("#!"):
            ci = line.find("#")
        if ci >= 0 and BANNED.search(line[ci:]):
            err(p, idx + 1, "banned comment idiom (TODO/FIXME/IMPORTANT/do-not-remove/...): encode it as a rule or delete it")

for p in sorted(ROOT.rglob("*.blood")):
    if any(part in SKIP_DIRS for part in p.parts) or p.name == "package.blood":
        continue
    text = p.read_text(encoding="utf-8")
    n = len(text.splitlines())
    if n > MAX_FILE_LINES:
        err(p, n, f"file has {n} lines (>{MAX_FILE_LINES}); split it by feature/module")
    if "tests" in p.stem:
        continue
    if p.relative_to(ROOT).as_posix() != "gui/editor/theme.blood":
        for line_no, line in enumerate(text.splitlines(), 1):
            if "ui.Color.from_rgb" in line:
                err(p, line_no, "hard-coded UI color; use a Palette token from gui/editor/theme.blood")


code_dirs = {}
for p in ROOT.rglob("*"):
    if not p.is_file() or p.suffix not in CODE_SUFFIXES:
        continue
    rel = p.relative_to(ROOT)
    if any(part in SKIP_DIRS for part in rel.parts):
        continue
    if rel.as_posix() == "package.blood":
        continue
    code_dirs.setdefault(rel.parent, []).append(p.name)
for directory, names in sorted(code_dirs.items()):
    if len(names) > MAX_CODE_FILES_PER_DIR:
        shown = str(directory) if str(directory) != "." else "."
        err(ROOT / shown / "check_rules", 0, f"directory has {len(names)} code files (>{MAX_CODE_FILES_PER_DIR}); deepen the tree by feature")


def find_blood():
    env = os.environ.get("BLOOD")
    if env and Path(env).is_file():
        return env
    found = shutil.which("blood")
    if found:
        return found
    for candidate in (Path.home() / ".blood" / "bin" / "blood", Path.home() / ".local" / "blood" / "blood"):
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    return None


def check_module_deps():
    blood_dirs = sorted(
        {
            p.parent.relative_to(ROOT).as_posix()
            for p in ROOT.rglob("*.blood")
            if p.parent != ROOT
            and p.relative_to(ROOT).as_posix() != "package.blood"
            and not any(part in SKIP_DIRS for part in p.parts)
        }
    )
    discovered = sorted({d.split("/")[0] for d in blood_dirs})
    rules_path = ROOT / "scripts" / "check_rules.py"
    for module in discovered:
        if module not in ALLOWED_MODULE_DEPS:
            err(rules_path, 0, f"module '{module}' is not in ALLOWED_MODULE_DEPS; add it after reviewing its dependencies")
    modules = sorted(m for m in discovered if m in ALLOWED_MODULE_DEPS)
    blood = find_blood()
    if blood is None:
        err(rules_path, 0, "module dependency check needs blood (set BLOOD or PATH; see README)")
        return
    def map_dir(directory):
        result = subprocess.run(
            [blood, "map", directory, "--deps", "--json"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            timeout=120,
        )
        if result.returncode != 0:
            return directory, None, (result.stderr or result.stdout).strip().splitlines()[-1:] or ["map failed"]
        try:
            return directory, json.loads(result.stdout), None
        except Exception as exc:
            return directory, None, [str(exc)]
    edges = {module: set() for module in modules}
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(map_dir, blood_dirs))
    for directory, data, failure in results:
        if failure is not None:
            err(rules_path, 0, f"module dependency check failed for {directory}: {failure[0][:160]}")
            continue
        for edge in data.get("deps", []):
            target = edge["to"]
            source = edge["from"]
            if target.startswith(".blood/") or target.startswith("std"):
                continue
            source_top = source.split("/")[0]
            target_top = target.split("/")[0]
            if source_top == target_top:
                continue
            if source_top not in ALLOWED_MODULE_DEPS or target_top not in ALLOWED_MODULE_DEPS:
                err(rules_path, 0, f"module dependency target is not a known top-level module: {source} -> {target}")
                continue
            edges.setdefault(source_top, set()).add(target_top)
    for module in sorted(edges):
        for target in sorted(edges[module]):
            if target not in ALLOWED_MODULE_DEPS[module]:
                err(rules_path, 0, f"module dependency not allowed: {module} -> {target} (allowed: {', '.join(sorted(ALLOWED_MODULE_DEPS[module])) or 'none'})")
    visiting = set()
    visited = set()
    def visit(node, path):
        visiting.add(node)
        path.append(node)
        for nxt in sorted(edges.get(node, [])):
            if nxt in visiting:
                cycle = path[path.index(nxt):] + [nxt]
                err(rules_path, 0, "module dependency cycle: " + " -> ".join(cycle))
            elif nxt not in visited:
                visit(nxt, path)
        path.pop()
        visiting.remove(node)
        visited.add(node)
    for module in modules:
        if module not in visited:
            visit(module, [])
    edge_count = sum(len(v) for v in edges.values())
    print(f"rules: modules OK ({len(modules)} modules, {edge_count} allowed edges, acyclic)")


check_module_deps()

legacy_hits = []
for p in sorted(ROOT.rglob("*")):
    if not p.is_file() or any(part in SKIP_DIRS for part in p.parts):
        continue
    rel = p.relative_to(ROOT).as_posix()
    if rel in ("package.blood", "scripts/check_rules.py"):
        continue
    if not (rel in ("README.md", "AGENTS.md") or rel.startswith("docs/") or rel.startswith("scripts/") or rel.startswith("packaging/")):
        continue
    if p.suffix not in (".md", ".sh", ".py", ".swift", ".plist", ".strings", ".blood", ""):
        continue
    try:
        text = p.read_text(encoding="utf-8")
    except Exception:
        continue
    if "/tmp/sanguine-bin" in text:
        legacy_hits.append(f"{rel}: references /tmp/sanguine-bin; use /tmp/screamshot-bin")
for hit in legacy_hits:
    err(ROOT / "scripts" / "check_rules.py", 0, "legacy user-visible name: " + hit)
if (ROOT / "dist" / "Sanguine.app").exists():
    err(ROOT / "dist" / "Sanguine.app", 0, "legacy dist/Sanguine.app exists; remove it (the app is dist/Screamshot.app)")

icon = ROOT / "assets" / "AppIcon.icns"
if not icon.is_file() or icon.stat().st_size == 0:
    err(icon, 0, "missing app icon asset")
else:
    try:
        with open(ROOT / "packaging" / "Info.plist", "rb") as f:
            info = plistlib.load(f)
        if info.get("CFBundleIconFile") != "AppIcon":
            err(ROOT / "packaging" / "Info.plist", 0, "CFBundleIconFile must be AppIcon")
        expected = {
            "CFBundleDisplayName": "Screamshot",
            "CFBundleName": "Screamshot",
            "CFBundleExecutable": "screamshot",
            "CFBundleIdentifier": "dev.screamshot.app",
        }
        for key, want in expected.items():
            if info.get(key) != want:
                err(ROOT / "packaging" / "Info.plist", 0, f"{key} must be {want!r} (got {info.get(key)!r})")
        schemes = [
            scheme
            for url_type in info.get("CFBundleURLTypes", [])
            for scheme in url_type.get("CFBundleURLSchemes", [])
        ]
        if "screamshot" not in schemes:
            err(ROOT / "packaging" / "Info.plist", 0, "CFBundleURLSchemes must include screamshot")
        if any("sanguine" in str(v).lower() for v in [info.get("CFBundleDisplayName"), info.get("CFBundleName"), info.get("CFBundleExecutable"), info.get("CFBundleIdentifier"), schemes]):
            err(ROOT / "packaging" / "Info.plist", 0, "legacy Sanguine naming in Info.plist")
    except Exception as e:
        err(ROOT / "packaging" / "Info.plist", 0, f"cannot read Info.plist: {e}")
    build = (ROOT / "scripts" / "build-app.sh").read_text(encoding="utf-8")
    if "assets/AppIcon.icns" not in build:
        err(ROOT / "scripts" / "build-app.sh", 0, "build-app.sh must ship assets/AppIcon.icns")

for w in warnings[:20]:
    print("rules: WARN", w)
if len(warnings) > 20:
    print(f"rules: WARN ... and {len(warnings) - 20} more")
if errors:
    for e in errors[:80]:
        print("rules:", e)
    if len(errors) > 80:
        print(f"rules: ... and {len(errors) - 80} more")
    print(f"rules: FAILED ({len(errors)} violations, {len(warnings)} warnings)")
    sys.exit(1)
if warnings:
    print(f"rules: OK with {len(warnings)} warning(s) (public API docs only; no narration/TODO comments; icon + CFBundleIconFile present)")
else:
    print("rules: OK (public API docs only; no narration/TODO comments; icon + CFBundleIconFile present)")
