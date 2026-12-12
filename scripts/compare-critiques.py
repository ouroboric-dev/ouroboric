#!/usr/bin/env python3
"""Compare two impeccable critique snapshots of the same target.

Usage: python3 -I compare-critiques.py [--anyway] OLD.md NEW.md

Before it compares, it reads the context sidecar of each record (OLD.md.context.yaml) and runs the comparison check
of the records design: when a sidecar is missing or bad, or the two do not compare, it prints NOT COMPARABLE and
the reason, and exits 1. With --anyway it prints the same as WARNING lines and compares all the same.

Prints the total and per-heuristic scores side by side, the P0-P3 counts, and for each finding of the old
snapshot the new findings that look like the same problem: those that name the same place in the code (a
backticked selector, function or file, line numbers dropped) or share many words. Finding ids are renumbered on
every run, so new F2 is not old F2. The matches are candidates: you decide fixed, partly fixed or still open.
Standard library only.
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import impeccable_context as ic  # noqa: E402

KIND = "critique"

HEURISTICS = {
    1: "System status", 2: "Real world", 3: "User control", 4: "Consistency", 5: "Error prevention",
    6: "Recognition", 7: "Flexibility", 8: "Minimalist", 9: "Error recovery", 10: "Help",
}
STRONG, WEAK = 0.25, 0.15  # share of words for a match, and for a weak one
STOP = set("""a an the and or of to in on at for with by is are be it its as that this from into no not one
two than then there when while what which who page map run node box boxes""".split())


def load(path):
    text = open(path, encoding="utf-8").read()
    meta, body = {}, text
    m = re.match(r"---\n(.*?)\n---\n(.*)", text, re.S)
    if m:
        body = m.group(2)
        for line in m.group(1).splitlines():
            k, _, v = line.partition(":")
            meta[k.strip()] = v.strip().strip('"')
    try:
        scores = {h["n"]: h["score"] for h in json.loads(meta.get("heuristics") or "[]")}
    except ValueError:
        scores = {}
    return meta, scores, findings(body)


def findings(body):
    out = []
    part = body.split("## All Findings", 1)
    if len(part) < 2:
        return out
    for line in part[1].splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) < 5 or not re.fullmatch(r"F\d+", cells[0]):
            continue
        fid, p, h, where, what = cells[:5]
        out.append({"id": fid, "p": p, "h": h, "where": where, "what": what,
                    "places": places(where + " " + what), "words": words(where + " " + what)})
    return out


def places(s):
    got = set()
    for tok in re.findall(r"`([^`]+)`", s):
        tok = re.sub(r":\d+([–-]\d+)?", "", tok)  # line numbers shift between runs
        for piece in re.split(r"[\s,/]+", tok):
            piece = piece.strip("()")
            if len(piece) > 2:
                got.add(piece.lower())
    return got


def words(s):
    return {w for w in re.findall(r"[a-z][a-z0-9-]{2,}", s.lower()) if w not in STOP}


def likeness(a, b):
    same_place = len(a["places"] & b["places"])
    union = a["words"] | b["words"]
    overlap = len(a["words"] & b["words"]) / len(union) if union else 0
    return same_place, overlap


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
    if om.get("target_identity") != nm.get("target_identity"):
        print("warning: the two snapshots name different targets")
    print()
    print(f"{'heuristic':<22}{'old':>4}{'new':>5}")
    for n, name in HEURISTICS.items():
        o, w = os_.get(n), ns.get(n)
        mark = "" if o is None or w is None or o == w else ("  up" if w > o else "  DOWN")
        print(f"{str(n) + ' ' + name:<22}{'-' if o is None else o:>4}{'-' if w is None else w:>5}{mark}")
    print()
    for p in ("p0_count", "p1_count", "p2_count", "p3_count"):
        print(f"{p[:2].upper()}  {om.get(p, '?'):>3} -> {nm.get(p, '?')}")
    print()
    if not of or not nf:
        print("No All Findings table in one of the snapshots: compare by hand.")
        return
    print("Old finding -> new findings that look like it (same place in the code, or shared words)")
    for o in of:
        cands = []
        for n in nf:
            same_place, overlap = likeness(o, n)
            if same_place or overlap >= WEAK:
                cands.append((same_place, overlap, n))
        cands.sort(key=lambda c: (c[0], c[1]), reverse=True)
        head = f"{o['id']:>4} {o['p']}  {o['what'][:70]}"
        if not cands:
            print(f"{head}\n       no look-alike found: fixed, or reworded (read the new list before you say fixed)")
            continue
        print(head)
        for same_place, overlap, n in cands[:2]:
            why = f"{same_place} place{'s' if same_place != 1 else ''}" if same_place else f"{overlap:.0%} words"
            if not same_place and overlap < STRONG:
                why += ", weak"
            print(f"       ~ {n['id']} {n['p']} ({why}): {n['what'][:60]}")
    old_hit = set()
    for n in nf:
        if any(likeness(o, n)[0] or likeness(o, n)[1] >= STRONG for o in of):
            old_hit.add(n["id"])
    fresh = [n for n in nf if n["id"] not in old_hit]
    if fresh:
        print()
        print("New findings with no old look-alike (new problems, or ones the fix made):")
        for n in fresh:
            print(f"{n['id']:>4} {n['p']}  {n['what'][:80]}")


if __name__ == "__main__":
    main()
