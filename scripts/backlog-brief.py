#!/usr/bin/env python3
"""A change request from a backlog item (backlog intake, BR-T01). Agent-run.

  backlog-brief.py [--backlog FILE] [--yggdrasil DIR] [--out FILE] B-nnn
  backlog-brief.py [--backlog FILE] [--yggdrasil DIR] --list
  backlog-brief.py [--backlog FILE] [--yggdrasil DIR] --check | --next-id

The first form writes the brief for one item to standard output (or --out): a heading, the rules of a run, and the
item's own text word for word. It is what `ygg run --graph voluspa/change --brief` takes. It refuses (exit 2, the
reason on standard error) an item that does not exist, whose Status says it is done, or whose Where does not
resolve to exactly one leaf: no leaf, or more than one (split the item first). --list prints, tab separated, each open
item that passes, with its leaf and title, and says on standard error how many were refused and why. No model runs.

The leaf of an item. The leaves are the submodules in DIR/.gitmodules (DIR is the yggdrasil umbrella: by default
products/yggdrasil of this tree, else the yggdrasil folder beside it). A leaf named in Where, as a word of its own
(`odin`) or as the start of a path (`odin/internal/x.go`, `engine/odin/internal/x.go`), is the leaf. With none named, a path in Where (a backticked token with a slash or an extension, a trailing
/** or a :line cut off, a glob allowed) names each leaf that tracks that file or folder. A path outside every leaf,
such as the work folder, names none. The backlog is DIR/docs/2-engineering/backlog.md unless --backlog says another.
--check exits 1 and names each id that two items share (with their lines), 0 when the ids are distinct; --next-id
prints the first id above the highest one (B-001 for an empty backlog) and exits 1 on a duplicate (B-536). Neither
reads the leaves. Nothing is written but --out. Exit 0 done, 2 refused.
"""
import argparse
import fnmatch
import os
import re
import subprocess
import sys

DONE = re.compile(r"(done|closed|fixed|superseded|merged|implemented|obsolete|wontfix|won't)\b", re.I)
HEADING = re.compile(r"^#{1,3} ")
ITEM = re.compile(r"^### (B-\d+): (.*)$")
ID = re.compile(r"^B-\d+$")

RULES = """## Rules for this change

- Change one module: the leaf `{leaf}`. Do not edit another leaf, a library, a realm or the umbrella. If the item
  cannot be done in that leaf alone, say so in the proposal and stop.
- Do the item and nothing else. Something found on the way goes in a note of the proposal, not in the change.
- Write the failing test first, and see it fail for the reason the item gives.
- Do not weaken a guardrail: an approval point, a sandbox setting, a policy, a ruleset or a security test. A change
  to a path that the leaf's `guardrails.yaml` guards stops the run for a person: do not plan around that stop.
- Add no module dependency unless the item asks for one.
"""


def die(msg):
    print("backlog-brief: " + msg, file=sys.stderr)
    sys.exit(2)


def default_umbrella():
    here = os.path.dirname(os.path.abspath(__file__))
    sibling = os.path.join(here, "..", "..", "yggdrasil")
    inside = os.path.join(here, "..", "products", "yggdrasil")
    if not os.path.exists(os.path.join(sibling, ".gitmodules")) and os.path.exists(os.path.join(inside, ".gitmodules")):
        return os.path.normpath(inside)
    return os.path.normpath(sibling)


def git(dir_, *args):
    return subprocess.run(["git", "-C", dir_, *args], check=True, capture_output=True, text=True).stdout


def leaves(umbrella):
    """name -> (path, tracked files) of each submodule of the umbrella that is a git repo."""
    mods = os.path.join(umbrella, ".gitmodules")
    if not os.path.exists(mods):
        die("no .gitmodules in " + umbrella + " (--yggdrasil)")
    out = subprocess.run(["git", "config", "-f", mods, "--get-regexp", r"^submodule\..*\.path$"],
                         capture_output=True, text=True).stdout
    found = {}
    for line in out.splitlines():
        key, path = line.split(" ", 1)
        name = key[len("submodule."):-len(".path")]
        full = os.path.join(umbrella, path)
        if os.path.isdir(full):
            try:
                found[name] = (path, git(full, "ls-files").splitlines())
            except (subprocess.CalledProcessError, OSError):
                pass
    return found


def items(text):
    """id -> (title, the item's text, from its heading to the next heading)."""
    lines = text.splitlines()
    out, i = {}, 0
    while i < len(lines):
        m = ITEM.match(lines[i])
        if not m:
            i += 1
            continue
        j = i + 1
        while j < len(lines) and not HEADING.match(lines[j]):
            j += 1
        out[m.group(1)] = (m.group(2), "\n".join(lines[i:j]).rstrip() + "\n")
        i = j
    return out


def field(body, name):
    """The text of a `- **Name:**` field: its line and the lines that continue it."""
    lines = body.splitlines()
    for i, line in enumerate(lines):
        m = re.match(r"^- \*\*" + name + r":\*\*\s*(.*)$", line)
        if m:
            parts = [m.group(1)]
            for nxt in lines[i + 1:]:
                if not nxt.strip() or nxt.startswith("- **"):
                    break
                parts.append(nxt.strip())
            return " ".join(parts)
    return ""


def path_tokens(where):
    toks = []
    for t in re.findall(r"`([^`]+)`", where):
        t = re.sub(r"\s*\(.*$", "", t).strip()
        t = re.sub(r":\d+$", "", t)
        if not t or t[0] in "~/$<" or any(c in t for c in " $<>"):
            continue
        # a path has a slash or an extension; `schema/**` is one, and names the folder `schema`
        if "/" in t or re.search(r"\.[A-Za-z0-9]{1,5}$", t):
            toks.append(re.sub(r"/\*\*?$", "", t))
    return toks


def tracks(files, token):
    if any(c in token for c in "*?["):
        return any(fnmatch.fnmatch(f, token) for f in files)
    return any(f == token or f.startswith(token.rstrip("/") + "/") for f in files)


def resolve(where, found):
    """The leaf names a Where resolves to, sorted: one is a pass."""
    named = {n for n in found if re.search(r"(?<![\w/.-])" + re.escape(n) + r"(?![\w/-])", where)}
    # a token that starts with a leaf's name or its folder (`gleipnir/sandbox/driver.go`, `engine/odin/internal/x.go`)
    for t in re.findall(r"`([^`]+)`", where):
        for n, (path, _) in found.items():
            if t == n or t.startswith(n + "/") or t.startswith(path + "/"):
                named.add(n)
    if named:
        return sorted(named)
    toks = path_tokens(where)
    return sorted(n for n, (_, files) in found.items() if any(tracks(files, t) for t in toks))


def check(item_id, item, found):
    """(leaf, "") for an item that can be run, else ("", reason key, message)."""
    title, body = item
    status = field(body, "Status")
    if DONE.match(status):
        return "", "done", "is done (Status: " + status[:60] + ")"
    hits = resolve(field(body, "Where"), found)
    if not hits:
        return "", "no leaf", "has no leaf: its Where names none and no path in it is tracked by a leaf"
    if len(hits) > 1:
        return "", "spans leaves", "spans leaves (" + ", ".join(hits) + "): split the item first"
    return hits[0], "", ""


def duplicates(text):
    """The ids that two or more items share, each with the 1-based lines of its headings."""
    seen = {}
    for n, line in enumerate(text.split("\n"), 1):
        m = ITEM.match(line)
        if m:
            seen.setdefault(m.group(1), []).append(n)
    return seen


def main():
    ap = argparse.ArgumentParser(add_help=False, usage="backlog-brief.py [--backlog FILE] [--yggdrasil DIR] [--out FILE] (B-nnn | --list | --check | --next-id)")
    ap.add_argument("--backlog")
    ap.add_argument("--yggdrasil", default=default_umbrella())
    ap.add_argument("--out")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--next-id", action="store_true", dest="next_id")
    ap.add_argument("item", nargs="?")
    try:
        a = ap.parse_args()
    except SystemExit:
        print("usage: " + ap.usage, file=sys.stderr)
        sys.exit(2)
    modes = [bool(a.item), a.list, a.check, a.next_id]
    if sum(modes) != 1:
        die("usage: " + ap.usage)
    umbrella = os.path.abspath(a.yggdrasil)
    path = a.backlog or os.path.join(umbrella, "docs", "2-engineering", "backlog.md")
    try:
        with open(path, encoding="utf-8") as f:
            all_items = items(f.read())
    except OSError as e:
        die("cannot read the backlog: " + str(e))
    if a.check or a.next_id:
        with open(path, encoding="utf-8") as f:
            seen = duplicates(f.read())
        dups = {i: n for i, n in seen.items() if len(n) > 1}
        for item_id in sorted(dups):
            print("backlog-brief: %s is on %d items, lines %s" % (item_id, len(dups[item_id]),
                  " and ".join(str(n) for n in dups[item_id])), file=sys.stderr)
        if dups:
            sys.exit(1)
        if a.next_id:
            top = max((int(i[2:]) for i in seen), default=0)
            print("B-%03d" % (top + 1))
        return
    found = leaves(umbrella)

    if a.list:
        ok, refused = [], {}
        for item_id, item in all_items.items():
            leaf, key, _ = check(item_id, item, found)
            if leaf:
                ok.append("%s\t%s\t%s" % (item_id, leaf, item[0]))
            else:
                refused[key] = refused.get(key, 0) + 1
        print("\n".join(ok))
        why = ", ".join("%s %d" % (k, refused[k]) for k in sorted(refused))
        print("backlog-brief: %d can be run, %d refused (%s)" % (len(ok), sum(refused.values()), why), file=sys.stderr)
        return

    if not ID.match(a.item):
        die(repr(a.item) + " is not an item id (B-nnn)")
    if a.item not in all_items:
        die("no item " + a.item + " in " + path)
    leaf, key, msg = check(a.item, all_items[a.item], found)
    if not leaf:
        die(a.item + " " + msg)
    title, body = all_items[a.item]
    brief = ("# Change request from backlog item %s: %s\n\n"
             "This change request is an item of Yggdrasil's backlog. The rules of the change come first. The item is below, "
             "word for word.\n\n%s\n## The backlog item\n\n%s") % (a.item, title, RULES.format(leaf=leaf), body)
    if a.out:
        with open(a.out, "w", encoding="utf-8") as f:
            f.write(brief)
    else:
        sys.stdout.write(brief)


if __name__ == "__main__":
    main()
