#!/usr/bin/env python3
# Keep Impeccable's critique and audit reports as records, in the repo where they were made
# (standards/urd/README.md, the place .impeccable/records/).
#   impeccable-record.py [--check] [--from SRC] [--from-root PATH] [REPO]
# Impeccable writes each report to .impeccable/critique/ or .impeccable/audit/ and keeps those folders out of
# git: they are its local state, and polish later marks a critique "closed: true". This copies each report that
# has no record yet to REPO/.impeccable/records/<critique|audit>/, under the same name, as it was written, except:
#   - a path inside the repo the report was made in (--from-root, by default SRC's absolute path) becomes
#     relative to it, and another path in the home folder starts with ~/;
#   - the line "closed: true" in the front matter is left out, so a record says what the report said when made.
# A record is never rewritten: "kept" means it exists already. A record that would still name the operator (their
# login or their home folder's name as a whole word, in any case, as check-repos.sh's operator check finds them;
# CHECK_REPOS_OPERATOR replaces those names) is refused and not written, and the exit status is 1.
# --check writes nothing and exits 1 when a report has no record ("MISSING").
# SRC is the checkout the reports are read from (default REPO; REPO defaults to the current folder). It prints one
# line per report, with paths relative to SRC or REPO: "recorded", "kept", "REFUSED" or "MISSING".
# Run it as `python3 -I`; it uses the standard library only.
import argparse
import os
import re
import sys

KINDS = ("critique", "audit")
NOT_REPORTS = {"ignore.md"}


def operator_names():
    given = os.environ.get("CHECK_REPOS_OPERATOR")
    if given is not None:
        return [n for n in given.split() if n]
    names = [os.environ.get("USER") or "", os.path.basename(os.path.expanduser("~").rstrip("/"))]
    return sorted({n for n in names if n})


def names_operator(text, names):
    # git grep -w: a word is made of letters, digits and underscores.
    return any(re.search(r"(?<![A-Za-z0-9_])" + re.escape(n) + r"(?![A-Za-z0-9_])", text, re.I) for n in names)


def clean(text, root, home):
    root = root.rstrip("/")
    text = text.replace(root + "/", "")
    text = re.sub(re.escape(root) + r"(?![\w.-])", ".", text)
    home = home.rstrip("/")
    if home and home != "/":
        text = text.replace(home + "/", "~/")
    head = re.match(r"---\n.*?\n---\n", text, re.S)
    if head:
        front = re.sub(r"(?m)^closed:\s*true\s*\n", "", head.group(0))
        text = front + text[head.end():]
    return text


def reports(src):
    for kind in KINDS:
        folder = os.path.join(src, ".impeccable", kind)
        if not os.path.isdir(folder):
            continue
        for name in sorted(os.listdir(folder)):
            path = os.path.join(folder, name)
            if name.endswith(".md") and name not in NOT_REPORTS and os.path.isfile(path):
                yield kind, name, path


def main():
    ap = argparse.ArgumentParser(description="Keep Impeccable's critique and audit reports as records.")
    ap.add_argument("repo", nargs="?", default=".")
    ap.add_argument("--from", dest="src")
    ap.add_argument("--from-root")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    repo = os.path.abspath(a.repo)
    src = os.path.abspath(a.src) if a.src else repo
    root = a.from_root or src
    home = os.path.expanduser("~")
    names = operator_names()
    status = 0
    for kind, name, path in reports(src):
        rel_record = os.path.join(".impeccable", "records", kind, name)
        record = os.path.join(repo, rel_record)
        rel_report = os.path.join(".impeccable", kind, name)
        if os.path.exists(record):
            if not a.check:
                print("kept " + rel_record)
            continue
        if a.check:
            print("MISSING " + rel_report)
            status = 1
            continue
        with open(path, encoding="utf-8") as f:
            text = clean(f.read(), root, home)
        if names and names_operator(text, names):
            print("REFUSED " + rel_report + ": the record would name the operator")
            status = 1
            continue
        os.makedirs(os.path.dirname(record), exist_ok=True)
        with open(record, "w", encoding="utf-8") as f:
            f.write(text)
        print("recorded " + rel_record)
    return status


if __name__ == "__main__":
    sys.exit(main())
