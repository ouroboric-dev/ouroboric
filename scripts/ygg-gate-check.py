#!/usr/bin/env python3
"""Check that the answers to a gate are grounded: each quotes an accepted artifact, or says a person must answer.

  ygg-gate-check.py [--root DIR] [--ids q1,q2,...] [--strip OUT] DECISIONS.json

DECISIONS.json is the decisions file of `ygg run approve|reject --decisions`, with one more field in each entry:

  {"decisions": [{"id": "q1", "text": "the answer",
                  "source": {"file": "docs/.../proposal.md", "quote": "words the file holds"}}]}

or `"needs-human": true` in place of "source", for a question whose answer no accepted artifact gives (the check then
fails, naming it: a person answers it). The quote must be in the file, read from DIR (default: the current folder;
a file outside DIR is refused) once runs of white space are one space, so a quote may cross the line breaks of
markdown. A quote of fewer than 12 characters proves nothing and is refused. The file of a rejection may
hold a "reason" beside "decisions": it needs a "reason-source" of the same form. A file may hold "seen", the code of
the stop that it answers: ygg-gate-send.sh reads it, and OUT does not get it. --ids names the question ids of the
gate: each must be answered. With --strip OUT, and only when every check passes, OUT gets the file that ygg takes
(only "id" and "text" of each entry, and the reason). No model runs; nothing is read but the named files.

Exit 0 every answer is grounded, 1 a finding (each printed on standard error), 2 a refusal (usage, an unreadable or
invalid file). The rule behind it: a delegated answer never leaves an accepted proposal, spec or plan.
"""
import argparse
import json
import os
import re
import sys

MIN_QUOTE = 12


def die(msg, code=2):
    print("ygg-gate-check: " + msg, file=sys.stderr)
    sys.exit(code)


def squash(s):
    return re.sub(r"\s+", " ", s).strip()


def main():
    ap = argparse.ArgumentParser(add_help=False, usage="ygg-gate-check.py [--root DIR] [--ids IDS] [--strip OUT] DECISIONS.json")
    ap.add_argument("--root", default=".")
    ap.add_argument("--ids")
    ap.add_argument("--strip")
    ap.add_argument("file", nargs="?")
    try:
        a = ap.parse_args()
    except SystemExit:
        die("usage: " + ap.usage)
    if not a.file:
        die("usage: " + ap.usage)
    try:
        with open(a.file, encoding="utf-8") as f:
            data = json.load(f)
    except OSError as e:
        die("cannot read " + a.file + ": " + str(e))
    except ValueError as e:
        die(a.file + " is not JSON: " + str(e))
    entries = data.get("decisions") if isinstance(data, dict) else None
    if not isinstance(entries, list) or not entries:
        die(a.file + " has no \"decisions\" list")

    root = os.path.realpath(a.root)
    findings = []
    seen = set()
    for n, e in enumerate(entries, 1):
        if not isinstance(e, dict):
            findings.append("entry %d is not an object" % n)
            continue
        qid = e.get("id")
        label = qid if isinstance(qid, str) and qid else "entry %d" % n
        if not isinstance(qid, str) or not qid:
            findings.append("%s: no id" % label)
        elif qid in seen:
            findings.append("%s: the id is used twice" % label)
        else:
            seen.add(qid)
        if not isinstance(e.get("text"), str) or not e["text"].strip():
            findings.append("%s: no text" % label)
        src, human = e.get("source"), e.get("needs-human")
        if src is not None and human:
            findings.append("%s: has both a source and needs-human" % label)
        elif human:
            findings.append("%s: needs a person: no accepted artifact answers it" % label)
        elif src is None:
            findings.append("%s: has no source (a quote of an accepted artifact) and no needs-human" % label)
        else:
            findings.extend(check_source(label, src, root))
    reason = data.get("reason")
    if reason is not None:
        if not isinstance(reason, str) or not reason.strip():
            findings.append("reason: no text")
        if data.get("reason-source") is None:
            findings.append("reason: has no source (\"reason-source\": a quote of an accepted artifact)")
        else:
            findings.extend(check_source("reason", data["reason-source"], root))
    if a.ids:
        for want in [x for x in a.ids.split(",") if x]:
            if want not in seen:
                findings.append("%s: the gate asks it and no answer has its id" % want)
    if findings:
        for f in findings:
            print("ygg-gate-check: " + f, file=sys.stderr)
        sys.exit(1)
    if a.strip:
        out = {"decisions": [{"id": e["id"], "text": e["text"]} for e in entries]}
        if reason is not None:
            out["reason"] = reason
        try:
            with open(a.strip, "w", encoding="utf-8") as f:
                json.dump(out, f)
        except OSError as e:
            die("cannot write " + a.strip + ": " + str(e))
    print("ygg-gate-check: ok (%d answer(s), each quoting an accepted artifact)" % len(entries))


def check_source(label, src, root):
    if not isinstance(src, dict) or not isinstance(src.get("file"), str) or not isinstance(src.get("quote"), str):
        return ["%s: source needs a \"file\" and a \"quote\"" % label]
    path = os.path.realpath(os.path.join(root, src["file"]))
    if path != root and not path.startswith(root + os.sep):
        return ["%s: the file %s is outside %s" % (label, src["file"], root)]
    quote = squash(src["quote"])
    if len(quote) < MIN_QUOTE:
        return ["%s: the quote is too short to prove anything (%d characters; at least %d)" % (label, len(quote), MIN_QUOTE)]
    try:
        with open(path, encoding="utf-8") as f:
            text = squash(f.read())
    except OSError:
        return ["%s: the file %s cannot be read" % (label, src["file"])]
    if quote not in text:
        return ["%s: the quote is not in %s" % (label, src["file"])]
    return []


if __name__ == "__main__":
    main()
