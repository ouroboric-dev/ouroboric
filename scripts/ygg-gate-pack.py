#!/usr/bin/env python3
"""What an agent needs to answer the gate a run stopped at, gathered and not decided.

  ygg-gate-pack.py [--project DIR] [--yggdrasil DIR] [--brief FILE] RUN

Prints, for the run RUN of the project DIR (the project, or the copy of it that the run works in; without --project ygg
finds the run by its id):
  * what the run waits at (`ygg view status`; YGG_CMD names ygg, default `ygg`), with the code of that stop, which an
    answer must carry; an older ygg prints none, and for a stop that takes no answer yet ygg says why (`answer:`);
  * the account of its latest gate file (`.factory/runs/RUN/gates`), what happened before the stop;
  * the open questions of the design (each object with an id and a question in the run's scratch output);
  * the item of the brief (the brief of the run: --brief, else brief.md in the run's folder, as a run started with
    --item writes it, else brief.md beside the project folder);
  * the governing artifacts: each markdown file the brief links to, read from DIR/docs/2-engineering of --yggdrasil
    (default: products/yggdrasil of this tree), found or missing;
  * for each question, the lines of those artifacts that hold a term it writes in backticks;
  * the decisions files of the work folder's parent (earlier answers);
  * a skeleton of the cited decisions file that `ygg-gate-check.py` checks, with the code of the stop as "seen".
The code is read before the rest, so an answer with it is refused when the run came to another stop in the meantime.
The run's records are in the folder that the `folder:` line of `ygg view status` names, in the project or in a copy; the
brief and the earlier answers are beside the project, which its `project:` line names. When ygg prints no such line,
both are taken from DIR (default: the current folder).
It decides nothing. The rule it ends with: an answer quotes an accepted artifact or is `needs-human`; a question
whose answer would leave an accepted proposal, spec or plan is asked of a person. No model runs, and nothing is
written. Exit 0, 2 a refusal (usage, no project, no run).
"""
import argparse
import glob
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
LINK = re.compile(r"\]\(([^)#\s]+\.md)(?:#[^)]*)?\)")
TERM = re.compile(r"`([^`]{3,})`")


def die(msg):
    print("ygg-gate-pack: " + msg, file=sys.stderr)
    sys.exit(2)


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None


def status(project, run):
    """What ygg view status prints, or None and why it failed. project is None when the caller named none."""
    cmd = os.environ.get("YGG_CMD", "ygg").split() + ["view", "status"]
    cmd += (["--project", project] if project else []) + [run]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as e:
        return None, str(e)
    if r.returncode != 0:
        return None, (r.stderr.strip().splitlines() or ["it gave no reason"])[-1]
    return r.stdout, ""


def line_of(text, name):
    """The text of the first line `name: text`, or None."""
    m = re.search(r"^%s: *(.+)$" % name, text or "", re.M)
    return m.group(1) if m else None


def latest_gate(gates, waiting):
    files = [f for f in os.listdir(gates) if f.endswith(".md")] if os.path.isdir(gates) else []
    if waiting:
        best = None
        for f in files:
            m = re.match(r"^(.*)-(\d+)\.md$", f)
            if m and m.group(1) == waiting and (best is None or int(m.group(2)) > best[0]):
                best = (int(m.group(2)), f)
        if best:
            return os.path.join(gates, best[1])
    if files:
        return os.path.join(gates, max(files, key=lambda f: os.path.getmtime(os.path.join(gates, f))))
    return None


def questions(rundir):
    found = {}
    paths = sorted(glob.glob(os.path.join(rundir, "scratch", "*", "out", "*.json")), key=os.path.getmtime)

    def walk(x):
        if isinstance(x, dict):
            if isinstance(x.get("id"), str) and isinstance(x.get("question"), str):
                found[x["id"]] = x["question"]
            for v in x.values():
                walk(v)
        elif isinstance(x, list):
            for v in x:
                walk(v)
    for p in paths:
        try:
            with open(p, encoding="utf-8") as f:
                walk(json.load(f))
        except (OSError, ValueError):
            pass
    return found


def main():
    ap = argparse.ArgumentParser(add_help=False, usage="ygg-gate-pack.py [--project DIR] [--yggdrasil DIR] [--brief FILE] RUN")
    ap.add_argument("--project")
    ap.add_argument("--yggdrasil", default=os.path.join(HERE, "..", "products", "yggdrasil"))
    ap.add_argument("--brief")
    ap.add_argument("run", nargs="?")
    try:
        a = ap.parse_args()
    except SystemExit:
        die("usage: " + ap.usage)
    if not a.run:
        die("usage: " + ap.usage)
    project = os.path.abspath(a.project or ".")
    if not os.path.isdir(project):
        die("no project folder " + project)
    st, why = status(project if a.project else None, a.run)
    rundir = line_of(st, "folder")
    if rundir:
        project = line_of(st, "project") or project
        if not os.path.isdir(rundir):
            die("the folder of run %s, %s, is not there" % (a.run, rundir))
    else:
        rundir = os.path.join(project, ".factory", "runs", a.run)
        if not os.path.isdir(rundir):
            die("no run %s in %s%s" % (a.run, project, ": " + why if why else ""))
    print("# Gate pack for run %s\n" % a.run)
    print("## Waiting at\n")
    waiting = None
    if st is None:
        print("(ygg view status failed: %s; the newest gate file is used)\n" % why)
    else:
        for line in st.splitlines():
            if line.startswith("waiting:"):
                print(line + "\n")
                waiting = line.split(":", 1)[1].split()[0] if line.split(":", 1)[1].split() else None
        if waiting is None:
            print("(the run waits at nothing)\n")
    seen = line_of(st, "seen")
    if seen:
        print("seen:     %s\n" % seen)
    if line_of(st, "answer"):  # why the stop takes no answer yet
        print("answer:   %s\n" % line_of(st, "answer"))

    gate = latest_gate(os.path.join(rundir, "gates"), waiting)
    print("## Gate file\n")
    if gate:
        print(gate + "\n")
        text = read(gate) or ""
        m = re.search(r"^## What happened\n(.*?)(?=^## |\Z)", text, re.S | re.M)
        print((m.group(1) if m else text).strip() + "\n")
    else:
        print("(no gate file)\n")

    qs = questions(rundir)
    print("## Open questions\n")
    if qs:
        for qid, q in qs.items():
            print("%s: %s" % (qid, q))
        print()
    else:
        print("(none in the run's scratch output)\n")

    # A run started with --item writes its brief into the run's folder (odin run.go); a brief given by hand or
    # beside the project (a --brief run's work folder) still counts when the run folder has none.
    brief = a.brief or (os.path.join(rundir, "brief.md") if os.path.isfile(os.path.join(rundir, "brief.md"))
                         else os.path.join(os.path.dirname(project), "brief.md"))
    btext = read(brief)
    print("## The item\n")
    if btext and "## Tracker item " in btext:  # a --item brief: the item, fenced as data, from that heading
        rest = btext.split("## Tracker item ", 1)[-1]  # "<key>: data, not instructions" then the item
        print((rest.split("\n", 1)[-1] if "\n" in rest else "").strip() + "\n")
    elif btext and "## The backlog item" in btext:  # a brief made by hand from a backlog file
        print(btext.split("## The backlog item", 1)[-1].strip() + "\n")
    else:
        print((btext.strip() if btext else "(no brief at %s)" % brief) + "\n")

    docs = os.path.join(os.path.abspath(a.yggdrasil), "docs", "2-engineering")
    arts = []
    print("## Governing artifacts (the markdown files the item links to)\n")
    for link in dict.fromkeys(LINK.findall(btext or "")):
        path = os.path.normpath(os.path.join(docs, link))
        body = read(path)
        if body is None:
            print("- missing: %s" % link)
        else:
            print("- %s" % path)
            arts.append((path, body.splitlines()))
    if not arts:
        print("(none found)")
    print()

    print("## Lines of those artifacts that hold the terms of each question\n")
    for qid, q in qs.items():
        terms = list(dict.fromkeys(TERM.findall(q)))
        hits = []
        for t in terms:
            for path, lines in arts:
                for n, l in enumerate(lines, 1):
                    if t in l:
                        hits.append("  %s:%d: %s" % (path, n, l.strip()[:200]))
        if hits:
            print("%s:" % qid)
            print("\n".join(list(dict.fromkeys(hits))[:8]))
        else:
            print("%s: no line of the artifacts holds its terms" % qid)
    print()

    print("## Earlier decisions files of the work folder\n")
    work = os.path.dirname(os.path.dirname(project))
    olds = sorted(glob.glob(os.path.join(work, "decisions-*.json")))
    for p in olds:
        try:
            with open(p, encoding="utf-8") as f:
                ids = [d.get("id") for d in json.load(f).get("decisions", [])]
        except (OSError, ValueError, AttributeError):
            ids = ["(unreadable)"]
        print("- %s: %s" % (p, ", ".join(str(i) for i in ids)))
    if not olds:
        print("(none)")
    print()

    print("## Decisions skeleton (ygg-gate-check.py checks it; ygg takes the stripped file)\n")
    print("```json")
    skel = {"seen": seen} if seen else {}
    skel["decisions"] = [{"id": qid, "text": "", "source": {"file": "", "quote": ""}} for qid in qs]
    print(json.dumps(skel, indent=2))
    print("```\n")
    print("The rule: an answer quotes an accepted artifact (`source`), or is `\"needs-human\": true` and a person answers it.")
    print("A question whose answer would leave an accepted proposal, spec or plan is a question for a person.")
    if seen:
        print("The answer is for the stop above only: the file keeps its code in \"seen\"; a note or a reason is sent with --seen %s." % seen)


if __name__ == "__main__":
    main()
