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
trap 'rm -rf -- "$T"' EXIT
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
  mkdir -p "$o/cmd/ygg" "$o/.impeccable/critique" "$o/.impeccable/records/critique" "$o/page"
  git -C "$o" init -q && git -C "$o" config user.name test && git -C "$o" config user.email test@example.invalid
  printf 'package main\n' >"$o/cmd/ygg/main.go"
  printf 'committed page\n' >"$o/page/page.html"
  printf '{"colors": []}\n' >"$o/.impeccable/design.json"
  printf '# Ignored findings\n' >"$o/.impeccable/critique/ignore.md"
  printf -- '---\ntotal_score: 24\n---\n# An earlier critique\n' >"$o/.impeccable/records/critique/old.md"
  printf '# index\n' >"$o/.impeccable/records/README.md"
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
  # the build is the stated commit: no records, no dirty page, no untracked file, no fixture from main
  [ ! -e "$d/build/.impeccable/records" ] && [ -f "$d/build/.impeccable/design.json" ] \
    && [ -f "$d/build/.impeccable/critique/ignore.md" ] && [ "$(cat "$d/build/page/page.html")" = "committed page" ] \
    && [ ! -e "$d/build/untracked.txt" ] && [ ! -e "$d/build/testdata" ] || return 1
  [ "$(cat "$d/bin/ygg")" = "$(printf '#!/bin/sh\necho ygg')" ] || return 1
  # nothing else in the folder but the five parts and the kept template
  [ "$(cd "$d" && find . -mindepth 1 -maxdepth 1 | LC_ALL=C sort | tr '\n' ' ')" \
    = "./bin ./brief.md ./brief.template.md ./build ./fixtures ./judging.yaml " ] || return 1
  # the brief: filled, without the template's front matter or meta comment, the URLs and visits left for serve.sh
  local b="$d/brief.md"
  [ "$(head -n 1 "$b")" = '# Brief for an Impeccable critique' ] && ! grep -q '^---$' "$b" && ! grep -q '^version:' "$b" \
    && ! grep -q '<!--' "$b" && ! grep -q 'this template' "$b" \
    && grep -qx 'The test page, in run mode (the returning operator).' "$b" && grep -qx 'Look at the gate.' "$b" \
    && grep -qF "$C1" "$b" && grep -qF "$TR1" "$b" && grep -qF 'x/1' "$b" && grep -qF "$C2" "$b" \
    && grep -qF '{{url:waiting}}' "$b" && grep -qF '{{url:stalled-2h}}' "$b" \
    && grep -qF "ygg-graph-seen:$RUN" "$b" && grep -qF '{{visit:stalled-2h}}' "$b" || return 1
  [ "$(grep -o '{{[^}]*}}' "$b" | grep -cv '^{{\(url\|visit\):')" = 0 ] || return 1
  [ "$(grep -n 'waiting' "$b" | head -1 | cut -d: -f1)" -lt "$(grep -n 'stalled-2h' "$b" | head -1 | cut -d: -f1)" ] \
    || return 1
  # the kept template is the same brief, for serve.sh to fill the URLs and visits
  cmp -s "$d/brief.template.md" "$b" || return 1
  # the next steps
  printf '%s\n' "$out" | grep -qxF "  cd $d/build" && printf '%s\n' "$out" | grep -qF '../serve.sh' \
    && printf '%s\n' "$out" | grep -qF '../brief.md'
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
  # a tree gives no commit; --fixture-from names the generator's commit; no skill answers: impeccable unknown
  local d2="$T/jy2"
  SKILL="$T/no-skill" run --odin "$O" --tree "$TR1" --kind audit --fixture x/1 --state waiting --scope s/1 \
    --fixture-from "$C2" --out "$d2" >/dev/null || return 1
  [ "$(field "$d2/judging.yaml" 'd["build"], d["kind"], d["impeccable"], d["subject"]["fixture_source"]')" \
    = "({'tree': '$TR1'}, 'audit', 'unknown', '$C2')" ] || { cat "$d2/judging.yaml"; return 1; }
  # the record tool reads the folder
  local r="$T/jy-repo"; mkdir -p "$r" "$d/build/.impeccable/critique"
  printf -- '---\ntotal_score: 30\ntarget_path: %s/build/page/page.html\n---\n# Critique\n' "$d" \
    >"$d/build/.impeccable/critique/new.md"
  local rec; rec="$(CHECK_REPOS_OPERATOR=alice python3 -I "$REC" --judging "$d" "$r")" || { echo "$rec"; return 1; }
  [ "$rec" = "recorded .impeccable/records/critique/new.md" ] \
    && grep -q '^target_path: page/page.html$' "$r/.impeccable/records/critique/new.md"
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
  local d; d="$(printf '%s\n' "$out" | sed -n 's#^  cd \(.*\)/build$#\1#p')"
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

check "the folder holds the build, the binaries, the fixtures, the brief and judging.yaml" c_folder
check "judging.yaml passes the sidecar's rules and names the tree, commit and fixture source" c_judging_yaml
check "a tree-ish that is not a commit or a tree is refused" c_no_dirty
check "an unknown state, fixture or scope, a bad duration or kind, or a used --out is refused" c_refuses
check "without --out, the folder is new under TMPDIR" c_default_out
check "nothing in the folder names the operator, a session id or a scratchpad path" c_clean
exit "$fail"
