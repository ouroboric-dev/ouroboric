#!/usr/bin/env python3
# Keep Impeccable's critique and audit reports as records, in the repo where they were made, each with its context
# (standards/urd/README.md, the place .impeccable/records/).
#   impeccable-record.py [--check] [--from SRC] [--from-root PATH] [context flags] [--report NAME]
#                        [--judging DIR] [--context-for RECORD] [--index] [REPO]
# Impeccable writes each report to .impeccable/critique/ or .impeccable/audit/ and keeps those folders out of
# git: they are its local state, and polish later marks a critique "closed: true". This copies each report that
# has no record yet to REPO/.impeccable/records/<critique|audit>/, under the same name, as it was written, except:
#   - a path inside the repo the report was made in (--from-root, by default SRC's absolute path) becomes
#     relative to it, and another path in the home folder starts with ~/;
#   - the line "closed: true" in the front matter is left out, so a record says what the report said when made.
# A record is never rewritten: "kept" means it exists already, and its sidecar is never touched. A record that would
# still name the operator (their login or their home folder's name as a whole word, in any case, as check-repos.sh's
# operator check finds them; CHECK_REPOS_OPERATOR replaces those names) is refused and not written, and the exit
# status is 1.
# --check writes nothing and exits 1 when anything is wrong, one line "WORD <path>[: detail]" each, the path relative to
# REPO: "MISSING" (a report has no record), "NO CONTEXT" (a record has no sidecar), "BAD CONTEXT" (a sidecar does not
# parse, breaks a rule, or names a compares_with record that is not there), "REFUSED" (forbidden content in a sidecar),
# "NOT COMPARABLE <kind>/<a> -> <kind>/<b>: <field> differ (<a's value> vs <b's value>)" (a names b in compares_with;
# one line per field), "TREE MISMATCH" (the sidecar's commit resolves but its tree is another), "UNTAGGED" (it resolves
# and refs/tags/judged/<tree12> is not here; the line holds the push command) and "STALE INDEX". A commit that does not
# resolve (a fresh clone) is checked for neither. A sidecar that is not valid takes part in no comparison.
# The index .impeccable/records/README.md (impeccable_context.render_index) is written after each run that records
# something, and by --index alone, which prints "recorded .impeccable/records/README.md" when the file changed.
# With no records there is no index.
# SRC is the checkout the reports are read from (default REPO; REPO defaults to the current folder).
#
# The context. A record <name>.md is written with its sidecar <name>.md.context.yaml (impeccable_context.py holds the
# schema), both or neither. A new report with no context is "NO CONTEXT". The context comes from --judging, from
# flags, or both (a flag overrides the file):
#   --tree HASH  --commit X  --fixture ID/VERSION  --fixture-source HASH  --runs A,B
#   --state NAME=HOW[,since=D][,last_visit=V]  (repeatable; HOW is generated, faked-in-browser or live)
#   --scope S  --impeccable V  --judge-saw A,B  --compares-with RECORD (repeatable)  --note TEXT
# --commit X that resolves in REPO is stored as its full hash and gives build.tree (X^{tree}); with --tree too, the
# two must agree. A commit that does not resolve must be a full 40-hex hash and needs --tree.
# --judging DIR reads DIR/judging.yaml (the sidecar's fields, plus kind and brief, which is not kept; kind must be
# the report's folder) and the reports in DIR/build/.impeccable/, with --from-root DIR/build; a path elsewhere under
# DIR (such as DIR/fixture/<state>/) becomes relative to DIR, so the record holds no absolute path of the folder
# (the longest root wins; each root also by its real path, as when /tmp is a link). A root counts only where a path
# starts, and alone it becomes "." ("./" before a full stop); file://ROOT/x becomes file:x. A report that, cleaned,
# still holds DIR (given or real) or a scratchpad path (/tmp/claude-) is "REFUSED <path>: the record would name the
# judging folder" and is not written. Several new reports share its context. With flags alone, more than one new
# report needs --report NAME (a report's file name): else every new report is
# "NO CONTEXT ...: more than one new report: name one with --report" and nothing is written.
# --judging DIR whose judging.yaml is missing or does not parse prints "MISSING <DIR>/judging.yaml" or
# "BAD CONTEXT <DIR>/judging.yaml: <why>" and exits 1, writing nothing.
# --check and --index together are a usage error (exit 2, nothing written).
# --context-for RECORD (a path under .impeccable/records/, relative to REPO or absolute) writes the sidecar of a
# record that has none and records no reports; an existing sidecar is "kept" (with no TAG line).
# RECORD must be a .md file that is not a sidecar and not ignore.md: else "BAD CONTEXT <path>: not a record", exit 1.
# A sidecar is never overwritten, not even when its record is missing (an orphan): the report is then "kept <sidecar>"
# and "BAD CONTEXT <record>: a sidecar exists without its record", exit 1, and neither file is written.
# A report whose context breaks a rule is "BAD CONTEXT <path>: <problem>"; one that holds a session id, claude.ai, a
# scratchpad path, a Claude-Session trailer or the operator's name is "REFUSED". Neither stops the other reports.
# It prints one line per report, with paths relative to SRC or REPO: "recorded", "kept", "REFUSED", "MISSING",
# "NO CONTEXT" or "BAD CONTEXT". After a record or a --context-for sidecar whose commit resolves it prints
# "TAG judged/<tree12> <commit>: <command>": the command that makes the tag here and pushes it:
# `git tag judged/<tree12> <commit> && scripts/as-bot.sh <repo> git push origin refs/tags/judged/<tree12>`
# (--check reads the local tag; the UNTAGGED line holds the same command). The tool never pushes. Exit status 1 when
# any line was not recorded/kept.
# Run it as `python3 -I`; it uses the standard library only.
import argparse
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import impeccable_context as ic  # noqa: E402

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


def clean(text, roots, home):
    # The longest root first, so a path under DIR/build is relative to DIR/build, not to DIR. A root counts only
    # where a path starts (not inside a longer path), and as a whole path when no word follows it: a full stop
    # after it ends the sentence, so the root alone becomes "./" before that full stop and "." elsewhere.
    for root in sorted({r.rstrip("/") for r in roots}, key=len, reverse=True):
        at = r"(?<![\w./-])" + re.escape(root)
        text = re.sub(r"(?<=file:)//" + re.escape(root) + "/", "", text)
        text = re.sub(at + "/", "", text)
        text = re.sub(at + r"(?=\.(?![\w-]))", "./", text)
        text = re.sub(at + r"(?![\w-]|\.[\w-])", ".", text)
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


HEX40 = re.compile(r"[0-9a-f]{40}")


def git(repo, *args):
    p = subprocess.run(["git", "-C", repo] + list(args), capture_output=True, text=True)
    return p.stdout.strip() if p.returncode == 0 else None


def resolve(repo, commit):
    """(full commit hash, its tree) when the commit resolves in repo, else (None, None)."""
    full = git(repo, "rev-parse", "--verify", "--quiet", commit + "^{commit}")
    tree = git(repo, "rev-parse", "--verify", "--quiet", commit + "^{tree}") if full else None
    return (full, tree) if full and tree else (None, None)


def repo_name(repo):
    url = git(repo, "remote", "get-url", "origin")
    if url:
        return re.sub(r"\.git$", "", url.rstrip("/").replace(":", "/").split("/")[-1])
    top = git(repo, "rev-parse", "--show-toplevel")
    return os.path.basename((top or repo).rstrip("/"))


def csv(v):
    return [x.strip() for x in v.split(",") if x.strip()]


def parse_state(spec):
    name, sep, rest = spec.partition("=")
    parts = rest.split(",")
    if not sep or not name or not parts[0]:
        raise ValueError("--state %s: not NAME=HOW[,since=D][,last_visit=V]" % spec)
    st = {"how": parts[0]}
    for p in parts[1:]:
        k, sep, v = p.partition("=")
        if k not in ("since", "last_visit") or not sep or not v:
            raise ValueError("--state %s: not NAME=HOW[,since=D][,last_visit=V]" % spec)
        st[k] = v
    return name, st


def base_context(a, judging_dir):
    """The context from judging.yaml and the flags, before it is checked: (ctx, kind or None, flags given)."""
    ctx, kind = {}, None
    if judging_dir:
        try:
            with open(os.path.join(judging_dir, "judging.yaml"), encoding="utf-8") as f:
                data = ic.loads(f.read())
        except (OSError, ValueError) as e:
            raise ValueError("judging.yaml: %s" % e)
        kind = data.pop("kind", None)
        data.pop("brief", None)
        ctx = data
    ctx["schema"] = ic.SCHEMA
    build = ctx.setdefault("build", {})
    subject = ctx.setdefault("subject", {})
    if not isinstance(build, dict) or not isinstance(subject, dict):
        raise ValueError("build and subject must be mappings")
    for flag, target, key in (("tree", build, "tree"), ("commit", build, "commit"), ("fixture", subject, "fixture"),
                              ("fixture_source", subject, "fixture_source"), ("scope", ctx, "scope"),
                              ("impeccable", ctx, "impeccable"), ("note", ctx, "note")):
        if getattr(a, flag) is not None:
            target[key] = getattr(a, flag)
    if a.runs is not None:
        subject["runs"] = csv(a.runs)
    if a.judge_saw is not None:
        ctx["judge_saw"] = csv(a.judge_saw)
    if a.compares_with:
        ctx["compares_with"] = list(a.compares_with)
    if a.state:
        states = subject.get("states")
        if not isinstance(states, dict):
            states = {}
        for spec in a.state:
            name, st = parse_state(spec)
            states[name] = st
        subject["states"] = states
    if not build:
        del ctx["build"]
    if not subject:
        del ctx["subject"]
    return ctx, kind


def finish_context(ctx, repo, kind, wanted_kind, names):
    """Resolve the commit, check the context. Returns (context, tag or None, None) or (None, None, (word, text))."""
    ctx = {k: (dict(v) if isinstance(v, dict) else v) for k, v in ctx.items()}
    if wanted_kind is not None and wanted_kind != kind:
        return None, None, ("BAD CONTEXT", "judging.yaml kind %s is not the report's folder %s" % (wanted_kind, kind))
    build = ctx.get("build", {})
    tag = None
    commit = build.get("commit")
    if commit is not None and commit != "unknown":
        full, tree = resolve(repo, commit)
        if full:
            if build.get("tree") not in (None, tree):
                return None, None, ("BAD CONTEXT", "build.tree is not the tree of commit %s" % commit)
            build["commit"], build["tree"] = full, tree
            tag = (full, tree)
        elif not HEX40.fullmatch(commit):
            return None, None, ("BAD CONTEXT", "build.commit: does not resolve in the repo and is not a full 40-hex hash")
    for rec in ctx.get("compares_with", []) if isinstance(ctx.get("compares_with"), list) else []:
        if not os.path.isfile(os.path.join(repo, ".impeccable", "records", kind, rec)) or os.path.basename(rec) != rec:
            return None, None, ("BAD CONTEXT", "compares_with: %s is not a record in .impeccable/records/%s/" % (rec, kind))
    found = ic.problems(ctx, names)
    bad = [p for p in found if ic.forbidden(p)]
    if bad:
        return None, None, ("REFUSED", "the context " + bad[0])
    if found:
        return None, None, ("BAD CONTEXT", "; ".join(found))
    return ctx, tag, None


def write_pair(files):
    """files: [(path, text)]. Written together or not at all."""
    tmps = []
    try:
        for path, text in files:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            tmp = path + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(text)
            tmps.append((tmp, path))
        for tmp, path in tmps:
            os.replace(tmp, path)
    except OSError:
        for tmp, _ in tmps:
            if os.path.exists(tmp):
                os.unlink(tmp)
        raise


def tag_command(repo, tag):
    t12 = tag[1][:12]
    # The tag is made here first: --check looks at the local refs/tags/judged/<tree12>, which a push of
    # <commit>:refs/tags/... alone leaves out.
    return "git tag judged/%s %s && scripts/as-bot.sh %s git push origin refs/tags/judged/%s" % (
        t12, tag[0], repo_name(repo), t12)


def print_tag(repo, tag):
    print("TAG judged/%s %s: %s" % (tag[1][:12], tag[0], tag_command(repo, tag)))


def write_index(repo, announce):
    """Write the index when it differs; with announce, say so. No records: nothing."""
    text = ic.render_index(os.path.join(repo, ".impeccable", "records"))
    path = os.path.join(repo, ic.INDEX_PATH)
    if not text:
        return
    try:
        with open(path, encoding="utf-8") as f:
            if f.read() == text:
                return
    except OSError:
        pass
    write_pair([(path, text)])
    if announce:
        print("recorded " + ic.INDEX_PATH)


def show(v):
    if v is None:
        return "absent"
    if isinstance(v, list):
        return "[" + ", ".join(v) + "]"
    if isinstance(v, dict):
        return "[" + ", ".join(v) + "]"
    return str(v)


def field_value(ctx, field):
    """The value of a dotted field name from ic.not_comparable, as the sidecar holds it."""
    parts = field.split(".")
    v = ctx
    for i, p in enumerate(parts):
        if v == "unknown":
            return "unknown"
        if not isinstance(v, dict) or p not in v:
            return None
        v = v[p]
    return v


def check_records(repo, names):
    """Check every record's sidecar, the comparisons, the tags and the index. Returns 1 when anything is wrong."""
    records_dir = os.path.join(repo, ".impeccable", "records")
    status = 0
    valid = {}
    items = ic.list_records(records_dir)
    for kind, name in items:
        rel = os.path.join(".impeccable", "records", kind, name)
        record = os.path.join(repo, rel)
        sidecar = ic.context_path(record)
        if not os.path.exists(sidecar):
            print("NO CONTEXT " + rel)
            status = 1
            continue
        try:
            with open(sidecar, encoding="utf-8") as f:
                ctx = ic.loads(f.read())
        except (OSError, ValueError) as e:
            print("BAD CONTEXT %s: %s" % (rel, e))
            status = 1
            continue
        found = ic.problems(ctx, names)
        bad = [p for p in found if ic.forbidden(p)]
        if bad:
            print("REFUSED %s: the context %s" % (rel, bad[0]))
            status = 1
            continue
        for other in ctx.get("compares_with", []) if isinstance(ctx.get("compares_with"), list) else []:
            if os.path.basename(other) != other or not os.path.isfile(os.path.join(records_dir, kind, other)):
                found.append("compares_with: %s is not a record in .impeccable/records/%s/" % (other, kind))
        if found:
            print("BAD CONTEXT %s: %s" % (rel, "; ".join(found)))
            status = 1
            continue
        valid[(kind, name)] = ctx
    for kind, name in items:
        ctx = valid.get((kind, name))
        if ctx is None:
            continue
        rel = os.path.join(".impeccable", "records", kind, name)
        for other in ctx.get("compares_with", []) if isinstance(ctx.get("compares_with"), list) else []:
            if (kind, other) not in valid:
                continue
            octx = valid[(kind, other)]
            for field in ic.not_comparable(kind, ctx, kind, octx):
                if field == "kind":
                    continue
                print("NOT COMPARABLE %s/%s -> %s/%s: %s differ (%s vs %s)" % (
                    kind, name, kind, other, field, show(field_value(ctx, field)), show(field_value(octx, field))))
                status = 1
        build = ctx["build"]
        commit = build.get("commit")
        if commit and commit != "unknown":
            full, tree = resolve(repo, commit)
            if full:
                if tree != build["tree"]:
                    print("TREE MISMATCH %s: build.tree is not the tree of commit %s" % (rel, commit))
                    status = 1
                elif git(repo, "rev-parse", "--verify", "--quiet", "refs/tags/judged/" + tree[:12]) is None:
                    print("UNTAGGED %s: %s" % (rel, tag_command(repo, (full, tree))))
                    status = 1
    if items:
        want = ic.render_index(records_dir)
        try:
            with open(os.path.join(repo, ic.INDEX_PATH), encoding="utf-8") as f:
                have = f.read()
        except OSError:
            have = None
        if have != want:
            print("STALE INDEX " + ic.INDEX_PATH)
            status = 1
    return status


def judging_problem(judging):
    """The line to print when DIR/judging.yaml is missing or does not parse, else None."""
    path = os.path.join(judging, "judging.yaml")
    if not os.path.isfile(path):
        return "MISSING " + path
    try:
        with open(path, encoding="utf-8") as f:
            ic.loads(f.read())
    except (OSError, ValueError) as e:
        return "BAD CONTEXT %s: %s" % (path, e)
    return None


def context_for(a, repo, names):
    target = a.context_for if os.path.isabs(a.context_for) else os.path.join(repo, a.context_for)
    target = os.path.normpath(target)
    rel = os.path.relpath(target, repo)
    base = os.path.basename(target)
    if not base.endswith(".md") or base.endswith(".context.yaml") or base in NOT_REPORTS:
        print("BAD CONTEXT %s: not a record" % rel)
        return 1
    parts = rel.split(os.sep)
    if len(parts) != 4 or parts[:2] != [".impeccable", "records"] or parts[2] not in KINDS or not os.path.isfile(target):
        print("MISSING " + rel + ": not a record under .impeccable/records/")
        return 1
    sidecar = ic.context_path(target)
    if os.path.exists(sidecar):
        print("kept " + ic.context_path(rel))
        return 0
    try:
        if not any_context(a):
            print("NO CONTEXT " + rel)
            return 1
        ctx, kind = base_context(a, a.judging)
    except ValueError as e:
        print("BAD CONTEXT %s: %s" % (rel, e))
        return 1
    ctx, tag, err = finish_context(ctx, repo, parts[2], kind, names)
    if err:
        print("%s %s: %s" % (err[0], rel, err[1]))
        return 1
    write_pair([(sidecar, ic.dumps(ctx))])
    print("recorded " + ic.context_path(rel))
    if tag:
        print_tag(repo, tag)
    write_index(repo, False)
    return 0


FLAGS = ("tree", "commit", "fixture", "fixture_source", "runs", "state", "scope", "impeccable", "judge_saw",
         "compares_with", "note")


def any_context(a):
    return bool(a.judging) or any(getattr(a, f) not in (None, []) for f in FLAGS)


def main():
    ap = argparse.ArgumentParser(description="Keep Impeccable's critique and audit reports as records.")
    ap.add_argument("repo", nargs="?", default=".")
    ap.add_argument("--from", dest="src")
    ap.add_argument("--from-root")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--tree")
    ap.add_argument("--commit")
    ap.add_argument("--fixture")
    ap.add_argument("--fixture-source")
    ap.add_argument("--runs")
    ap.add_argument("--state", action="append")
    ap.add_argument("--scope")
    ap.add_argument("--impeccable")
    ap.add_argument("--judge-saw")
    ap.add_argument("--compares-with", action="append")
    ap.add_argument("--note")
    ap.add_argument("--report")
    ap.add_argument("--judging")
    ap.add_argument("--context-for")
    ap.add_argument("--index", action="store_true")
    a = ap.parse_args()
    repo = os.path.abspath(a.repo)
    names = operator_names()
    if a.check and a.index:
        ap.error("--check and --index cannot be used together")
    if a.index:
        write_index(repo, True)
        return 0
    if a.context_for:
        return context_for(a, repo, names)
    if a.judging:
        a.judging = os.path.abspath(a.judging)
        bad = judging_problem(a.judging)
        if bad:
            print(bad)
            return 1
    src = os.path.abspath(a.src) if a.src else (os.path.join(a.judging, "build") if a.judging else repo)
    roots = [a.from_root or src] + ([a.judging] if a.judging else [])
    roots += [os.path.realpath(r) for r in roots]
    # With --judging, what a clean record may no longer hold: the folder, by its given or its real path, and a
    # scratchpad path.
    stale = [a.judging, os.path.realpath(a.judging), "/tmp/claude-"] if a.judging else []
    home = os.path.expanduser("~")
    status = 0
    recorded = False
    found = list(reports(src))
    if a.report:
        if not any(n == a.report for _, n, _ in found):
            print("MISSING " + a.report)
            return 1
    new = [r for r in found if not os.path.exists(os.path.join(repo, ".impeccable", "records", r[0], r[1]))]
    only_new = [r for r in new if not a.report or r[1] == a.report]
    shared = bool(a.judging) or len(only_new) <= 1
    given = any_context(a)
    base, base_kind, base_err = None, None, None
    if given and not a.check:
        try:
            base, base_kind = base_context(a, a.judging)
        except ValueError as e:
            base_err = str(e)
    for kind, name, path in found:
        rel_record = os.path.join(".impeccable", "records", kind, name)
        record = os.path.join(repo, rel_record)
        rel_report = os.path.join(".impeccable", kind, name)
        if os.path.exists(record):
            if not a.check:
                print("kept " + rel_record)
            continue
        if not a.check and os.path.exists(ic.context_path(record)) and (not a.report or name == a.report):
            print("kept " + ic.context_path(rel_record))
            print("BAD CONTEXT %s: a sidecar exists without its record" % rel_record)
            status = 1
            continue
        if a.check:
            print("MISSING " + rel_report)
            status = 1
            continue
        if a.report and name != a.report:
            continue
        if not given:
            print("NO CONTEXT " + rel_report)
            status = 1
            continue
        if not shared:
            print("NO CONTEXT %s: more than one new report: name one with --report" % rel_report)
            status = 1
            continue
        if base_err:
            print("BAD CONTEXT %s: %s" % (rel_report, base_err))
            status = 1
            continue
        ctx, tag, err = finish_context(base, repo, kind, base_kind, names)
        if err:
            print("%s %s: %s" % (err[0], rel_report, err[1]))
            status = 1
            continue
        with open(path, encoding="utf-8") as f:
            text = clean(f.read(), roots, home)
        if names and names_operator(text, names):
            print("REFUSED " + rel_report + ": the record would name the operator")
            status = 1
            continue
        if any(x in text for x in stale):
            print("REFUSED " + rel_report + ": the record would name the judging folder")
            status = 1
            continue
        write_pair([(record, text), (ic.context_path(record), ic.dumps(ctx))])
        print("recorded " + rel_record)
        recorded = True
        if tag:
            print_tag(repo, tag)
    if a.check:
        status = check_records(repo, names) or status
    elif recorded:
        write_index(repo, False)
    return status


if __name__ == "__main__":
    sys.exit(main())
