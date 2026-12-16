#!/usr/bin/env bash
# Make a clean folder in which an Impeccable judge reviews a build blind (standards/urd/impeccable.md, "The judging
# folder and the brief").
#   impeccable-judging.sh --odin CHECKOUT --tree TREE-ISH --kind critique|audit --fixture ID/V --state NAME[,NAME]
#                         --scope ID/V [--since NAME=DURATION] [--fixture-from REF] [--out DIR]
#                         [--impeccable-unknown]
# The folder (DIR, by default a new `mktemp -d` under $TMPDIR; a given DIR must not exist yet, and neither may sit
# in a git work tree, so the folder is outside every project folder):
#   build/              `git archive` of TREE-ISH from CHECKOUT, without any .impeccable/ folder except the top one's
#                       design.json and critique/ignore.md (what Impeccable reads); the records and every other report
#                       are left out. A tree that holds a symlink is refused (odin's holds none; a link could lead
#                       the judge out of the folder)
#   bin/ygg             built from build/ (go build -trimpath ./cmd/ygg)
#   bin/impeccable-fixture, fixtures/
#                       the generator, built from --fixture-from (default origin/main), and that commit's
#                       testdata/impeccable/ (fixtures/, scopes/, states.yaml), exported the same way; so the
#                       generator's fixtures dir is fixtures/fixtures:
#                       bin/impeccable-fixture generate fixtures/fixtures <id>/<version> --state NAME ...
#   brief.md            standards/urd/impeccable-brief.md filled in, without its front matter (the version is in
#                       judging.yaml) or its meta comment; each state's URL, origin and localStorage value are left
#                       as {{url:<state>}}, {{origin:<state>}} and {{visit:<state>}} for serve.sh
#   brief.template.md   the same text, kept for serve.sh, which writes brief.md again from it with only those filled
#   serve.sh            run from build/ as ../serve.sh when judging starts, and left running while the judge
#                       works: generates each state's fixture into fixture/<state>/ ("now" is then), holds
#                       stalled-2h's run, serves each state with bin/ygg graph on ports 8901 upward (--port N for
#                       another first port; a port in use is refused), writes brief.md with the URLs, origins and
#                       visits, and stops every server and hold on Ctrl-C. One serve.sh at a time serves the folder.
#                       The fixture and the states, with their since, are written into it from what judging.yaml
#                       says; its own header says the rest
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
# $CLAUDE_CONFIG_DIR/skills/impeccable, else $HOME/.claude*/skills/impeccable (when those disagree, none counts). A
# skill that does not answer within $IMPECCABLE_VERSION_TIMEOUT seconds (default 10; `timeout` bounds it when on PATH)
# does not count. When no skill answers the version is `unknown`, and the script refuses unless --impeccable-unknown
# is given: a record made from such a folder says `impeccable: unknown` and is not comparable with any other. No file
# in the folder names the skill's path, the checkout or the folder.
# brief.md and judging.yaml are refused when they would hold a session id, claude.ai, a scratchpad path, a
# Claude-Session trailer or the operator's name (as impeccable-record.py finds it).
# It prints the folder and the next steps. Exit status 1 when anything is refused or fails, and then the folder it
# made is removed; 2 on a usage error. It needs git, tar, go and python3 (run as python3 -I).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE="$HERE/../standards/urd/impeccable-brief.md"

usage() {
  echo "usage: impeccable-judging.sh --odin CHECKOUT --tree TREE-ISH --kind critique|audit --fixture ID/V" \
    "--state NAME[,NAME] --scope ID/V [--since NAME=DURATION] [--fixture-from REF] [--out DIR]" \
    "[--impeccable-unknown]" >&2
  exit 2
}
die() { echo "impeccable-judging: $*" >&2; exit 1; }

odin="" tree="" kind="" fixture="" states="" scope="" from="origin/main" out="" sinces="" allow_unknown=""
while [ $# -gt 0 ]; do
  case "$1" in
    --impeccable-unknown)
      allow_unknown=yes
      shift
      ;;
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
[ -n "$tree_hash" ] \
  || die "--tree '$tree': not a commit or a tree (a build is a committed tree; the working tree is never judged)"
build_ref="${commit:-$tree_hash}"

case "$from" in -*) die "--fixture-from $from: not a commit" ;; esac
source_commit="$(git -C "$odin" rev-parse --verify --quiet "$from^{commit}" 2>/dev/null)" \
  || die "--fixture-from $from: not a commit"
fixture_yaml="$(git -C "$odin" show "$source_commit:testdata/impeccable/fixtures/$fixture/fixture.yaml" 2>/dev/null)" \
  || die "--fixture $fixture: no testdata/impeccable/fixtures/$fixture/fixture.yaml at $from"
scope_text="$(git -C "$odin" show "$source_commit:testdata/impeccable/scopes/$scope.md" 2>/dev/null)" \
  || die "--scope $scope: no testdata/impeccable/scopes/$scope.md at $from"

# ---------------------------------------------------------------- the Impeccable version
probe_timeout="${IMPECCABLE_VERSION_TIMEOUT:-10}"
[[ "$probe_timeout" =~ ^[1-9][0-9]*$ ]] || die "IMPECCABLE_VERSION_TIMEOUT $probe_timeout: not a number of seconds"
answer() { # answer <skill dir>: the version its script reports within the timeout, or nothing
  local v f rc=0
  [ -x "$1/scripts/impeccable" ] || return 0
  # The answer goes to a file, not a pipe, so that a child the script leaves behind cannot hold the probe open.
  f="$(mktemp)"
  if command -v timeout >/dev/null; then
    timeout -k 2 "$probe_timeout" "$1/scripts/impeccable" --version </dev/null >"$f" 2>/dev/null || rc=$?
  else
    "$1/scripts/impeccable" --version </dev/null >"$f" 2>/dev/null || rc=$?
  fi
  v="$(head -n 1 "$f")"
  rm -f -- "$f"
  [ "$rc" = 0 ] || return 0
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
if [ "$impeccable" = unknown ] && [ -z "$allow_unknown" ]; then
  die "the Impeccable version is unknown (no skill answered \`scripts/impeccable --version\` within" \
    "${probe_timeout} s, or the skills in the home folder disagree): set IMPECCABLE_SKILL to the skill's folder, or" \
    "give --impeccable-unknown to go on; a record made from such a folder says impeccable: unknown and is not" \
    "comparable with any other"
fi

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
# It prints, for serve.sh, each state and its since (empty for none), a line each, in serving order.
plan="$(J_OUT="$out" J_TEMPLATE="$TEMPLATE" J_KIND="$kind" J_TREE="$tree_hash" J_COMMIT="$commit" J_FIXTURE="$fixture" \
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
    "states": "\n".join(
        "- `%s` at {{url:%s}}: from the origin {{origin:%s}} set `%s` to `{{visit:%s}}`" % (n, n, n, key, n)
        for n in names
    ),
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
for n in names:
    print("%s %s" % (n, states[n].get("since", "")))
PY
)"

# serve.sh: the fixture and the states, from the step above, then the fixed body.
serve_states=() serve_sinces=()
while read -r n s; do
  serve_states+=("$n")
  serve_sinces+=("$s")
done <<<"$plan"
q_states="$(printf ' %q' "${serve_states[@]}")"
q_sinces="$(printf ' %q' "${serve_sinces[@]}")"
{
  cat <<'SERVE_HEAD'
#!/usr/bin/env bash
# serve.sh, written into a judging folder by ouroboric's scripts/impeccable-judging.sh (standards/urd/impeccable.md,
# "The judging folder and the brief"). Run it from build/ as ../serve.sh, before the judge's session starts, and leave
# it running until the judge's report is written.
#   serve.sh [--port N]
# One serve.sh at a time serves the folder: it takes the lock .serving/ (holding its pid) first, and refuses while
# another live serve.sh holds it; a lock whose pid has ended is taken over. The lock goes when serve.sh exits. Then it
# writes brief.md again from brief.template.md, so that until every server is up the brief holds placeholders, not
# the URLs of an earlier start.
# "Now" is when serving starts. For each state, in the order below:
#   1. bin/impeccable-fixture generate writes the state's fixture into fixture/<state>/, with the state's since from
#      judging.yaml. The fixture/<state>/ an earlier serve.sh made is removed first; nothing else in fixture/ is
#      touched, and serve.sh refuses a fixture/ or fixture/<state> that is a symlink.
#   2. For a state whose run is running (stalled-2h), bin/impeccable-fixture hold keeps the run's lock, so the page
#      reads the run as running, as it would with a ygg at work on it.
#   3. bin/ygg graph serves the fixture on port N + the state's place in the order (N is 8901 by default), with the
#      command line the generator printed.
# Each server's output is in fixture/<state>/ygg.log, each hold's in fixture/<state>/hold.log. Every port is checked
# before anything is removed or generated: a port in use is refused (exit 1), as another serve.sh may be serving this
# folder; stop it, or give --port. When every server is up, serve.sh writes brief.md from brief.template.md with
# each state's URL (its key is new at each start), origin (http://127.0.0.1:<port>/, where the judge sets the value)
# and visit (from fixture/<state>/visit.json), prints them per state and serves until Ctrl-C (SIGINT) or SIGTERM.
# Then it stops every server and hold it started, and exits 0. Exit 1
# when anything fails or a server or hold stops by itself (it stops the rest first), 2 on a usage error. It needs
# bash and python3 (run as python3 -I), and no Go.
set -euo pipefail
SERVE_HEAD
  echo "# What impeccable-judging.sh wrote: the fixture, and its states in serving order, each with its since from"
  echo "# judging.yaml (empty for the state's own)."
  printf 'FIXTURE=%q\n' "$fixture"
  printf 'STATES=(%s)\n' "${q_states# }"
  printf 'SINCES=(%s)\n' "${q_sinces# }"
  cat <<'SERVE_BODY'
# The states whose run is running, so a hold keeps its lock. The name is fixed here: stalled-2h is the only such state
# in odin's testdata/impeccable/states.yaml today, and a later fixture that adds one adds its name there and here.
HOLD=(stalled-2h)
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  echo "usage: serve.sh [--port N]" >&2
  exit 2
}
die() {
  echo "serve.sh: $*" >&2
  exit 1
}
port=8901
while [ $# -gt 0 ]; do
  case "$1" in
    --port)
      [ $# -ge 2 ] || usage
      port="$2"
      shift 2
      ;;
    *) usage ;;
  esac
done
[[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] && [ $((port + ${#STATES[@]} - 1)) -le 65535 ] || usage

# Every server and hold this serve.sh started; stop() ends them, on a signal, a failure or any exit.
pids=()
stop() {
  local p i
  [ ${#pids[@]} -gt 0 ] || return 0
  for p in "${pids[@]}"; do kill -TERM "$p" 2>/dev/null || true; done
  for i in $(seq 50); do
    [ -n "$(jobs -rp)" ] || break
    sleep 0.1
  done
  for p in $(jobs -rp); do kill -KILL "$p" 2>/dev/null || true; done
  wait 2>/dev/null || true
  pids=()
}
# The lock: one serve.sh per folder, as a second one would remove the fixture the first serves.
lock="$DIR/.serving" locked=""
finish() {
  stop
  if [ -n "$locked" ]; then
    rm -rf -- "$lock"
    locked=""
  fi
}
trap finish EXIT
trap 'finish; exit 0' INT TERM
take_lock() {
  mkdir -- "$lock" 2>/dev/null || return 1
  locked=yes
  echo "$$" >"$lock/pid"
}
if ! take_lock; then
  other="$(cat "$lock/pid" 2>/dev/null || true)"
  if [[ "$other" =~ ^[0-9]+$ ]] && ! kill -0 "$other" 2>/dev/null; then
    # the serve.sh that took it has ended
    rm -rf -- "$lock"
    take_lock || die "another serve.sh took the lock .serving/ meanwhile"
  else
    die "this folder is served already (serve.sh pid ${other:-unknown}, in .serving/pid): stop that one with" \
      "Ctrl-C first; if no serve.sh runs, remove the folder .serving/"
  fi
fi

# brief.md: placeholders until every server is up.
cp -- "$DIR/brief.template.md" "$DIR/.brief.md.new"
mv -f -- "$DIR/.brief.md.new" "$DIR/brief.md"

# started <pid> <log> <pattern>: waits up to 30 s until the log holds a line that matches, while the process runs.
started() {
  local i
  for i in $(seq 300); do
    grep -q -- "$3" "$2" 2>/dev/null && return 0
    kill -0 "$1" 2>/dev/null || return 1
    sleep 0.1
  done
  return 1
}
held() {
  local h
  for h in "${HOLD[@]}"; do [ "$h" != "$1" ] || return 0; done
  return 1
}

for i in "${!STATES[@]}"; do
  if (exec 3<>"/dev/tcp/127.0.0.1/$((port + i))") 2>/dev/null; then
    die "port $((port + i)) is in use (for ${STATES[$i]}): stop what serves on it, perhaps an earlier serve.sh" \
      "of this folder, or give --port N"
  fi
done

fx="$DIR/fixture"
[ ! -L "$fx" ] || die "fixture is a symlink; serve.sh writes only into a fixture/ folder of its own"
mkdir -p -- "$fx"
urls=() runs=() origins=()
for i in "${!STATES[@]}"; do
  s="${STATES[$i]}" p=$((port + i)) o="$fx/${STATES[$i]}"
  [ ! -L "$o" ] || die "fixture/$s is a symlink; move it away"
  # the fixture an earlier serve.sh made for this state
  if [ -e "$o" ]; then
    rm -rf -- "$o"
  fi
  args=(--state "$s" --port "$p" --out "$o")
  [ -z "${SINCES[$i]}" ] || args+=(--since "${SINCES[$i]}")
  line="$("$DIR/bin/impeccable-fixture" generate "$DIR/fixtures/fixtures" "$FIXTURE" "${args[@]}")" \
    || die "the generator failed for $s"
  # The line is the ygg graph command; its run id is the one word serve.sh does not know.
  pre="ygg graph --port $p --project $o/proj --run "
  post=" --config $o/factory.yaml"
  run="${line#"$pre"}"
  run="${run%"$post"}"
  [ "$line" = "$pre$run$post" ] && [[ "$run" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] \
    || die "the generator printed a command serve.sh does not know, for $s: $line"
  if held "$s"; then
    "$DIR/bin/impeccable-fixture" hold "$o/proj/.factory/runs/$run" >"$o/hold.log" 2>&1 &
    pids+=("$!")
    started "$!" "$o/hold.log" '^holding ' || die "the hold of $s's run did not start: $(cat "$o/hold.log")"
  fi
  "$DIR/bin/ygg" graph --port "$p" --project "$o/proj" --run "$run" --config "$o/factory.yaml" >"$o/ygg.log" 2>&1 &
  pids+=("$!")
  started "$!" "$o/ygg.log" "^  http://127\.0\.0\.1:$p/" || die "ygg graph did not start for $s: $(cat "$o/ygg.log")"
  urls+=("$(sed -n "s#^  \(http://127\.0\.0\.1:$p/.*\)\$#\1#p" "$o/ygg.log" | head -n 1)")
  runs+=("$run")
  origins+=("http://127.0.0.1:$p/")
done

# brief.md again, from the kept template: each state's URL, origin and visit. It prints each visit, a line each.
visits="$(python3 -I - "$DIR" "${#STATES[@]}" "${STATES[@]}" "${runs[@]}" "${urls[@]}" "${origins[@]}" <<'PY'
import json
import os
import re
import sys


def die(msg):
    print("serve.sh: " + msg, file=sys.stderr)
    sys.exit(1)


d, n = sys.argv[1], int(sys.argv[2])
rest = sys.argv[3:]
states, runs, urls, origins = rest[:n], rest[n:2 * n], rest[2 * n:3 * n], rest[3 * n:]
text = open(os.path.join(d, "brief.template.md"), encoding="utf-8").read()
values = {}
for state, run, url, origin in zip(states, runs, urls, origins):
    with open(os.path.join(d, "fixture", state, "visit.json"), encoding="utf-8") as f:
        visit = json.load(f)
    key = "ygg-graph-seen:" + run
    if visit.get("key") != key or not isinstance(visit.get("value"), dict):
        die("fixture/%s/visit.json is not the visit of run %s" % (state, run))
    for name in ("url:" + state, "origin:" + state, "visit:" + state):
        if "{{%s}}" % name not in text:
            die("brief.template.md has no {{%s}}" % name)
    if key not in text:
        die("brief.template.md does not name the key %s" % key)
    values["url:" + state] = url
    values["origin:" + state] = origin
    values["visit:" + state] = json.dumps(visit["value"], separators=(",", ":"))
brief = re.sub(r"\{\{([^}]*)\}\}", lambda m: values.get(m.group(1), m.group(0)), text)
left = sorted(set(re.findall(r"\{\{[^}]*\}\}", brief)))
if left:
    die("brief.template.md holds placeholders no state fills: " + ", ".join(left))
tmp = os.path.join(d, ".brief.md.new")
with open(tmp, "w", encoding="utf-8") as f:
    f.write(brief)
os.replace(tmp, os.path.join(d, "brief.md"))
for state in states:
    print(values["visit:" + state])
PY
)"
mapfile -t visits <<<"$visits"

echo "Serving $FIXTURE, generated now. Per state: the URL, the origin to set the value from, and the value:"
for i in "${!STATES[@]}"; do
  echo "  ${STATES[$i]}"
  echo "    URL:    ${urls[$i]}"
  echo "    origin: ${origins[$i]} (set the value there, in the tab that loads the URL)"
  echo "    set:    ygg-graph-seen:${runs[$i]} = ${visits[$i]}"
done
echo "brief.md holds these. Leave this running while the judge works."
echo "Press Ctrl-C only after the report is written: it stops every server and hold."
# Serve until a signal; a server or hold that stops by itself stops the rest.
while :; do
  for pid in "${pids[@]}"; do
    kill -0 "$pid" 2>/dev/null \
      || die "a server or hold stopped by itself; the rest are stopped (see fixture/*/ygg.log and hold.log)"
  done
  sleep 0.2
done
SERVE_BODY
} >"$out/serve.sh"
chmod +x "$out/serve.sh"

# build/: the stated tree, every .impeccable/ left out but for what Impeccable reads at the top. A symlink is refused:
# odin's tree holds none, and a link could lead the judge out of the folder or into an .impeccable/ history.
NO_IMPECCABLE=(':(exclude).impeccable' ':(exclude,glob)**/.impeccable/**')
mkdir -- "$out/build" "$out/bin" "$out/fixtures"
git -C "$odin" archive --format=tar "$build_ref" -- . "${NO_IMPECCABLE[@]}" | tar -x -C "$out/build"
for p in .impeccable/design.json .impeccable/critique/ignore.md; do
  if git -C "$odin" cat-file -e "$build_ref:$p" 2>/dev/null; then
    git -C "$odin" archive --format=tar "$build_ref" -- "$p" | tar -x -C "$out/build"
  fi
done
links="$(cd "$out" && find build -type l | tr '\n' ' ')"
[ -z "$links" ] || die "--tree $tree: the build holds a symlink (${links% }); a link could lead the judge out of the" \
  "folder, so a build with one is refused"
(cd "$out/build" && GOWORK=off go build -trimpath -buildvcs=false -o "$out/bin/ygg" ./cmd/ygg)

# bin/impeccable-fixture and fixtures/: from --fixture-from, never from the build; no .impeccable/ either.
src="$out/.fixture-source"
mkdir -- "$src"
git -C "$odin" archive --format=tar "$source_commit" -- . "${NO_IMPECCABLE[@]}" | tar -x -C "$src"
(cd "$src" && GOWORK=off go build -trimpath -buildvcs=false -o "$out/bin/impeccable-fixture" ./cmd/impeccable-fixture)
rm -rf -- "$src"
git -C "$odin" archive --format=tar "$source_commit:testdata/impeccable" | tar -x -C "$out/fixtures"
links="$(cd "$out" && find fixtures -type l | tr '\n' ' ')"
[ -z "$links" ] || die "--fixture-from $from: testdata/impeccable holds a symlink (${links% }); refused"

printf 'The judging folder for a %s of tree %s is ready: %q\n' "$kind" "$tree_hash" "$out"
echo "  fixture $fixture (generator at $source_commit), states $states, scope $scope, impeccable $impeccable"
[ "$impeccable" != unknown ] \
  || echo "  impeccable is unknown (--impeccable-unknown): a record made from this folder is not comparable"
echo "Next, in a terminal:"
printf '  cd %q\n' "$out/build"
echo "  ../serve.sh"
echo "Leave it running. In a second terminal:"
printf '  cd %q\n' "$out/build"
echo "then start a fresh session, tell it to read ../brief.md and follow it."
echo "Press Ctrl-C in the first terminal only after the report is written."
echo "The judging folder the brief speaks of is build/'s parent."
