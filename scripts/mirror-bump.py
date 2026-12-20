#!/usr/bin/env python3
# Prepare the pull requests that move each repo's CI job image to what scripts/ci-images.json lists (image mirror,
# OU-WI-05), and open them once you have pushed the branches.
#   mirror-bump.py [--list FILE] [--branch NAME] [--dry-run] REPO_DIR...        prepare
#   mirror-bump.py [--list FILE] [--branch NAME] --open REPO_DIR...             open the pull requests
# A bump is two steps: the list changes in this repo and `mirror-images.yml` copies the image on `main`; then each repo's
# `ci.yml` names the new tag and digest. This script does the second step. For each REPO_DIR (a clone) it reads the
# workflow files at origin/main, rewrites every ghcr.io/ouroboric-dev/mirror/<name>[:tag][@digest] to the list's entry
# (the tag when the list has one, then the digest), and makes the branch (default ci-mirror-bump-<today>) with one commit
# on origin/main. It builds the commit with git plumbing: your checkout, branch and working tree are never touched.
# It prints REPO_DIR, the branch and the command that pushes it. A job image that is not on the mirror is left alone. A
# repo that already names the listed image is "up to date". --dry-run reports each change and writes nothing.
# Pushing a branch that changes .github/workflows needs the `workflows` permission, which the bot does not have: you push
# the branches yourself. --open then opens each pull request through scripts/pr-open.sh (auto-merge armed, a human's
# approval decides the merge); it refuses, opening nothing, when a branch is not on origin yet. Nothing is merged.
# Refuses (exit 2, nothing changed in any repo) a list that is not valid, a mirror name the list lacks, a branch that
# exists, a folder that is not a clone with origin/main, and, for --open, a branch that is missing or not pushed.
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import date
from pathlib import Path

HERE = Path(__file__).resolve().parent
MIRROR_PREFIX = "ghcr.io/ouroboric-dev/mirror/"
DIGEST = re.compile(r"sha256:[0-9a-f]{64}")
IMAGE = re.compile(r"ghcr\.io/ouroboric-dev/mirror/([A-Za-z0-9._-]+)((?::[A-Za-z0-9._-]+)?(?:@sha256:[0-9a-f]+)?)")
TITLE = "CI: pull the job image from the organisation's mirror (OU-WI-05)"
MESSAGE = (
    TITLE + "\n\n"
    "The job image names the copy that scripts/ci-images.json lists on ghcr.io/ouroboric-dev/mirror, at its tag and\n"
    "digest. The mirror-images workflow in the ouroboric repo has copied that image.\n"
)
BODY = (
    "## Summary\n\n"
    "The job image of the workflow names the organisation's mirror copy at the tag and digest that\n"
    "`scripts/ci-images.json` lists in the ouroboric repo, which the `mirror-images` workflow has copied (OU-WI-05).\n"
    "Only the image reference changes.\n\n"
    "Prepared by `scripts/mirror-bump.py`.\n"
)


class Refused(Exception):
    pass


def git(repo, *args, env=None, inp=None, check=True):
    done = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, env=env, input=inp)
    if check and done.returncode != 0:
        raise Refused(f"{repo}: git {' '.join(args[:2])} failed: {(done.stderr or done.stdout).strip().splitlines()[-1:]}")
    return done


def load_list(path):
    try:
        rows = json.loads(Path(path).read_text(encoding="utf-8"))
        if not isinstance(rows, list) or not rows:
            raise ValueError("it is not a non-empty list")
        target = {}
        for row in rows:
            mirror, digest, tag = row["mirror"], row["digest"], row.get("tag")
            if not mirror.startswith(MIRROR_PREFIX):
                raise ValueError(f"{mirror} is not under {MIRROR_PREFIX}")
            if not DIGEST.fullmatch(digest):
                raise ValueError(f"{mirror} has no full sha256 digest")
            target[mirror[len(MIRROR_PREFIX):]] = mirror + (f":{tag}" if tag else "") + "@" + digest
        return target
    except (OSError, ValueError, KeyError, TypeError) as err:
        raise Refused(f"the list {path} is not valid: {err}") from err


def changes(repo, target):
    """[(file, new text, [(line, old, new)])] for the workflow files at origin/main of repo."""
    if git(repo, "rev-parse", "--git-dir", check=False).returncode != 0:
        raise Refused(f"{repo} is not a git clone")
    if git(repo, "rev-parse", "--verify", "-q", "origin/main", check=False).returncode != 0:
        raise Refused(f"{repo} has no origin/main (fetch it first)")
    names = git(repo, "ls-tree", "-r", "--name-only", "origin/main", "--", ".github/workflows").stdout.split("\n")
    out = []
    for name in sorted(n for n in names if n.endswith((".yml", ".yaml"))):
        text = git(repo, "show", f"origin/main:{name}").stdout
        seen = []

        def swap(m, seen=seen):
            if m.group(1) not in target:
                raise Refused(f"{repo} {name}: the mirror image {m.group(1)} is not on the list")
            new = target[m.group(1)]
            seen.append((m.group(0), new))
            return new

        lines, edits = [], []
        for number, line in enumerate(text.split("\n"), 1):
            before = len(seen)
            lines.append(IMAGE.sub(swap, line))
            edits += [(number, old, new) for old, new in seen[before:] if old != new]
        if edits:
            out.append((name, "\n".join(lines), edits))
    return out


def commit(repo, branch, files):
    """The branch at one commit on origin/main with the new files, made without touching the checkout."""
    parent = git(repo, "rev-parse", "origin/main").stdout.strip()
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, GIT_INDEX_FILE=str(Path(tmp) / "index"))
        git(repo, "read-tree", parent, env=env)
        for name, text, _ in files:
            blob = git(repo, "hash-object", "-w", "--stdin", inp=text).stdout.strip()
            mode = git(repo, "ls-tree", parent, "--", name).stdout.split()[0]
            git(repo, "update-index", "--cacheinfo", f"{mode},{blob},{name}", env=env)
        tree = git(repo, "write-tree", env=env).stdout.strip()
    sha = git(repo, "commit-tree", tree, "-p", parent, "-m", MESSAGE).stdout.strip()
    git(repo, "update-ref", f"refs/heads/{branch}", sha, "")


def prepare(repos, target, branch, dry):
    plans = []
    for repo in repos:
        files = changes(repo, target)
        if files and not dry and git(repo, "rev-parse", "--verify", "-q", f"refs/heads/{branch}", check=False).returncode == 0:
            raise Refused(f"{repo}: the branch {branch} exists")
        plans.append((repo, files))
    for repo, files in plans:
        if not files:
            print(f"{repo}: up to date")
            continue
        for name, _, edits in files:
            for number, old, new in edits:
                print(f"{repo} {name}:{number} {old} -> {new}")
        if not dry:
            commit(repo, branch, files)
            print(f"{repo}\t{branch}\tgit -C {repo} push -u origin {branch}")


def open_prs(repos, branch):
    for repo in repos:
        if git(repo, "rev-parse", "--verify", "-q", f"refs/heads/{branch}", check=False).returncode != 0:
            raise Refused(f"{repo}: no branch {branch} (run without --open first)")
        if git(repo, "ls-remote", "--exit-code", "--heads", "origin", branch, check=False).returncode != 0:
            raise Refused(f"{repo}: the branch {branch} is not on origin; push it first: git -C {repo} push -u origin {branch}")
    pr_open = os.environ.get("MIRROR_BUMP_PR_OPEN", str(HERE / "pr-open.sh"))
    with tempfile.TemporaryDirectory() as tmp:
        body = Path(tmp) / "body.md"
        body.write_text(BODY, encoding="utf-8")
        for repo in repos:
            done = subprocess.run([pr_open, Path(repo).resolve().name, "--base", "main", "--head", branch,
                                   "--title", TITLE, "--body-file", str(body)], capture_output=True, text=True)
            sys.stdout.write(done.stdout)
            if done.returncode != 0:
                sys.stderr.write(done.stderr)
                raise Refused(f"{repo}: pr-open.sh failed (exit {done.returncode})")


def main(argv):
    ap = argparse.ArgumentParser(prog="mirror-bump.py", usage="mirror-bump.py [--list FILE] [--branch NAME] [--dry-run | --open] REPO_DIR...")
    ap.add_argument("--list", default=str(HERE / "ci-images.json"))
    ap.add_argument("--branch", default=f"ci-mirror-bump-{date.today():%Y%m%d}")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--open", action="store_true")
    ap.add_argument("repos", nargs="*")
    try:
        args = ap.parse_args(argv)
    except SystemExit as err:
        return 2 if err.code else 0
    if not args.repos or (args.dry_run and args.open):
        ap.print_usage(sys.stderr)
        return 2
    try:
        if args.open:
            open_prs(args.repos, args.branch)
        else:
            prepare(args.repos, load_list(args.list), args.branch, args.dry_run)
    except Refused as err:
        print(f"mirror-bump: {err}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
