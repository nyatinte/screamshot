#!/usr/bin/env python3
"""Repository rules (pstack no-comments policy + icon/packaging guards).

Rules enforced:
1. Code comments are limited to public API doc comments:
   - Blood: only `///` docs attached to a `pub` item/field/variant. No other `//` comments.
   - Objective-C: only `///` docs. No other `//` comments.
   - Shell/Python: no `#` comments (shebang and Python docstrings allowed).
   - Swift: no `//` comments. Makefile: no `#` comment lines.
2. No TODO/FIXME/XXX/HACK or "do not remove/change", IMPORTANT, "too risky",
   "fine for now" notes in comments.
3. Source `.blood` modules over 1500 lines emit a warning (test modules are exempt);
   split feature areas around 800 lines to keep modules small. Warnings do not fail.
4. UI colors are semantic: `ui.Color.from_rgb` may appear only in `gui/theme.blood`.
   Everything else (toolbar, editor, tooltip, settings, panes) reads Palette tokens.
5. The app icon asset and Info.plist pointer exist, and build-app.sh ships it.
"""
import plistlib
import re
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
WARN_SOURCE_LINES = 1500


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
    elif p.name == "Makefile":
        for idx, line in enumerate(lines):
            if line.lstrip().startswith("#"):
                err(p, idx + 1, "Makefile comment; keep usage in README/docs or a lint rule")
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
    if "tests" in p.stem:
        continue
    text = p.read_text(encoding="utf-8")
    n = len(text.splitlines())
    if n > WARN_SOURCE_LINES:
        warn(p, n, f"source module has {n} lines (>{WARN_SOURCE_LINES}); consider splitting by feature")
    if p.relative_to(ROOT).as_posix() != "gui/theme.blood":
        for line_no, line in enumerate(text.splitlines(), 1):
            if "ui.Color.from_rgb" in line:
                err(p, line_no, "hard-coded UI color; use a Palette token from gui/theme.blood")

icon = ROOT / "assets" / "AppIcon.icns"
if not icon.is_file() or icon.stat().st_size == 0:
    err(icon, 0, "missing app icon asset")
else:
    try:
        with open(ROOT / "packaging" / "Info.plist", "rb") as f:
            info = plistlib.load(f)
        if info.get("CFBundleIconFile") != "AppIcon":
            err(ROOT / "packaging" / "Info.plist", 0, "CFBundleIconFile must be AppIcon")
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
