#!/usr/bin/env python3
"""Compare two impeccable audit reports of the same target.

Usage: python3 -I compare-audits.py [--anyway] OLD.md NEW.md

Before it compares, it reads the context sidecar of each record (OLD.md.context.yaml) and runs the comparison check
of the records design: when a sidecar is missing or bad, or the two do not compare, it prints NOT COMPARABLE and
the reason, and exits 1. With --anyway it prints the same as WARNING lines and compares all the same.

Prints the total and the five dimension scores side by side, the P0-P3 counts, and for each finding of the old
report the new findings that look like the same problem: those that name the same place in the code (a
backticked selector, function or id, or a name in brackets, line numbers dropped) or share many words. Audit
findings have no ids, so they are shown by severity and title. A new report sometimes labels its own findings
"(still open)" or "(new)"; that label is shown too, but it is the auditor's claim. The matches are candidates:
you decide fixed, partly fixed or still open. Standard library only.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import impeccable_context as ic  # noqa: E402

KIND = "audit"

DIMENSIONS = ["Accessibility", "Performance", "Theming", "Responsive Design", "Implementation Integrity"]
STRONG, WEAK = 0.25, 0.15  # share of words for a match, and for a weak one
STOP = set("""a an the and or of to in on at for with by is are be it its as that this from into no not one
two than then there when while what which who page map run node box boxes each every""".split())
FILES = re.compile(r"\b[\w-]+\.(?:css|js|html|go)\b")


def load(path):
    text = open(path, encoding="utf-8").read()
    meta, body = {}, text
    m = re.match(r"---\n(.*?)\n---\n(.*)", text, re.S)
    if m:
        body = m.group(2)
        for line in m.group(1).splitlines():
            k, _, v = line.partition(":")
            meta[k.strip()] = v.strip().strip('"')
    return meta, scores(body), findings(body)


def scores(body):
    got = {}
    for line in body.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) >= 4 and cells[1] in DIMENSIONS and cells[2].isdigit():
            got[cells[1]] = (int(cells[2]), cells[3])
    return got


def findings(body):
    out = []
    blocks = re.split(r"(?m)^\*\*\[(P\d)\]\s*(.+?)\*\*\s*(\([^)]*\))?\s*$", body)
    # re.split gives: text, p, title, label, block, p, title, label, block, ...
    for i in range(1, len(blocks) - 3, 4):
        p, title, label, block = blocks[i], blocks[i + 1].strip(), (blocks[i + 2] or "").strip("() "), blocks[i + 3]
        block = re.split(r"(?m)^#{2,3} ", block, maxsplit=1)[0]
        where = re.search(r"(?m)^- Location:\s*(.+)$", block)
        cat = re.search(r"(?m)^- Category:\s*(.+)$", block)
        where = where.group(1) if where else ""
        out.append({"p": p, "title": title, "label": label, "cat": cat.group(1).strip() if cat else "",
                    "places": places(where), "files": set(FILES.findall(where)), "words": words(title + " " + where)})
    return out


def places(s):
    got = set()
    for tok in re.findall(r"`([^`]+)`", s) + re.findall(r"\((?:global )?`?([\w#.:-]+)`?\)", s):
        tok = re.sub(r":\d+([–-]\d+)?", "", tok)  # line numbers shift between runs
        for piece in re.split(r"[\s,/]+", tok):
            piece = piece.strip("()`")
            if len(piece) > 2 and not FILES.fullmatch(piece):
                got.add(piece.lower())
    return got


def words(s):
    s = re.sub(r":\d+([–-]\d+)?", "", s)
    return {w for w in re.findall(r"[a-z][a-z0-9-]{2,}", s.lower()) if w not in STOP}


def likeness(a, b):
    same_place = len(a["places"] & b["places"])
    union = a["words"] | b["words"]
    overlap = len(a["words"] & b["words"]) / len(union) if union else 0
    return same_place, overlap


def matches(a, b):
    same_place, overlap = likeness(a, b)
    return same_place or overlap >= STRONG


def check_context(kind, old, new, anyway):
    """Run the comparison check of the design (section 7). Exit 1 with NOT COMPARABLE lines unless anyway."""
    lines, ctxs = [], []
    for path in (old, new):
        ctx = None
        try:
            with open(ic.context_path(path), encoding="utf-8") as f:
                text = f.read()
        except OSError:
            lines.append("no context for " + path)
        else:
            try:
                ctx = ic.loads(text)
                found = ic.problems(ctx, [])
                if found:
                    ctx = None
                    lines.append("bad context for %s: %s" % (path, found[0]))
            except ValueError as e:
                ctx = None
                lines.append("bad context for %s: %s" % (path, e))
        ctxs.append(ctx)
    if all(ctxs):
        fields = ic.not_comparable(kind, ctxs[0], kind, ctxs[1])
        for path in (old, new):
            folder = os.path.basename(os.path.dirname(os.path.abspath(path)))
            if folder in ic.KINDS and folder != kind and "kind" not in fields:
                fields.insert(0, "kind")
        if fields:
            lines.append("not comparable: " + ", ".join(fields))
    if not lines:
        return
    if anyway:
        for line in lines:
            print("WARNING: " + line)
        return
    for line in lines:
        print("NOT COMPARABLE: " + line.removeprefix("not comparable: "))
    sys.exit(1)


def arguments():
    args = [a for a in sys.argv[1:] if a != "--anyway"]
    if len(args) != 2:
        sys.exit(__doc__)
    return args[0], args[1], len(args) != len(sys.argv) - 1


def main():
    old, new, anyway = arguments()
    check_context(KIND, old, new, anyway)
    (om, os_, of), (nm, ns, nf) = load(old), load(new)
    print(f"old  {om.get('timestamp', '?')}  {om.get('total_score', '?')}/{om.get('max_score', '?')}")
    print(f"new  {nm.get('timestamp', '?')}  {nm.get('total_score', '?')}/{nm.get('max_score', '?')}")
    if om.get("target") != nm.get("target"):
        print("warning: the two reports name different targets")
    print()
    print(f"{'dimension':<26}{'old':>4}{'new':>5}")
    for d in DIMENSIONS:
        o, w = os_.get(d, (None, ""))[0], ns.get(d, (None, ""))[0]
        mark = "" if o is None or w is None or o == w else ("  up" if w > o else "  DOWN")
        print(f"{d:<26}{'-' if o is None else o:>4}{'-' if w is None else w:>5}{mark}")
    print()
    for p in ("p0_count", "p1_count", "p2_count", "p3_count"):
        print(f"{p[:2].upper()}  {om.get(p, '?'):>3} -> {nm.get(p, '?')}")
    print()
    if not of or not nf:
        print("No findings found in one of the reports: compare by hand.")
        return
    print("Old finding -> new findings that look like it (same place in the code, or shared words)")
    for o in of:
        cands = []
        for n in nf:
            same_place, overlap = likeness(o, n)
            if same_place or overlap >= WEAK:
                cands.append((same_place, overlap, n))
        cands.sort(key=lambda c: (c[0], c[1]), reverse=True)
        print(f"  {o['p']}  {o['title'][:76]}")
        if not cands:
            print("       no look-alike found: fixed, or reworded (read the new list before you say fixed)")
            continue
        for same_place, overlap, n in cands[:2]:
            why = f"{same_place} place{'s' if same_place != 1 else ''}" if same_place else f"{overlap:.0%} words"
            if not same_place and overlap < STRONG:
                why += ", weak"
            label = f" [says: {n['label']}]" if n["label"] else ""
            print(f"       ~ {n['p']} ({why}){label}: {n['title'][:60]}")
    fresh = [n for n in nf if not any(matches(o, n) for o in of)]
    if fresh:
        print()
        print("New findings with no old look-alike (new problems, or ones a change made):")
        for n in fresh:
            label = f" [says: {n['label']}]" if n["label"] else ""
            print(f"  {n['p']}  {n['title'][:76]}{label}")
    print()
    print("One new finding can hold several old ones: read a \"no look-alike\" in the new report before you call it fixed.")


if __name__ == "__main__":
    main()
