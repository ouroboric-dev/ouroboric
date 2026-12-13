#!/usr/bin/env bash
# Make a clean folder in which an Impeccable judge reviews a build blind (standards/urd/impeccable.md, "The judging
# folder and the brief").
#   impeccable-judging.sh --odin CHECKOUT --tree TREE-ISH --kind critique|audit --fixture ID/V --state NAME[,NAME]
#                         --scope ID/V [--since NAME=DURATION] [--fixture-from REF] [--out DIR]
# The folder (DIR, by default a new `mktemp -d` under $TMPDIR; a given DIR must not exist yet, and neither may sit
# in a git work tree, so the folder is outside every project folder):
#   build/              `git archive` of TREE-ISH from CHECKOUT, without .impeccable/ except design.json and
#                       critique/ignore.md (what Impeccable reads); the records and every other report are left out
#   bin/ygg             built from build/ (go build -trimpath ./cmd/ygg)
#   bin/impeccable-fixture, fixtures/
#                       the generator, built from --fixture-from (default origin/main), and that commit's
#                       testdata/impeccable/ (fixtures/, scopes/, states.yaml), exported the same way; so the
#                       generator's fixtures dir is fixtures/fixtures:
#                       bin/impeccable-fixture generate fixtures/fixtures <id>/<version> --state NAME ...
#   brief.md            standards/urd/impeccable-brief.md filled in, without its front matter (the version is in
#                       judging.yaml) or its meta comment; each state's URL and localStorage value are left as
#                       {{url:<state>}} and {{visit:<state>}} for serve.sh
#   brief.template.md   the same text, kept for serve.sh, which writes brief.md again from it with only those filled
#   judging.yaml        what the sidecar will say (impeccable-record.py --judging DIR reads it): kind, brief (the
#                       template's version), schema, build.tree and build.commit (full hashes; no commit when
#                       TREE-ISH is a tree), subject.fixture, subject.fixture_source (--fixture-from's full commit),
#                       subject.runs (the fixture's run), subject.states (how: generated, with the fixture's since
#                       and last_visit; --since NAME=DURATION overrides one, repeatable), scope, impeccable,
#                       judge_saw: [none]
# TREE-ISH must resolve in CHECKOUT to a commit or a tree: the working tree, the index and anything else is refused
# ("not a commit or a tree"). The fixture's states are named with --state (comma-separated or repeated, in serving
# order); each must be one of the fixture's. The scope is testdata/impeccable/scopes/ID/V.md at --fixture-from.
# `impeccable` is the version that the Impeccable skill's own script reports (<skill>/scripts/impeccable --version):
# the skill is $IMPECCABLE_SKILL when set, else the checkout's .claude/skills/impeccable, else
# $CLAUDE_CONFIG_DIR/skills/impeccable, else $HOME/.claude*/skills/impeccable (when those disagree, none counts). When
# no skill answers it is `unknown`. No file in the folder names the skill's path, the checkout or the folder.
# brief.md and judging.yaml are refused when they would hold a session id, claude.ai, a scratchpad path, a
# Claude-Session trailer or the operator's name (as impeccable-record.py finds it).
# It prints the folder and the next steps. Exit status 1 when anything is refused or fails, and then the folder it
# made is removed; 2 on a usage error. It needs git, tar, go and python3 (run as python3 -I).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE="$HERE/../standards/urd/impeccable-brief.md"

usage() {
  echo "usage: impeccable-judging.sh --odin CHECKOUT --tree TREE-ISH --kind critique|audit --fixture ID/V" \
    "--state NAME[,NAME] --scope ID/V [--since NAME=DURATION] [--fixture-from REF] [--out DIR]" >&2
  exit 2
}
die() { echo "impeccable-judging: $*" >&2; exit 1; }

odin="" tree="" kind="" fixture="" states="" scope="" from="origin/main" out="" sinces=""
while [ $# -gt 0 ]; do
  case "$1" in
    --odin | --tree | --kind | --fixture | --state | --scope | --since | --fixture-from | --out)
      [ $# -ge 2 ] || usage
      case "$1" in
        --odin) odin="$2" ;;
        --tree) tree="$2" ;;
        --kind) kind="$2" ;;
        --fixture) fixture="$2" ;;
        --state) states="${states:+$states,}$2" ;;
        --scope) scope="$2" ;;
        --since) sinces="${sinces:+$sinces$'\n'}$2" ;;
        --fixture-from) from="$2" ;;
        --out) out="$2" ;;
      esac
      shift 2
      ;;
    *) usage ;;
  esac
done
[ -n "$odin" ] && [ -n "$kind" ] && [ -n "$fixture" ] && [ -n "$states" ] && [ -n "$scope" ] || usage

# ---------------------------------------------------------------- what is judged
case "$kind" in critique | audit) ;; *) die "--kind $kind: not critique or audit" ;; esac
NAME_RE='^[A-Za-z0-9][A-Za-z0-9_-]*/[0-9]+$'
[[ "$fixture" =~ $NAME_RE ]] || die "--fixture $fixture: not <id>/<version>"
[[ "$scope" =~ $NAME_RE ]] || die "--scope $scope: not <id>/<version>"
git -C "$odin" rev-parse --git-dir >/dev/null 2>&1 || die "--odin $odin: not a git checkout"
command -v go >/dev/null || die "go is not on PATH"

# A commit gives its tree; a tree stands alone. Nothing else is a build.
commit="" tree_hash=""
case "$tree" in
  "" | -*) ;;
  *)
    if commit="$(git -C "$odin" rev-parse --verify --quiet "$tree^{commit}" 2>/dev/null)"; then
      tree_hash="$(git -C "$odin" rev-parse --verify --quiet "$commit^{tree}")"
    else
      commit=""
      tree_hash="$(git -C "$odin" rev-parse --verify --quiet "$tree^{tree}" 2>/dev/null)" || tree_hash=""
    fi
    ;;
esac
[ -n "$tree_hash" ] || die "--tree '$tree': not a commit or a tree (a build is a committed tree; the working tree is never judged)"
build_ref="${commit:-$tree_hash}"

case "$from" in -*) die "--fixture-from $from: not a commit" ;; esac
source_commit="$(git -C "$odin" rev-parse --verify --quiet "$from^{commit}" 2>/dev/null)" || die "--fixture-from $from: not a commit"
fixture_yaml="$(git -C "$odin" show "$source_commit:testdata/impeccable/fixtures/$fixture/fixture.yaml" 2>/dev/null)" \
  || die "--fixture $fixture: no testdata/impeccable/fixtures/$fixture/fixture.yaml at $from"
scope_text="$(git -C "$odin" show "$source_commit:testdata/impeccable/scopes/$scope.md" 2>/dev/null)" \
  || die "--scope $scope: no testdata/impeccable/scopes/$scope.md at $from"

# ---------------------------------------------------------------- the Impeccable version
answer() { # answer <skill dir>: the version its script reports, or nothing
  local v
  [ -x "$1/scripts/impeccable" ] || return 0
  v="$("$1/scripts/impeccable" --version </dev/null 2>/dev/null)" || return 0
  v="${v%%$'\n'*}"
  v="${v//[[:space:]]/}"
  if [[ "$v" =~ ^[0-9]+(\.[0-9]+)+([.+-][A-Za-z0-9.]+)*$ ]]; then echo "$v"; fi
}
impeccable_version() {
  local d v seen=""
  if [ -n "${IMPECCABLE_SKILL:-}" ]; then
    v="$(answer "$IMPECCABLE_SKILL")"
    echo "${v:-unknown}"
    return
  fi
  for d in "$odin/.claude/skills/impeccable" ${CLAUDE_CONFIG_DIR:+"$CLAUDE_CONFIG_DIR/skills/impeccable"}; do
    v="$(answer "$d")"
    if [ -n "$v" ]; then echo "$v"; return; fi
  done
  for d in "$HOME"/.claude*/skills/impeccable; do
    v="$(answer "$d")"
    [ -n "$v" ] || continue
    if [ -n "$seen" ] && [ "$v" != "$seen" ]; then
      echo "impeccable-judging: the Impeccable skills in the home folder disagree ($seen, $v): set IMPECCABLE_SKILL" >&2
      echo unknown
      return
    fi
    seen="$v"
  done
  echo "${seen:-unknown}"
}
impeccable="$(impeccable_version)"

# ---------------------------------------------------------------- the folder
in_work_tree() { [ "$(git -C "$1" rev-parse --is-inside-work-tree 2>/dev/null)" = true ]; }
made=""
cleanup() {
  local rc=$?
  if [ "$rc" != 0 ] && [ -n "$made" ]; then rm -rf -- "$made"; fi
  exit "$rc"
}
trap cleanup EXIT
if [ -n "$out" ]; then
  { [ -e "$out" ] || [ -L "$out" ]; } && die "--out $out: exists already; give a new folder"
  parent="$(dirname -- "$out")"
  [ -d "$parent" ] || die "--out $out: its parent folder does not exist"
  in_work_tree "$parent" && die "--out $out: inside a git work tree; the folder must be outside every project folder"
  out="$(cd "$parent" && pwd)/$(basename -- "$out")"
  mkdir -- "$out"
else
  parent="${TMPDIR:-/tmp}"
  in_work_tree "$parent" && die "TMPDIR $parent: inside a git work tree; give --out outside every project folder"
  out="$(mktemp -d "$parent/impeccable-judging.XXXXXX")"
fi
made="$out"

# brief.md, brief.template.md and judging.yaml first: they refuse a state, a duration or forbidden text before any
# build starts.
J_OUT="$out" J_TEMPLATE="$TEMPLATE" J_KIND="$kind" J_TREE="$tree_hash" J_COMMIT="$commit" J_FIXTURE="$fixture" \
  J_SOURCE="$source_commit" J_STATES="$states" J_SINCES="$sinces" J_SCOPE="$scope" J_IMPECCABLE="$impeccable" \
  J_FIXTURE_YAML="$fixture_yaml" J_SCOPE_TEXT="$scope_text" python3 -I - "$HERE" <<'PY'
import os
import re
import sys

sys.path.insert(0, sys.argv[1])
import impeccable_context as ic  # noqa: E402

E = os.environ
DURATION = re.compile(r"(?:[0-9]+(?:ms|d|h|m|s))+")
PLACEHOLDERS = ("kind", "scope", "build", "states", "fixture")


def die(msg):
    print("impeccable-judging: " + msg, file=sys.stderr)
    sys.exit(1)


def operator_names():  # as impeccable-record.py finds them
    given = E.get("CHECK_REPOS_OPERATOR")
    if given is not None:
        return [n for n in given.split() if n]
    names = [E.get("USER") or "", os.path.basename(os.path.expanduser("~").rstrip("/"))]
    return sorted({n for n in names if n})


def fixture_info(text):
    """The run and each state's since and last_visit, from fixture.yaml's top-level run: and states:."""
    run, states, section, cur = None, {}, None, None
    for line in text.splitlines():
        m = re.match(r"( *)([A-Za-z0-9_-]+):\s*(.*?)\s*$", line)
        if not m:
            continue
        indent, key, value = len(m.group(1)), m.group(2), m.group(3).strip('"')
        if indent == 0:
            section, cur = key, None
            if key == "run":
                run = value
        elif section == "states" and indent == 2:
            cur = states.setdefault(key, {})
        elif section == "states" and indent == 4 and cur is not None and key in ("since", "last_visit") and value:
            cur[key] = value
    return run, states


run, known = fixture_info(E["J_FIXTURE_YAML"])
if not run:
    die("--fixture %s: fixture.yaml names no run" % E["J_FIXTURE"])
names = [n.strip() for n in E["J_STATES"].split(",") if n.strip()]
for n in names:
    if n not in known:
        die("--state %s: not a state of %s (%s)" % (n, E["J_FIXTURE"], ", ".join(known)))
if len(set(names)) != len(names):
    die("--state %s: a state is named twice" % E["J_STATES"])
states = {}
for n in names:
    st = {"how": "generated"}
    st.update(known[n])
    states[n] = st
for spec in [s for s in E["J_SINCES"].split("\n") if s]:
    n, sep, d = spec.partition("=")
    if not sep or n not in states:
        die("--since %s: not NAME=DURATION for a state given with --state" % spec)
    if not DURATION.fullmatch(d):
        die("--since %s: %s is not a duration such as 1d15h or 2h" % (spec, d))
    states[n]["since"] = d

template = open(E["J_TEMPLATE"], encoding="utf-8").read()
front = re.match(r"---\n((?:.*\n)*?)---\n+", template)
version = re.search(r"(?m)^version: *(\S+) *$", front.group(1)) if front else None
if not version or not ic.PLAIN.fullmatch(version.group(1)):
    die("the brief template has no version in its front matter")
# The front matter and the meta comment speak to this script, not to the judge.
body = re.sub(r"<!--.*?-->\n+", "", template[front.end():], flags=re.S)
unknown = sorted(set(re.findall(r"\{\{([^}]*)\}\}", body)) - set(PLACEHOLDERS))
if unknown:
    die("the brief template holds placeholders this script does not fill: " + ", ".join(unknown))

tree, commit = E["J_TREE"], E["J_COMMIT"]
key = "ygg-graph-seen:" + run
values = {
    "kind": E["J_KIND"],
    "scope": E["J_SCOPE_TEXT"].rstrip("\n"),
    "build": "tree `%s`" % tree + (", commit `%s`" % commit if commit else ""),
    "fixture": "`%s`, written by the generator from odin commit `%s`" % (E["J_FIXTURE"], E["J_SOURCE"]),
    "states": "\n".join("- `%s` at {{url:%s}}: set `%s` to `{{visit:%s}}`" % (n, n, key, n) for n in names),
}
brief = re.sub(r"\{\{(%s)\}\}" % "|".join(PLACEHOLDERS), lambda m: values[m.group(1)], body)

build = {"tree": tree}
if commit:
    build["commit"] = commit
ctx = {
    "schema": ic.SCHEMA,
    "build": build,
    "subject": {"fixture": E["J_FIXTURE"], "fixture_source": E["J_SOURCE"], "runs": [run], "states": states},
    "scope": E["J_SCOPE"],
    "impeccable": E["J_IMPECCABLE"],
    "judge_saw": ["none"],
}
ops = operator_names()
bad = ic.problems(ctx, ops)
if bad:
    die("judging.yaml: " + "; ".join(bad))
# The brief is held to the sidecar's rules on forbidden content.
bad = [p for p in ic.problems({"schema": ic.SCHEMA, "build": {"tree": tree}, "note": brief}, ops) if ic.forbidden(p)]
if bad:
    die("brief.md: " + "; ".join(p.replace("holds", "would hold").replace("names", "would name") for p in bad))

out = E["J_OUT"]
for name in ("brief.md", "brief.template.md"):
    with open(os.path.join(out, name), "w", encoding="utf-8") as f:
        f.write(brief)
with open(os.path.join(out, "judging.yaml"), "w", encoding="utf-8") as f:
    f.write("kind: %s\nbrief: %s\n" % (E["J_KIND"], version.group(1)) + ic.dumps(ctx))
PY

# build/: the stated tree, .impeccable/ left out but for what Impeccable reads.
mkdir -- "$out/build" "$out/bin" "$out/fixtures"
git -C "$odin" archive --format=tar "$build_ref" -- . ':(exclude).impeccable' | tar -x -C "$out/build"
for p in .impeccable/design.json .impeccable/critique/ignore.md; do
  if git -C "$odin" cat-file -e "$build_ref:$p" 2>/dev/null; then
    git -C "$odin" archive --format=tar "$build_ref" -- "$p" | tar -x -C "$out/build"
  fi
done
(cd "$out/build" && GOWORK=off go build -trimpath -buildvcs=false -o "$out/bin/ygg" ./cmd/ygg)

# bin/impeccable-fixture and fixtures/: from --fixture-from, never from the build.
src="$out/.fixture-source"
mkdir -- "$src"
git -C "$odin" archive --format=tar "$source_commit" | tar -x -C "$src"
(cd "$src" && GOWORK=off go build -trimpath -buildvcs=false -o "$out/bin/impeccable-fixture" ./cmd/impeccable-fixture)
rm -rf -- "$src"
git -C "$odin" archive --format=tar "$source_commit:testdata/impeccable" | tar -x -C "$out/fixtures"

echo "The judging folder for a $kind of tree $tree_hash is ready: $out"
echo "  fixture $fixture (generator at $source_commit), states $states, scope $scope, impeccable $impeccable"
[ "$impeccable" != unknown ] || echo "  impeccable is unknown: set IMPECCABLE_SKILL to the skill's folder and make the folder again"
echo "Next:"
echo "  cd $out/build"
echo "  ../serve.sh"
echo "  Then start a fresh session in that folder and give it ../brief.md."
