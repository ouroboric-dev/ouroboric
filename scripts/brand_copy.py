#!/usr/bin/env python3
# Copy the brand's part of DESIGN.md into a product's DESIGN.md, or check that a product's copies are current.
#   brand-copy [--check] (--source DIR | --root OWNER/NAME [--github URL]) [--tokens FILE]... DESIGN.md
# The brand is docs/7-branding/DESIGN.md of ouroboric: DIR is a checkout of it; --root fetches its main as a shallow,
# sparse clone, the way check-standards reads the levels above (--github defaults to https://github.com/). A product
# follows the brand's main: a brand change fails every product's check until the product runs the copy again.
# The copy is two blocks, so impeccable's map of the file holds the brand (its tokens come from the header only):
#   1. in the product's front matter, after `description:`, the brand's colors, typography, rounded and spacing,
#      between "# brand:start ouroboric docs/7-branding/DESIGN.md sha256 <hex>. ..." and "# brand:end";
#   2. before the product's first "## " section, "## Brand: <name>": the brand's sections from its first "## " on,
#      each heading one level down (not inside code fences), between "<!-- brand:start ... -->" and "<!-- brand:end -->".
# <hex> is the SHA-256 of the brand file's bytes. The brand owns those four groups: a product's header may not set
# them outside the block. A change goes to the brand, then the copy is written again.
# --check writes nothing. It checks both blocks, that the header sets no brand group outside its block, and, for each
# --tokens FILE, that the tokens copy written by scripts/tokens-copy.sh carries the SHA-256 of the brand's current
# identity/tokens.css. Without --check, the blocks are written (from --source only: a write needs a checkout), and
# each --tokens FILE is written by the checkout's scripts/tokens-copy.sh.
# Exit 0 current or written, 1 a check failed (each problem and its fix on stderr), 2 usage, a refusal or a fetch
# failure. Standard library only. Agent-run, and the check-brand hook of products' lint.
import hashlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

DESIGN_REL = "docs/7-branding/DESIGN.md"
TOKENS_REL = "docs/7-branding/identity/tokens.css"
BRAND_GROUPS = ("colors", "typography", "rounded", "spacing")
KEY = re.compile(r"^([A-Za-z][\w-]*):")
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
HEADING = re.compile(r"^(#{1,5}) ")
HEAD_START, HEAD_END = "# brand:start", "# brand:end"
BODY_START, BODY_END = "<!-- brand:start", "<!-- brand:end -->"
TOKENS_SUM = re.compile(r"sha256 ([0-9a-f]{64})")
USAGE = "usage: brand-copy [--check] (--source DIR | --root OWNER/NAME [--github URL]) [--tokens FILE]... DESIGN.md"


class Refused(Exception):
    pass


def split_front_matter(text, what):
    """(front matter lines, body lines) of a file that starts with a --- block."""
    lines = text.split("\n")
    if not lines or lines[0] != "---":
        raise Refused(f"{what} has no front matter (a first line of ---)")
    for i in range(1, len(lines)):
        if lines[i] == "---":
            return lines[1:i], lines[i + 1:]
    raise Refused(f"{what}'s front matter has no closing ---")


def groups(front):
    """[(key or None, lines)] of a front matter: each top-level key with the lines under it."""
    out = []
    for line in front:
        m = KEY.match(line)
        if m:
            out.append((m.group(1), [line]))
        elif out:
            out[-1][1].append(line)
        else:
            out.append((None, [line]))
    return out


def outside_fences(lines):
    """Yield (index, line, inside a fence) for each line."""
    fence = None
    for i, line in enumerate(lines):
        m = FENCE.match(line)
        if m:
            mark = m.group(1)
            if fence is None:
                fence = mark[0]
                yield i, line, True
                continue
            if mark[0] == fence:
                fence = None
                yield i, line, True
                continue
        yield i, line, fence is not None


class Brand:
    def __init__(self, design: bytes, tokens: bytes | None):
        self.sum = hashlib.sha256(design).hexdigest()
        self.tokens_sum = hashlib.sha256(tokens).hexdigest() if tokens is not None else None
        front, body = split_front_matter(design.decode("utf-8"), f"the brand's {DESIGN_REL}")
        by_key = {k: ls for k, ls in groups(front) if k}
        self.name = by_key.get("name", ["name: the brand"])[0].split(":", 1)[1].strip().strip("\"'") or "the brand"
        missing = [g for g in BRAND_GROUPS if g not in by_key]
        if missing:
            raise Refused(f"the brand's {DESIGN_REL} sets no {', '.join(missing)} in its front matter")
        mark = f"ouroboric {DESIGN_REL} sha256 {self.sum}. Written by brand-copy: do not edit."
        kept = [line for g in BRAND_GROUPS for line in by_key[g]]
        while kept and not kept[-1].strip():
            kept.pop()
        self.head = [f"{HEAD_START} {mark}", *kept, HEAD_END]
        first = next((i for i, line, fenced in outside_fences(body) if not fenced and line.startswith("## ")), None)
        if first is None:
            raise Refused(f"the brand's {DESIGN_REL} has no ## section")
        sections = body[first:]
        for i, line, fenced in outside_fences(sections):
            if not fenced and HEADING.match(line):
                sections[i] = "#" + line
        while sections and not sections[-1].strip():
            sections.pop()
        self.body = [f"{BODY_START} {mark} -->", f"## Brand: {self.name}", "",
                     f"The brand's part of this file, copied from ouroboric's `{DESIGN_REL}`. A product adds to it and "
                     "never loosens it: a change goes to the brand, and `brand-copy` then writes it here again.", "",
                     *sections, BODY_END]


def blocks(lines, start, end):
    """[(first, last)] line ranges of each start..end block."""
    out, at = [], None
    for i, line in enumerate(lines):
        if at is None and line.startswith(start):
            at = i
        elif at is not None and line == end:
            out.append((at, i))
            at = None
    if at is not None:
        out.append((at, None))
    return out


def without(lines, start, end):
    """lines with every block removed, and the blank line a write puts after a body block."""
    out, skip, drop_blank = [], False, False
    for line in lines:
        if not skip and line.startswith(start):
            skip = True
            continue
        if skip:
            if line == end:
                skip, drop_blank = False, True
            continue
        if drop_blank and not line.strip():
            drop_blank = False
            continue
        drop_blank = False
        out.append(line)
    return out


def written(brand: Brand, text: str, what: str) -> str:
    front, body = split_front_matter(text, what)
    front = without(front, HEAD_START, HEAD_END)
    gs = groups(front)
    after = 0
    for k, ls in gs:
        if k in ("name", "description"):
            after = sum(len(x) for _, x in gs[:gs.index((k, ls)) + 1])
    front = front[:after] + brand.head + front[after:]
    body = without(body, BODY_START, BODY_END)
    first = next((i for i, line, fenced in outside_fences(body) if not fenced and line.startswith("## ")), len(body))
    if first == len(body) and body and body[-1].strip():
        body = body + [""]
    body = body[:first] + brand.body + [""] + body[first:]
    return "\n".join(["---", *front, "---", *body])


def problems(brand: Brand, text: str, what: str, fix: str) -> list[str]:
    front, body = split_front_matter(text, what)
    out = []
    for lines, start, end, want, where in ((front, HEAD_START, HEAD_END, brand.head, "header block"),
                                          (body, BODY_START, BODY_END, brand.body, "brand section")):
        found = blocks(lines, start, end)
        if not found:
            out.append(f"{what}: the {where} is missing. {fix}")
            continue
        if len(found) > 1 or found[0][1] is None:
            out.append(f"{what}: the {where} is there {len(found)} times or has no end. {fix}")
            continue
        a, b = found[0]
        got = lines[a:b + 1]
        if got == want:
            continue
        m = re.search(r"sha256 ([0-9a-f]{64})", got[0])
        if m and m.group(1) != brand.sum:
            out.append(f"{what}: the {where} is behind the brand (copied from sha256 {m.group(1)[:12]}, the brand is "
                       f"{brand.sum[:12]}). {fix}")
        else:
            out.append(f"{what}: the {where} was edited by hand; a change goes to the brand. {fix}")
    for k, _ in groups(without(front, HEAD_START, HEAD_END)):
        if k in BRAND_GROUPS:
            out.append(f"{what}: the product's header sets `{k}`, which the brand owns. Use the brand's steps, or ask "
                       f"for a change to the brand's {DESIGN_REL}.")
    return out


def tokens_problem(brand: Brand, path: Path) -> str | None:
    try:
        first = path.read_text(encoding="utf-8").split("\n", 1)[0]
    except OSError:
        raise Refused(f"no tokens copy at {path}") from None
    m = TOKENS_SUM.search(first)
    if brand.tokens_sum is None:
        raise Refused(f"the brand has no {TOKENS_REL}")
    if not m:
        return f"{path}: not a copy written by tokens-copy.sh (no sha256 on its first line). Run ouroboric's " \
               f"scripts/tokens-copy.sh {path}"
    if m.group(1) != brand.tokens_sum:
        return f"{path}: behind the brand's tokens.css. Run ouroboric's scripts/tokens-copy.sh {path}"
    return None


def fetch(github: str, repo: str, dest: str) -> Path:
    url = (github if github.endswith("/") else github + "/") + repo
    for step in (["clone", "-q", "--depth", "1", "--filter=blob:none", "--sparse", "--branch", "main", url, dest],
                 ["-C", dest, "sparse-checkout", "set", "docs/7-branding"]):
        try:
            r = subprocess.run(["git", *step], capture_output=True, text=True, timeout=120)
        except (OSError, subprocess.TimeoutExpired) as e:
            raise Refused(f"could not fetch {repo}'s main: {e}") from None
        if r.returncode != 0:
            raise Refused(f"could not fetch {repo}'s main: {r.stderr.strip().splitlines()[-1] if r.stderr.strip() else r.returncode}")
    return Path(dest)


def parse(argv):
    opts = {"check": False, "source": None, "root": None, "github": "https://github.com/", "tokens": [], "file": None}
    args = list(argv)
    while args:
        a = args.pop(0)
        if a == "--check":
            opts["check"] = True
        elif a in ("--source", "--root", "--github", "--tokens"):
            if not args:
                raise Refused(USAGE)
            v = args.pop(0)
            if a == "--tokens":
                opts["tokens"].append(v)
            elif a == "--github":
                opts["github"] = v
            elif opts[a[2:]] is not None:
                raise Refused(f"{a} is given twice. {USAGE}")
            else:
                opts[a[2:]] = v
        elif a.startswith("-") or opts["file"] is not None:
            raise Refused(USAGE)
        else:
            opts["file"] = a
    if opts["file"] is None or (opts["source"] is None) == (opts["root"] is None):
        raise Refused(USAGE)
    if not opts["check"] and opts["root"] is not None:
        raise Refused("a write needs a checkout of ouroboric (--source DIR); --root is for --check")
    return opts


def run(opts, tmp: str) -> int:
    src = Path(opts["source"]) if opts["source"] else fetch(opts["github"], opts["root"], str(Path(tmp) / "brand"))
    try:
        design = (src / DESIGN_REL).read_bytes()
    except OSError:
        raise Refused(f"no brand at {src / DESIGN_REL}") from None
    tokens_path = src / TOKENS_REL
    brand = Brand(design, tokens_path.read_bytes() if tokens_path.is_file() else None)
    product = Path(opts["file"])
    try:
        text = product.read_text(encoding="utf-8")
    except OSError:
        raise Refused(f"no DESIGN.md at {product}") from None
    if not opts["check"]:
        new = written(brand, text, str(product))
        if new != text:
            product.write_text(new, encoding="utf-8")
        for t in opts["tokens"]:
            script = src / "scripts" / "tokens-copy.sh"
            if not script.is_file():
                raise Refused(f"no {script} to write {t}")
            if subprocess.run([str(script), t]).returncode != 0:
                raise Refused(f"tokens-copy.sh could not write {t}")
        print(f"brand-copy: {product} has the brand's part of {DESIGN_REL} (sha256 {brand.sum[:12]})")
        return 0
    fix = f"Run: brand-copy --source <a checkout of ouroboric> {product}"
    found = problems(brand, text, str(product), fix)
    for t in opts["tokens"]:
        p = tokens_problem(brand, Path(t))
        if p:
            found.append(p)
    for p in found:
        print(f"brand-copy: {p}", file=sys.stderr)
    return 1 if found else 0


def main(argv=None) -> int:
    try:
        opts = parse(sys.argv[1:] if argv is None else argv)
        with tempfile.TemporaryDirectory(prefix="brand-copy-") as tmp:
            return run(opts, tmp)
    except Refused as e:
        print(f"brand-copy: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
