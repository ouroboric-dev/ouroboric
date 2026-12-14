#!/usr/bin/env python3
"""Acceptance scorer for B-463 (brand.sh design-md), written from the change proposal.

Usage: acceptance.py ASGARD_DIR BRAND_COPY_PY
Builds a filled Example Studio company from the repo's own template, runs the
writer, and checks the proposal's contract: header values against fixtures,
seven sections, five empty Named Rules, every refusal class, guide naming,
and the brand-copy end-to-end. Prints one PASS/FAIL line per check.
"""
import copy
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ASGARD = Path(sys.argv[1]).resolve()
BRAND_COPY = Path(sys.argv[2]).resolve()
results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok)))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail and not ok else ""))


def run(cmd, cwd=None):
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


GOOD = {
    "light": {"bg": "#FFFFFF", "surface": "#F5F5F5", "border": "#DDDDDD", "text": "#1A1A1A",
              "muted": "#555555", "accent": "#0B5FCC", "accent-text": "#0B5FCC", "on-accent": "#FFFFFF",
              "ok": "#1B6E20", "warn": "#8A5A00", "crit": "#B00020"},
    "dark": {"bg": "#121212", "surface": "#1E1E1E", "border": "#333333", "text": "#EDEDED",
             "muted": "#B0B0B0", "accent": "#6EA8FE", "accent-text": "#6EA8FE", "on-accent": "#121212",
             "ok": "#81C784", "warn": "#FFB74D", "crit": "#EF9A9A"},
}
KEYS11 = list(GOOD["light"].keys())
ROLES = ["wordmark", "display", "heading", "body", "ui"]
SCALE = {"wordmark": "display", "display": "display", "heading": "h2", "body": "body", "ui": "small"}


def filled_company(root: Path) -> Path:
    comp = root / "company"
    shutil.copytree(ASGARD / "templates/company/core", comp)
    tok_path = comp / "docs/7-branding/identity/tokens.json"
    tok = json.loads(tok_path.read_text())
    tok["light"], tok["dark"] = copy.deepcopy(GOOD["light"]), copy.deepcopy(GOOD["dark"])
    for role in ROLES:
        spec = tok["type"]["fonts"][role]
        spec.update({"family": f"{role.title()} Face", "fallback": "Georgia, serif",
                     "weights": [400, 700], "weight": 700 if role == "heading" else 400, "strong": 700})
    tok_path.write_text(json.dumps(tok, indent=2) + "\n")
    (comp / "README.md").write_text("# Example Studio\n\nA scenic example company for scenic work.\n")
    return comp


def fresh(comp: Path, root: Path, name: str) -> Path:
    dst = root / name
    shutil.copytree(comp, dst)
    return dst


def writer(comp: Path):
    return run(["bash", str(ASGARD / "scripts/brand.sh"), "design-md", str(comp)])


def tokens_of(comp: Path):
    return json.loads((comp / "docs/7-branding/identity/tokens.json").read_text())


def put_tokens(comp: Path, tok):
    (comp / "docs/7-branding/identity/tokens.json").write_text(json.dumps(tok, indent=2) + "\n")


def top_block(text, key, indent):
    """Lines of `key:` block at given indent, until a dedent."""
    out, on = [], False
    for line in text.splitlines():
        m = re.match(r"^(\s*)(\S[^:]*):\s*(.*)$", line)
        if not m:
            continue
        ind, k = len(m.group(1)), m.group(2)
        if ind == indent and k == key:
            on = True
            continue
        if on and ind <= indent:
            break
        if on:
            out.append(line)
    return out


def val(block_lines, key, indent):
    for line in block_lines:
        m = re.match(r"^(\s*)(\S[^:]*):\s*(.+)$", line)
        if m and len(m.group(1)) == indent and m.group(2) == key:
            return m.group(3).strip().strip('"')
    return None


def main():
    tmp = Path(tempfile.mkdtemp(prefix="b463-acc-"))
    base = filled_company(tmp)
    sizes = tokens_of(base)["type"]["scale"]["sizes"]

    # The write.
    comp = fresh(base, tmp, "write")
    code, out = writer(comp)
    doc_path = comp / "docs/7-branding/DESIGN.md"
    check("exit 0 on a filled company", code == 0, out.strip().splitlines()[-1:] and out.strip())
    text = doc_path.read_text() if doc_path.exists() else ""
    check("writes only DESIGN.md", code == 0 and sorted(p.relative_to(comp).as_posix() for p in comp.rglob("*") if p.is_file()) ==
          sorted([p.relative_to(base).as_posix() for p in base.rglob("*") if p.is_file()] + ["docs/7-branding/DESIGN.md"]))
    fm = text.split("---")[1] if text.startswith("---") else ""
    check("front matter first, no H1 before it", text.startswith("---\n"))
    check("name is the README title", val(fm.splitlines(), "name", 0) == "Example Studio")
    desc = val(fm.splitlines(), "description", 0) or ""
    check("description is the README prose line", "scenic example company" in desc, desc)

    light = top_block(fm, "light", 2)
    dark = top_block(fm, "dark", 2)
    check("colors light values equal the fixture palette",
          all(val(light, k, 4) == GOOD["light"][k] for k in KEYS11))
    check("colors dark values equal the fixture palette",
          all(val(dark, k, 4) == GOOD["dark"][k] for k in KEYS11))
    typo = top_block(fm, "typography", 0)
    ok = True
    for role in ROLES:
        blk = top_block("\n".join(typo), role, 2)
        w = val(blk, "weight", 4) or val(blk, "fontWeight", 4) or ""
        s = val(blk, "size", 4) or val(blk, "fontSize", 4) or ""
        expect_w = "700" if role == "heading" else "400"
        if w != expect_w or str(sizes[SCALE[role]]) not in s:
            ok = False
    check("typography: chosen weight and scale step per role (heading 700, not lightest shipped)", ok)

    body = text.split("\n---\n", 1)[-1] if text.startswith("---") else text
    heads = re.findall(r"^## (.+)$", body, re.M)
    check("seven sections in order", heads == ["Overview", "Colors", "Typography", "Layout",
          "Elevation & Depth", "Shapes", "Do's and Don'ts"], str(heads))
    check("five empty Named Rules", len(re.findall(r"^### Named Rules\s*$", body, re.M)) == 5)
    check("no Brand wrapper, Components or Motion", "## Brand" not in body and "## Components" not in body
          and "## Motion" not in body)

    # Second run refused, nothing changes.
    before = doc_path.read_bytes()
    code2, out2 = writer(comp)
    check("second run refused with code 2, document untouched", code2 == 2 and doc_path.read_bytes() == before)

    # Refusal classes: each on a fresh copy; exit 2 and the finding names the gap.
    def refusal(name, mutate, needle):
        c = fresh(base, tmp, "ref-" + re.sub(r"[^a-z0-9]+", "-", name.lower()))
        tok = tokens_of(c)
        mutate(tok)
        put_tokens(c, tok)
        code_r, out_r = writer(c)
        check(f"refuses {name}", code_r == 2 and needle.lower() in out_r.lower()
              and not (c / "docs/7-branding/DESIGN.md").exists(), f"code={code_r} out={out_r.strip()[:160]}")

    refusal("null light.accent", lambda t: t["light"].update(accent=None), "accent")
    refusal("missing dark", lambda t: t.pop("dark"), "dark")
    refusal("no languages", lambda t: t.pop("languages"), "language")
    refusal("no accepted", lambda t: t.pop("accepted"), "accepted")
    refusal("old per-role scale", lambda t: t["type"].update(scale={"body": {"size": 16}}), "scale")
    refusal("role without chosen weight", lambda t: t["type"]["fonts"]["heading"].pop("weight", None), "weight")
    refusal("role without family", lambda t: t["type"]["fonts"]["body"].update(family=None), "family")
    refusal("missing elevation.overlay", lambda t: t.get("elevation", {}).pop("overlay", None), "elevation")

    c = fresh(base, tmp, "ref-notitle")
    (c / "README.md").write_text("Example Studio\n\nNo heading here.\n")
    code_r, out_r = writer(c)
    check("refuses a README without a title", code_r == 2 and "title" in out_r.lower())
    c = fresh(base, tmp, "ref-noprose")
    (c / "README.md").write_text("# Example Studio\n")
    code_r, out_r = writer(c)
    check("refuses a README with no description line", code_r == 2 and "description" in out_r.lower(),
          f"code={code_r} out={out_r.strip()[:120]}")
    plain = tmp / "plain"
    plain.mkdir()
    code_r, out_r = writer(plain)
    check("refuses a folder that is not a company", code_r == 2 and len(out_r.strip()) > 0)

    # brand-copy end to end.
    prod = tmp / "product"
    prod.mkdir()
    pdoc = prod / "DESIGN.md"
    pdoc.write_text("---\nname: Product\ndescription: A product.\n---\n# Product\n\n## Use\n\nText.\n")
    if code == 0:
        c1, o1 = run(["python3", str(BRAND_COPY), "--source", str(comp), str(pdoc)])
        c2, o2 = run(["python3", str(BRAND_COPY), "--check", "--source", str(comp), str(pdoc)])
        check("brand-copy writes the product blocks and --check passes", c1 == 0 and c2 == 0, (o1 + o2).strip()[:160])
        doc_path.write_text(doc_path.read_text() + "\n<!-- drift -->\n")
        c3, _ = run(["python3", str(BRAND_COPY), "--check", "--source", str(comp), str(pdoc)])
        check("brand-copy --check fails after the brand document changes", c3 != 0)
    else:
        check("brand-copy writes the product blocks and --check passes", False, "writer failed")
        check("brand-copy --check fails after the brand document changes", False, "writer failed")

    # Guide naming (the baseline's known miss).
    gcode, gout = run(["bash", str(ASGARD / "scripts/tests/guide.test.sh")])
    check("guide.test.sh passes (design-md named in the guide)", gcode == 0 and "FAIL" not in gout)

    passed = sum(1 for _, ok in results if ok)
    print(f"acceptance: {passed}/{len(results)} checks passed")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
