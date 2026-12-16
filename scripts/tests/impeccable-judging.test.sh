#!/usr/bin/env bash
# Tests for impeccable-judging.sh.   scripts/tests/impeccable-judging.test.sh
# Offline: a fake `go` on PATH writes a stub binary, and a small git repo stands in for the odin checkout. Its first
# commit is a "before" build with no fixture; its second, origin/main, adds the generator and testdata/impeccable/.
# The operator is "alice" (CHECK_REPOS_OPERATOR), whose home is $T/home/alice; a fake Impeccable skill reports 4.13.8.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the texts hold literal backticks
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../impeccable-judging.sh"
REC="$HERE/../impeccable-record.py"
TEMPLATE="$HERE/../../standards/urd/impeccable-brief.md"
T="$(mktemp -d)"
# finish: stop every serve.sh this test started, and every fake server and hold still in $T/pids (each fake writes
# its pid there; a case empties it once its processes are gone), then remove the test's folder.
SERVE_PID=""
finish() {
  local p
  [ -z "$SERVE_PID" ] || kill -TERM "$SERVE_PID" 2>/dev/null
  if [ -f "$T/pids" ]; then
    while read -r p; do kill -TERM "$p" 2>/dev/null; done <"$T/pids"
  fi
  [ -z "$LISTENER_PID" ] || kill -TERM "$LISTENER_PID" 2>/dev/null
  rm -rf -- "$T"
}
LISTENER_PID=""
trap finish EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
RUN=20261211-020655-265c40

# The fake go: `go build [flags] -o OUT ./cmd/X` in a folder that holds cmd/X writes a stub OUT. Without -trimpath
# the stub holds the folder it was built in, as a real binary would.
mkdir -p "$T/fakebin" "$T/skill/scripts" "$T/home/alice"
cat >"$T/fakebin/go" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "$1" = build ] || { echo "fake go: only build" >&2; exit 2; }
shift
out="" trim=no pkg=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -trimpath) trim=yes; shift ;;
    -*) shift ;;
    *) pkg="$1"; shift ;;
  esac
done
[ -n "$out" ] && [ -d "$pkg" ] || { echo "fake go: no $pkg here" >&2; exit 1; }
# no folder a build is made in may hold an .impeccable history (records, reports)
if [ -n "$(find . -path '*/.impeccable/records*' -print -quit)" ]; then echo "fake go: .impeccable history here" >&2; exit 1; fi
{ printf '#!/bin/sh\necho %s\n' "${pkg##*/}"; [ "$trim" = yes ] || printf '# built in %s\n' "$PWD"; } >"$out"
chmod +x "$out"
EOF
chmod +x "$T/fakebin/go"
printf '#!/bin/sh\n[ "$1" = --version ] && echo 4.13.8\n' >"$T/skill/scripts/impeccable"
chmod +x "$T/skill/scripts/impeccable"

# odin <dir>: the stand-in checkout; sets C1 (the before build), TR1 (its tree) and C2 (origin/main). The working
# tree is dirty: a changed page and an untracked file, which no build may hold.
odin() {
  local o="$1"
  mkdir -p "$o/cmd/ygg" "$o/.impeccable/critique" "$o/.impeccable/records/critique" "$o/page/.impeccable/records"
  git -C "$o" init -q && git -C "$o" config user.name test && git -C "$o" config user.email test@example.invalid
  printf 'package main\n' >"$o/cmd/ygg/main.go"
  printf 'committed page\n' >"$o/page/page.html"
  printf '{"colors": []}\n' >"$o/.impeccable/design.json"
  printf '# Ignored findings\n' >"$o/.impeccable/critique/ignore.md"
  printf -- '---\ntotal_score: 24\n---\n# An earlier critique\n' >"$o/.impeccable/records/critique/old.md"
  printf '# index\n' >"$o/.impeccable/records/README.md"
  printf -- '---\ntotal_score: 20\n---\n# A nested critique\n' >"$o/page/.impeccable/records/nested.md"
  git -C "$o" add -A && git -C "$o" -c commit.gpgsign=false commit -q -m before
  C1="$(git -C "$o" rev-parse HEAD)" && TR1="$(git -C "$o" rev-parse 'HEAD^{tree}')"
  local f="$o/testdata/impeccable"
  mkdir -p "$o/cmd/impeccable-fixture" "$f/fixtures/x/1" "$f/scopes/s"
  printf 'package main\n' >"$o/cmd/impeccable-fixture/main.go"
  printf 'waiting: "The run waits."\nstalled-2h: "The run stalls."\n' >"$f/states.yaml"
  cat >"$f/fixtures/x/1/fixture.yaml" <<EOT
id: x
version: 1
run: $RUN
description: A test run, waiting at a gate
states:
  waiting:
    since: 1d15h
    last_visit: at-plan-gate
    adds: ""
  stalled-2h:
    since: 2h
    last_visit: at-plan-gate
    adds: stalled-2h.jsonl
last_visits:
  at-plan-gate: 1m13s755ms
golden:
  waiting: e04c3fc192834e91bf81d3b5e8b3c26c13076cf07b1790b1a8dc21a46f414387
EOT
  printf 'The test page, in run mode (the returning operator).\n\nLook at the gate.\n' >"$f/scopes/s/1.md"
  git -C "$o" add -A && git -C "$o" -c commit.gpgsign=false commit -q -m fixture
  C2="$(git -C "$o" rev-parse HEAD)"
  git -C "$o" update-ref refs/remotes/origin/main "$C2"
  printf 'dirty page\n' >"$o/page/page.html"
  printf 'untracked\n' >"$o/untracked.txt"
}
O="$T/home/alice/work/odin"
odin "$O"

run() {
  PATH="$T/fakebin:$PATH" HOME="$T/home/alice" CHECK_REPOS_OPERATOR=alice IMPECCABLE_SKILL="${SKILL-$T/skill}" \
    TMPDIR="$T" bash "$S" "$@"
}
# judge <out> [extra args]: the usual folder, from the before build.
judge() {
  local out="$1"; shift
  run --odin "$O" --tree "$C1" --kind critique --fixture x/1 --state waiting,stalled-2h --scope s/1 --out "$out" "$@"
}
# field <judging.yaml> <python expression over d, the parsed file>: prints the value.
field() {
  python3 -I - "$HERE/.." "$1" "$2" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import impeccable_context as ic
d = ic.loads(open(sys.argv[2], encoding="utf-8").read())
print(eval(sys.argv[3]))
PY
}

c_folder() {
  local d="$T/folder" out; out="$(judge "$d")" || { echo "$out"; return 1; }
  [ -d "$d/build" ] && [ -x "$d/bin/ygg" ] && [ -x "$d/bin/impeccable-fixture" ] \
    && [ -f "$d/fixtures/fixtures/x/1/fixture.yaml" ] && [ -f "$d/fixtures/scopes/s/1.md" ] \
    && [ -f "$d/fixtures/states.yaml" ] && [ -f "$d/brief.md" ] && [ -f "$d/judging.yaml" ] || return 1
  # the build is the stated commit: no records, no nested .impeccable, no dirty page, no untracked file, no fixture
  # from main
  [ ! -e "$d/build/.impeccable/records" ] && [ -f "$d/build/.impeccable/design.json" ] \
    && [ -f "$d/build/.impeccable/critique/ignore.md" ] && [ "$(cat "$d/build/page/page.html")" = "committed page" ] \
    && [ ! -e "$d/build/page/.impeccable" ] \
    && [ ! -e "$d/build/untracked.txt" ] && [ ! -e "$d/build/testdata" ] || return 1
  [ "$(cat "$d/bin/ygg")" = "$(printf '#!/bin/sh\necho ygg')" ] || return 1
  # nothing else in the folder but the six parts and the kept template; serve.sh is executable
  [ "$(cd "$d" && find . -mindepth 1 -maxdepth 1 | LC_ALL=C sort | tr '\n' ' ')" \
    = "./bin ./brief.md ./brief.template.md ./build ./fixtures ./judging.yaml ./serve.sh " ] && [ -x "$d/serve.sh" ] \
    || return 1
  # the brief: filled, without the template's front matter or meta comment, the URLs and visits left for serve.sh;
  # the session starts in build/, and the folder the judge keeps to is its parent
  local b="$d/brief.md"
  [ "$(head -n 1 "$b")" = '# Brief for an Impeccable critique' ] && ! grep -q '^---$' "$b" && ! grep -q '^version:' "$b" \
    && ! grep -q '<!--' "$b" && ! grep -q 'this template' "$b" \
    && grep -qF 'Your session starts in `build/`' "$b" && grep -qF 'Read nothing outside the judging folder' "$b" \
    && grep -qF 'in `build/.impeccable/critique/`' "$b" && grep -qF 'Name no absolute path' "$b" && grep -qF 'Write it nowhere else' "$b" \
    && ! grep -qF 'this folder' "$b" \
    && grep -qx 'The test page, in run mode (the returning operator).' "$b" && grep -qx 'Look at the gate.' "$b" \
    && grep -qF "$C1" "$b" && grep -qF "$TR1" "$b" && grep -qF 'x/1' "$b" && grep -qF "$C2" "$b" \
    && grep -qF '{{url:waiting}}' "$b" && grep -qF '{{url:stalled-2h}}' "$b" && grep -qF '{{origin:waiting}}' "$b" \
    && grep -qF "ygg-graph-seen:$RUN" "$b" && grep -qF '{{visit:stalled-2h}}' "$b" || return 1
  [ "$(grep -o '{{[^}]*}}' "$b" | grep -cv '^{{\(url\|origin\|visit\):')" = 0 ] || return 1
  # how to set the value: from the state's origin, in the tab that loads the URL, before every load; Impeccable's
  # own skill files are the one thing outside the folder the judge may read
  if ! { tr '\n' ' ' <"$b" | grep -qF 'which answers 404), set the value there, then load the URL in that tab.' \
      && tr '\n' ' ' <"$b" | grep -qF 'Set it again before every load, in every tab: the page rewrites it when' \
      && grep -qF "Impeccable's own skill files" "$b"; }; then
    cat "$b"
    return 1
  fi
  [ "$(grep -n 'waiting' "$b" | head -1 | cut -d: -f1)" -lt "$(grep -n 'stalled-2h' "$b" | head -1 | cut -d: -f1)" ] \
    || return 1
  # the kept template is the same brief, for serve.sh to fill the URLs and visits
  cmp -s "$d/brief.template.md" "$b" || return 1
  # the next steps
  if ! { printf '%s\n' "$out" | grep -qxF "  cd $d/build" && printf '%s\n' "$out" | grep -qF '../serve.sh' \
      && [ "$(printf '%s\n' "$out" | grep -cxF "  cd $d/build")" = 2 ] \
      && printf '%s\n' "$out" | grep -qF 'Leave it running. In a second terminal:' \
      && printf '%s\n' "$out" | grep -qF 'start a fresh session, tell it to read ../brief.md and follow it.' \
      && printf '%s\n' "$out" | grep -qF 'Press Ctrl-C in the first terminal only after the report is written.' \
      && ! printf '%s\n' "$out" | grep -qF 'until Ctrl-C'; }; then
    echo "$out"
    return 1
  fi
  # serve.sh holds the fixture and the states, in order, with judging.yaml's since
  grep -qxF 'FIXTURE=x/1' "$d/serve.sh" && grep -qxF 'STATES=(waiting stalled-2h)' "$d/serve.sh" \
    && grep -qxF 'SINCES=(1d15h 2h)' "$d/serve.sh"
}
c_judging_yaml() {
  local d="$T/jy"; judge "$d" --since stalled-2h=3h >/dev/null || return 1
  local y="$d/judging.yaml"
  [ "$(field "$y" 'ic.problems({k: v for k, v in d.items() if k not in ("kind", "brief")}, ["alice"])')" = "[]" ] \
    || { cat "$y"; return 1; }
  local v; v="$(sed -n 's/^version: //p' "$TEMPLATE")"
  [ -n "$v" ] && [ "$(field "$y" 'd["kind"], d["brief"]')" = "('critique', '$v')" ] \
    && [ "$(field "$y" 'd["build"]')" = "{'tree': '$TR1', 'commit': '$C1'}" ] \
    && [ "$(field "$y" 'd["subject"]["fixture"], d["subject"]["fixture_source"], d["subject"]["runs"]')" \
      = "('x/1', '$C2', ['$RUN'])" ] \
    && [ "$(field "$y" 'd["subject"]["states"]')" = "{'waiting': {'how': 'generated', 'since': '1d15h', 'last_visit': 'at-plan-gate'}, 'stalled-2h': {'how': 'generated', 'since': '3h', 'last_visit': 'at-plan-gate'}}" ] \
    && [ "$(field "$y" 'd["scope"], d["impeccable"], d["judge_saw"]')" = "('s/1', '4.13.8', ['none'])" ] \
    || { cat "$y"; return 1; }
  # a tree gives no commit; --fixture-from names the generator's commit; no skill answers: impeccable unknown, which
  # is refused unless --impeccable-unknown says to go on
  local d2="$T/jy2"
  SKILL="$T/no-skill" refused "$d2" run --odin "$O" --tree "$TR1" --kind audit --fixture x/1 --state waiting \
    --scope s/1 --fixture-from "$C2" --out "$d2" || return 1
  if ! { grep -qF -- '--impeccable-unknown' "$T/refused.out" && grep -qF 'not comparable' "$T/refused.out"; }; then
    cat "$T/refused.out"
    return 1
  fi
  SKILL="$T/no-skill" run --odin "$O" --tree "$TR1" --kind audit --fixture x/1 --state waiting --scope s/1 \
    --fixture-from "$C2" --out "$d2" --impeccable-unknown >"$T/jy2.out" || return 1
  grep -qF 'not comparable' "$T/jy2.out" || { cat "$T/jy2.out"; return 1; }
  [ "$(field "$d2/judging.yaml" 'd["build"], d["kind"], d["impeccable"], d["subject"]["fixture_source"]')" \
    = "({'tree': '$TR1'}, 'audit', 'unknown', '$C2')" ] || { cat "$d2/judging.yaml"; return 1; }
  # the record tool reads the folder
  local r="$T/jy-repo"; mkdir -p "$r" "$d/build/.impeccable/critique"
  printf -- '---\ntotal_score: 30\ntarget_path: %s/build/page/page.html\n---\n# Critique\n\nJudged in %s.\n' "$d" "$d" \
    >"$d/build/.impeccable/critique/new.md"
  local rec; rec="$(CHECK_REPOS_OPERATOR=alice python3 -I "$REC" --judging "$d" "$r")" || { echo "$rec"; return 1; }
  [ "$rec" = "recorded .impeccable/records/critique/new.md" ] \
    && grep -q '^target_path: page/page.html$' "$r/.impeccable/records/critique/new.md" \
    && grep -qx 'Judged in ./.' "$r/.impeccable/records/critique/new.md" \
    && ! grep -qF "$d" "$r/.impeccable/records/critique/new.md"
}
# refused <dir> <command...>: the command fails and leaves no <dir>; its output goes to $T/refused.out.
refused() {
  local d="$1"; shift
  if "$@" >"$T/refused.out" 2>&1; then echo "accepted: $*"; return 1; fi
  if [ -e "$d" ]; then echo "made $d: $(cat "$T/refused.out")"; return 1; fi
}
c_no_dirty() {
  # a tree-ish that is not a commit or a tree is refused, and no folder is made
  local x d="$T/dirty"
  for x in "HEAD:cmd/ygg/main.go" "WORKTREE" "nope" "-n" ""; do
    refused "$d" run --odin "$O" --tree "$x" --kind critique --fixture x/1 --state waiting --scope s/1 --out "$d" \
      || return 1
    grep -q 'not a commit or a tree' "$T/refused.out" || { echo "tree '$x': $(cat "$T/refused.out")"; return 1; }
  done
}
c_refuses() {
  # an unknown state, fixture, scope or kind, a bad --since, an --out that exists or sits in a project folder
  local d="$T/refused"
  refused "$d" judge "$d" --state nope || return 1
  grep -q 'nope' "$T/refused.out" || return 1
  refused "$d" run --odin "$O" --tree "$C1" --kind critique --fixture y/1 --state waiting --scope s/1 --out "$d" \
    || return 1
  refused "$d" run --odin "$O" --tree "$C1" --kind critique --fixture x/1 --state waiting --scope s/2 --out "$d" \
    || return 1
  refused "$d" judge "$d" --since waiting=soon || return 1
  refused "$d" judge "$d" --since done=1h || return 1
  refused "$d" run --odin "$O" --tree "$C1" --kind review --fixture x/1 --state waiting --scope s/1 --out "$d" \
    || return 1
  refused "$O/judging" judge "$O/judging" || return 1
  mkdir -p "$d"; printf 'mine\n' >"$d/keep"
  if judge "$d" >/dev/null 2>&1; then return 1; fi
  [ "$(cat "$d/keep")" = mine ] && [ ! -e "$d/build" ]
}
c_default_out() {
  # without --out, a new folder under TMPDIR
  local out; out="$(run --odin "$O" --tree "$C1" --kind critique --fixture x/1 --state waiting --scope s/1)" \
    || { echo "$out"; return 1; }
  local d; d="$(printf '%s\n' "$out" | sed -n 's#^  cd \(.*\)/build$#\1#p' | head -n 1)"
  [ -n "$d" ] && [ "${d#"$T"/}" != "$d" ] && [ -f "$d/judging.yaml" ]
}
c_clean() {
  # The checkout sits in alice's home and the folder under a scratchpad-like TMPDIR; nothing in the folder names
  # either, a session id or claude.ai.
  local d="$T/tmp/claude-1000/0a1b2c3d-1111-2222-3333-444455556666/scratchpad/out"; mkdir -p "${d%/out}"
  judge "$d" >/dev/null || return 1
  ! grep -rIqi 'alice' "$d" && ! grep -rIqF '/tmp/claude-' "$d" && ! grep -rIqF "$T" "$d" \
    && ! grep -rIqE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' "$d" \
    && ! grep -rIqF 'claude.ai' "$d" && ! grep -rqF 'built in' "$d/bin"
}
c_probe_timeout() {
  # a skill whose version probe hangs counts as no answer, within the timeout
  local d="$T/slow" start
  mkdir -p "$T/slow-skill/scripts"
  printf '#!/bin/sh\nexec sleep 30\n' >"$T/slow-skill/scripts/impeccable"
  chmod +x "$T/slow-skill/scripts/impeccable"
  start=$SECONDS
  IMPECCABLE_VERSION_TIMEOUT=1 SKILL="$T/slow-skill" refused "$d" judge "$d" || return 1
  if ! { [ $((SECONDS - start)) -lt 8 ] && grep -qF -- '--impeccable-unknown' "$T/refused.out"; }; then
    echo "$((SECONDS - start)) s: $(cat "$T/refused.out")"
    return 1
  fi
}
c_symlink() {
  # a build tree that holds a symlink is refused, and no folder is made: a link could lead the judge out of it
  local d="$T/linked" blob tree
  blob="$(printf '../..' | git -C "$O" hash-object -w --stdin)" || return 1
  GIT_INDEX_FILE="$T/link.index" git -C "$O" read-tree "$C1" || return 1
  GIT_INDEX_FILE="$T/link.index" git -C "$O" update-index --add --cacheinfo "120000,$blob,page/up" || return 1
  tree="$(GIT_INDEX_FILE="$T/link.index" git -C "$O" write-tree)" || return 1
  refused "$d" run --odin "$O" --tree "$tree" --kind critique --fixture x/1 --state waiting --scope s/1 --out "$d" \
    || return 1
  if ! { grep -q 'symlink' "$T/refused.out" && grep -qF 'page/up' "$T/refused.out"; }; then
    cat "$T/refused.out"
    return 1
  fi
}
c_quoted() {
  # the paths it prints are shell-quoted, so a folder with a space can be pasted
  local d="$T/with space/out" out; mkdir -p "$T/with space"
  out="$(judge "$d")" || { echo "$out"; return 1; }
  printf '%s\n' "$out" | grep -qxF "$(printf '  cd %q' "$d/build")" \
    && printf '%s\n' "$out" | grep -qF "ready: $(printf '%q' "$d")"
}

# ---------------------------------------------------------------- serve.sh
# The fake generator: `generate DIR ID/V --state S [--since D] --port N --out OUT` refuses an OUT that holds anything,
# as the real one does, writes OUT/proj/.factory/runs/<run>, OUT/factory.yaml and OUT/visit.json (its ms differs at
# each call), adds the call to $FAKE_CALLS and prints the ygg graph command. `hold RUNDIR` adds its pid to $FAKE_PIDS
# and the call to $FAKE_CALLS, prints "holding RUNDIR" and sleeps until it is signalled.
cat >"$T/fake-fixture" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  generate)
    dir="$2" name="$3"
    shift 3
    state="" since="" port="" out=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --state) state="$2" ;;
        --since) since="$2" ;;
        --port) port="$2" ;;
        --out) out="$2" ;;
        *) echo "fake generate: $1?" >&2; exit 2 ;;
      esac
      shift 2
    done
    [ -f "$dir/$name/fixture.yaml" ] || { echo "fake generate: no fixture $name in $dir" >&2; exit 1; }
    if [ -e "$out" ] && [ -n "$(ls -A "$out")" ]; then echo "fake generate: $out is not empty" >&2; exit 1; fi
    echo "generate $name $state since=$since port=$port" >>"$FAKE_CALLS"
    mkdir -p "$out/proj/.factory/runs/@RUN@"
    : >"$out/factory.yaml"
    printf '{\n  "key": "ygg-graph-seen:@RUN@",\n  "value": {\n    "ms": %s,\n    "state": "%s"\n  }\n}\n' \
      "$((RANDOM * 32768 + RANDOM))" "$state" >"$out/visit.json"
    abs="$(cd "$out" && pwd)"
    echo "ygg graph --port $port --project $abs/proj --run @RUN@ --config $abs/factory.yaml"
    ;;
  hold)
    [ -d "$2" ] || { echo "fake hold: no $2" >&2; exit 1; }
    echo $$ >>"$FAKE_PIDS"
    echo "hold $$ $2" >>"$FAKE_CALLS"
    echo "holding $2"
    exec sleep 300
    ;;
  *) exit 2 ;;
esac
EOF
# The fake ygg: `graph --port N --project P --run R --config C` prints the address with a new random key, as the real
# one does at each start, adds its pid and the call to $FAKE_PIDS and $FAKE_CALLS, and sleeps until it is signalled.
# It serves nothing.
cat >"$T/fake-ygg" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "$1" = graph ] || exit 2
shift
port="" run=""
while [ $# -gt 0 ]; do
  case "$1" in
    --port) port="$2" ;;
    --run) run="$2" ;;
    --project | --config) [ -e "$2" ] || { echo "ygg: no $2" >&2; exit 1; } ;;
    *) exit 2 ;;
  esac
  shift 2
done
url="http://127.0.0.1:$port/g/$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')/#run=$run"
echo $$ >>"$FAKE_PIDS"
echo "ygg $$ $url" >>"$FAKE_CALLS"
printf 'The graph editor at:\n\n  %s\n\nThe address holds a key: give it to nobody.\nStop this with Ctrl-C.\n' "$url"
exec sleep 300
EOF
# served <dir> [args]: the usual judging folder at <dir>, with the fakes in its bin/.
served() {
  local d="$1"; shift
  judge "$d" "$@" >/dev/null || return 1
  sed "s/@RUN@/$RUN/g" "$T/fake-fixture" >"$d/bin/impeccable-fixture"
  cp "$T/fake-ygg" "$d/bin/ygg"
  chmod +x "$d/bin/impeccable-fixture" "$d/bin/ygg"
}
# serve <dir> [args]: starts ../serve.sh from <dir>/build, as the operator does, in the background with job control
# on, so that SIGINT reaches it as it does from a terminal. Waits up to 10 s until it says it serves; fails when it
# stops first.
serve() {
  local d="$1"; shift
  : >"$T/calls"
  set -m
  (cd "$d/build" && FAKE_CALLS="$T/calls" FAKE_PIDS="$T/pids" exec ../serve.sh "$@") >"$d/serve.out" 2>&1 &
  SERVE_PID=$!
  set +m
  for _ in $(seq 100); do
    grep -q 'Press Ctrl-C only after the report is written' "$d/serve.out" && return 0
    running "$SERVE_PID" || { cat "$d/serve.out"; stopped TERM; return 1; }
    sleep 0.1
  done
  cat "$d/serve.out"
  stopped TERM
  return 1
}
running() { jobs -rp | grep -qx "$1"; }
# stopped <signal>: sends it to serve.sh, waits up to 5 s until serve.sh exits, and returns its exit status.
stopped() {
  local rc
  kill "-$1" "$SERVE_PID" 2>/dev/null
  for _ in $(seq 50); do running "$SERVE_PID" || break; sleep 0.1; done
  if running "$SERVE_PID"; then echo "serve.sh still runs 5 s after SIG$1"; return 1; fi
  wait "$SERVE_PID"
  rc=$?
  SERVE_PID=""
  return "$rc"
}
# gone <pid>...: each process ends within 5 s.
gone() {
  local p
  for p in "$@"; do
    for _ in $(seq 50); do kill -0 "$p" 2>/dev/null || break; sleep 0.1; done
    if kill -0 "$p" 2>/dev/null; then echo "process $p still runs"; return 1; fi
  done
}
# free_port: a port N such that N and N + 1 are both free now (two states are served on N upward).
free_port() {
  python3 -I -c 'import socket
for _ in range(50):
    a, b = socket.socket(), socket.socket()
    a.bind(("127.0.0.1", 0))
    p = a.getsockname()[1]
    try:
        b.bind(("127.0.0.1", p + 1))
    except OSError:
        continue
    finally:
        a.close()
        b.close()
    print(p)
    break'
}
# reaped: every fake server and hold in $T/pids has ended (within 5 s each); then $T/pids is emptied, so that no
# later signal reaches a pid the system gave to another process.
reaped() {
  # shellcheck disable=SC2046  # one pid a word
  gone $(cat "$T/pids" 2>/dev/null) && : >"$T/pids"
}
# visit <visit.json>: its value, as the brief writes it.
visit() {
  python3 -I -c 'import json, sys; print(json.dumps(json.load(open(sys.argv[1]))["value"], separators=(",", ":")))' "$1"
}

c_serve_brief() {
  local d="$T/serve-brief" p q; served "$d" --since stalled-2h=3h || return 1
  cp "$d/brief.template.md" "$T/template.before"
  # the first port is 8901 unless --port says another; here a free one, so a real serve.sh may run meanwhile
  grep -qx 'port=8901' "$d/serve.sh" || return 1
  p="$(free_port)" q=$((p + 1))
  serve "$d" --port "$p" || return 1
  local o w1 w2 v1 v2; o="$(cat "$d/serve.out")"
  stopped TERM || { echo "serve.sh did not exit 0"; return 1; }
  reaped || return 1
  # each state generated in order, with judging.yaml's since, and served on --port upward
  [ "$(grep '^generate' "$T/calls")" = "generate x/1 waiting since=1d15h port=$p
generate x/1 stalled-2h since=3h port=$q" ] || { cat "$T/calls"; return 1; }
  local u1 u2
  u1="$(grep '^ygg' "$T/calls" | sed -n '1s/^ygg [0-9]* //p')" && u2="$(grep '^ygg' "$T/calls" | sed -n '2s/^ygg [0-9]* //p')"
  [ "${u1#"http://127.0.0.1:$p/g/"}" != "$u1" ] && [ "${u2#"http://127.0.0.1:$q/g/"}" != "$u2" ] || return 1
  # the brief: each state's URL, origin, key and visit, nothing left to fill; the kept template unchanged
  local b="$d/brief.md" k="ygg-graph-seen:$RUN"
  v1="$(visit "$d/fixture/waiting/visit.json")" v2="$(visit "$d/fixture/stalled-2h/visit.json")"
  w1="- \`waiting\` at $u1: from the origin http://127.0.0.1:$p/ set \`$k\` to \`$v1\`"
  w2="- \`stalled-2h\` at $u2: from the origin http://127.0.0.1:$q/ set \`$k\` to \`$v2\`"
  if ! { grep -qxF -e "$w1" "$b" && grep -qxF -e "$w2" "$b" \
    && ! grep -qF '{{' "$b" && cmp -s "$d/brief.template.md" "$T/template.before"; }; then
    cat "$b"
    return 1
  fi
  # what it prints: per state, the URL, the origin to set the value from, and the key and value
  local where="(set the value there, in the tab that loads the URL)"
  if ! { printf '%s\n' "$o" | grep -qxF "  waiting" && printf '%s\n' "$o" | grep -qxF "    URL:    $u1" \
    && printf '%s\n' "$o" | grep -qxF "    origin: http://127.0.0.1:$p/ $where" \
    && printf '%s\n' "$o" | grep -qxF "    set:    $k = $v1" \
    && printf '%s\n' "$o" | grep -qxF "    URL:    $u2" \
    && printf '%s\n' "$o" | grep -qxF "    set:    $k = $v2"; }; then
    echo "$o"
    return 1
  fi
  # the written serve.sh is clean shell
  if command -v shellcheck >/dev/null; then shellcheck "$d/serve.sh" || return 1; fi
}
c_serve_twice() {
  # run twice: the brief holds only the second run's URLs and visits; only the states' folders are made again
  local d="$T/serve-twice" p first second u; served "$d" || return 1
  p="$(free_port)"
  serve "$d" --port "$p" || return 1
  stopped TERM && reaped || return 1
  first="$(grep '^ygg' "$T/calls" | cut -d' ' -f3)"
  mkdir -p "$d/fixture/other"; printf 'mine\n' >"$d/fixture/other/keep"
  serve "$d" --port "$p" || return 1
  stopped TERM && reaped || return 1
  second="$(grep '^ygg' "$T/calls" | cut -d' ' -f3)"
  [ "$(printf '%s\n' "$first" | wc -l)" = 2 ] && [ "$(printf '%s\n' "$second" | wc -l)" = 2 ] || return 1
  for u in $first; do ! grep -qF "$u" "$d/brief.md" || return 1; done
  for u in $second; do grep -qF "$u" "$d/brief.md" || return 1; done
  [ "$(cat "$d/fixture/other/keep")" = mine ] && grep -qF "$(visit "$d/fixture/waiting/visit.json")" "$d/brief.md" \
    && grep -qF "$(visit "$d/fixture/stalled-2h/visit.json")" "$d/brief.md"
}
c_serve_hold() {
  # stalled-2h's run is held, before its server starts; SIGINT stops every hold and server
  local d="$T/serve-hold" p pids q ok=yes; served "$d" || return 1
  p="$(free_port)"
  serve "$d" --port "$p" || return 1
  [ "$(grep -v '^generate' "$T/calls" | cut -d' ' -f1 | tr '\n' ' ')" = "ygg hold ygg " ] \
    && [ "$(grep '^hold' "$T/calls" | cut -d' ' -f3-)" = "$d/fixture/stalled-2h/proj/.factory/runs/$RUN" ] \
    || { cat "$T/calls"; ok=no; }
  pids="$(grep '^\(hold\|ygg\) ' "$T/calls" | cut -d' ' -f2)"
  for q in $pids; do kill -0 "$q" 2>/dev/null || { echo "process $q is not running"; ok=no; }; done
  stopped INT || { echo "serve.sh did not exit 0 on SIGINT"; return 1; }
  [ "$ok" = yes ] || return 1
  # shellcheck disable=SC2086  # one pid a word
  gone $pids && reaped
}
c_serve_port() {
  # a port in use is refused before anything is generated
  local d="$T/serve-port" p rc=0; served "$d" || return 1
  python3 -I -c 'import socket, time
s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(8)
print(s.getsockname()[1], flush=True); time.sleep(60)' >"$T/listener" &
  LISTENER_PID=$!
  for _ in $(seq 50); do [ -s "$T/listener" ] && break; sleep 0.1; done
  p="$(cat "$T/listener")"
  : >"$T/calls"
  (cd "$d/build" && FAKE_CALLS="$T/calls" FAKE_PIDS="$T/pids" timeout 10 ../serve.sh --port "$p") >"$d/serve.out" 2>&1 \
    || rc=$?
  kill -TERM "$LISTENER_PID" 2>/dev/null
  wait "$LISTENER_PID" 2>/dev/null
  LISTENER_PID=""
  [ "$rc" = 1 ] && grep -qF "port $p is in use" "$d/serve.out" && [ ! -s "$T/calls" ] && [ ! -e "$d/fixture" ] \
    || { echo "exit $rc"; cat "$d/serve.out"; return 1; }
}
c_serve_lock() {
  # a second serve.sh of the folder, on other ports, is refused and touches nothing; a lock whose serve.sh is gone
  # is taken over; the lock goes when serve.sh stops
  local d="$T/serve-lock" p q rc=0 before brief; served "$d" || return 1
  p="$(free_port)"
  serve "$d" --port "$p" || return 1
  before="$(cat "$d/fixture/waiting/visit.json")" brief="$(cat "$d/brief.md")"
  q="$(free_port)"
  (cd "$d/build" && FAKE_CALLS="$T/calls2" FAKE_PIDS="$T/pids" timeout 10 ../serve.sh --port "$q") \
    >"$d/serve2.out" 2>&1 || rc=$?
  local ok=yes
  if ! { [ "$rc" = 1 ] && grep -qF 'served already' "$d/serve2.out" && [ ! -e "$T/calls2" ] \
    && [ "$(cat "$d/fixture/waiting/visit.json")" = "$before" ] && [ "$(cat "$d/brief.md")" = "$brief" ] \
    && running "$SERVE_PID"; }; then
    echo "exit $rc"
    cat "$d/serve2.out"
    ok=no
  fi
  stopped TERM && reaped || return 1
  [ "$ok" = yes ] && [ ! -e "$d/.serving" ] || return 1
  # a stale lock: the pid it names has ended
  local dead; sh -c 'exit 0' & dead=$!; wait "$dead"
  mkdir "$d/.serving" && echo "$dead" >"$d/.serving/pid"
  serve "$d" --port "$p" || return 1
  stopped TERM && reaped && [ ! -e "$d/.serving" ]
}
c_serve_reset() {
  # serve.sh writes brief.md again from the template when it starts, so a start that fails leaves no dead URL
  local d="$T/serve-reset" p rc=0; served "$d" || return 1
  p="$(free_port)"
  serve "$d" --port "$p" || return 1
  stopped TERM && reaped || return 1
  grep -qF "http://127.0.0.1:$p/g/" "$d/brief.md" || return 1
  printf '#!/bin/sh\necho "generator broken" >&2\nexit 1\n' >"$d/bin/impeccable-fixture"
  (cd "$d/build" && FAKE_CALLS="$T/calls" FAKE_PIDS="$T/pids" timeout 10 ../serve.sh --port "$p") >"$d/serve.out" 2>&1 \
    || rc=$?
  [ "$rc" = 1 ] && cmp -s "$d/brief.md" "$d/brief.template.md" && [ ! -e "$d/.serving" ] \
    || { echo "exit $rc"; cat "$d/serve.out"; return 1; }
}

check "the folder holds the build, the binaries, the fixtures, the brief and judging.yaml" c_folder
check "judging.yaml passes the sidecar's rules and names the tree, commit and fixture source" c_judging_yaml
check "a tree-ish that is not a commit or a tree is refused" c_no_dirty
check "an unknown state, fixture or scope, a bad duration or kind, or a used --out is refused" c_refuses
check "without --out, the folder is new under TMPDIR" c_default_out
check "nothing in the folder names the operator, a session id or a scratchpad path" c_clean
check "a version probe that hangs is no answer, within the timeout" c_probe_timeout
check "a build tree that holds a symlink is refused" c_symlink
check "the printed paths are shell-quoted" c_quoted
check "serve.sh generates each state, serves it, and writes each URL and visit into the brief" c_serve_brief
check "serve.sh run twice: the brief holds only the second run's URLs" c_serve_twice
check "serve.sh holds stalled-2h's run; SIGINT stops the holds and the servers" c_serve_hold
check "serve.sh refuses a port in use" c_serve_port
check "a second serve.sh of the folder is refused; a stale lock is taken over" c_serve_lock
check "serve.sh writes brief.md again from the template when it starts" c_serve_reset
exit "$fail"
