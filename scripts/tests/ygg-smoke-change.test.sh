#!/usr/bin/env bash
# Tests for ygg-smoke-change.sh (change graph CG-T15).   scripts/tests/ygg-smoke-change.test.sh
# A stub `ygg` stands in for the factory and its engine: it logs its arguments and does to the project what a run of
# voluspa/change does (the change folder, the task landed in the leaf, the pointer moved, the proposal planner's
# copy, the ledger), with the faults a case asks for. No model, no engine, no network, no money.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: success failures guard backlog library grouped build refusals.
# shellcheck disable=SC2329,SC2016 # check calls the helpers by name; the $ in bash -c text is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git jq sed" hermetic_enter "$@"
S="$HERE/.."
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
new_case() { C="$(mktemp -d "$T/case.XXXXXX")"; mkdir -p "$C/it"; printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/factory.yaml"; export FAKE_ARGS_LOG="$C/args"; : >"$C/args"; }
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
smoke() { run "$S/ygg-smoke-change.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'smoke-change-*')" ]; }
nothing_made() { ! made && [ ! -s "$C/args" ]; }
work() { find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-change-*'; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0
# The line the kit's proposal planner writes (odin's smokeChangeMark, script.yaml): the script looks for this one.
MARK="smoke-change: the proposal planner wrote this in its copy of the project"
check "the script looks for the kit's mark" grep -q -x -F "mark=\"$MARK\" # the kit's script.yaml writes it" "$S/ygg-smoke-change.sh"

# A made-up umbrella with the kit: the fixture project (an umbrella.yaml and a leaf), the brief, the script and the
# example. The realm nidavellir-go and the library voluspa are git repos, read at HEAD as the run reads them.
U="$T/umbrella"
K="$U/odin/testdata/smoke-change"
mkdir -p "$K/project/leaf" "$U/jormungandr"
printf '# Brief\n' >"$K/brief.md"
printf 'steps: {}\n' >"$K/script.yaml"
printf 'root: true\nowner: example-studio\nvisibility: private\nchildren:\n  tools/hello: {kind: leaf, owner: example-studio, visibility: private, realm: nidavellir-go, realm_version: 0.1.0}\n' >"$K/project/umbrella.yaml"
printf 'module hello\n\ngo 1.26.0\n' >"$K/project/leaf/go.mod"
printf 'package main\n\nfunc main() {}\n' >"$K/project/leaf/main.go"
printf '/bin/\n' >"$K/project/leaf/.gitignore"
printf '# AGENTS.md: hello\n' >"$K/project/leaf/AGENTS.md"
cat >"$K/factory.example.yaml" <<'EOF'
mode: unattended
gates:
  design: auto
roles:
  planner: { agent: scripted, model: none, options: { script: /home/OPERATOR/yggdrasil/odin/testdata/smoke-change/script.yaml } }
  reviewer: { agent: scripted, model: none, options: { script: /home/OPERATOR/yggdrasil/odin/testdata/smoke-change/script.yaml } }
sandbox:
  engine: unix:///mnt/wsl/podman-sockets/podman-machine-default/podman-user.sock
  mounts:
    - { host: /home/OPERATOR/ygg, engine: /mnt/wsl/ygg-bind }
realms:
  dir: /home/OPERATOR/yggdrasil/realms
libraries:
  voluspa: { dir: /home/OPERATOR/yggdrasil/voluspa }
  jormungandr: { dir: /home/OPERATOR/yggdrasil/jormungandr }
EOF
commit_all() { git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -q -m "$2"; }
# voluspa_lib DIR: a Voluspa folder, a git repo with the library graph change.
voluspa_lib() {
  mkdir -p "$1/graphs/change"
  printf 'name: voluspa\nlevels: [graphs]\n' >"$1/library.yaml"
  printf 'name: change\nnodes:\n  - id: proposal\n    step: jormungandr/proposal\n' >"$1/graphs/change/graph.yaml"
  git -C "$1" init -q -b main && commit_all "$1" "the library"
}
voluspa_lib "$U/voluspa"
# realm DIR [CHECKS]: the realm nidavellir-go, a git repo whose pack has the checks CHECKS (default: with accept).
realm() {
  mkdir -p "$1"
  printf 'name: nidavellir-go\nversion: 0.1.0\nchecks:\n%s' "${2:-$'  static: [/opt/ygg/checks/go-static.sh]\n  accept: [/opt/ygg/checks/accept-go.sh]\n'}" >"$1/pack.yaml"
  git -C "$1" init -q -b main && commit_all "$1" "the realm"
}
realm "$U/nidavellir-go"

# The stub ygg. `run` acts as a done run of voluspa/change on its --project, unless a case says otherwise:
# FAKE_RC its exit code; FAKE_MISSING a file the change folder lacks; FAKE_NO_COPY the proposal planner wrote nothing
# in its copy; FAKE_LEAK where the planner's writes reach the project (umbrella: WRITTEN committed in it; leaf: the
# mark committed in the leaf, on a branch; worktree: WRITTEN left in the umbrella's working copy); FAKE_NO_LAND the
# leaf's main does not move; FAKE_NO_MOVE the umbrella's pointer does not move; FAKE_GRADED the grade ran.
cat >"$T/bin/fake-ygg" <<'EOF'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
set -eu
echo "$*" >>"$FAKE_ARGS_LOG"
[ "$1" = run ] || [ "$1" = approve ] || { echo "built"; exit "${FAKE_BUILD_RC:-0}"; }
cmd="$1" arg_run="${2:-}" arg_node="${3:-}"
# the real ygg run approve takes no --config: its flag set refuses it
[ "$cmd" != approve ] || case " $* " in *" --config "*) echo "flag provided but not defined: -config"; exit 2 ;; esac
proj='' graph=''
while [ $# -gt 0 ]; do case "$1" in --project) proj="$2" ;; --graph) graph="$2" ;; esac; shift; done
mark="smoke-change: the proposal planner wrote this in its copy of the project"
id=20261213-000001-aaaaaa
[ "$cmd" != approve ] || id="$arg_run"
R="$proj/.factory/runs/$id"
mkdir -p "$R"
c() { git -C "$1" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "$2"; }
ev() { jq -cn --arg e "$1" --arg n "$2" --arg r "${3:-}" '{event: $e, "ygg.node.id": $n, "ygg.attempt": 1, "ygg.result": $r}'; }
leaf="$proj/tools/hello"
land() { echo "// hello NAME" >>"$leaf/main.go"; git -C "$leaf" add main.go; c "$leaf" "hello greets a name (run $id, node hello-t001-land)"; }
move() { git -C "$proj" add tools/hello; c "$proj" "Move tools/hello (run $id, node hello-t001-move)"; }
stop() { # stop NODE: a hard stop at guardrail-change, as Odin writes it
  mkdir -p "$R/gates"
  printf '# Hard stop at node %s (guardrail-change)\n\n## Why\n\nthe change touches guarded paths:\n  main.go (the program the task changes)\n' "$1" >"$R/gates/$1-1.md"
  ev gate_pending "$1" guardrail-change >>"$R/ledger.jsonl"
  echo "Run $id stopped at the hard approval point guardrail-change. Read $R/gates, then run:"
  echo "  ygg run approve $id $1 [--note \"...\" | --decisions <file>]"
  echo "A hard stop takes no rejection: to drop the work, start a new run."
  exit 3
}
if [ "$cmd" = approve ]; then
  [ -z "${FAKE_GUARD_TWICE:-}" ] || [ -f "$R/second" ] || { : >"$R/second"; land; stop hello-t001-move; }
  [ -n "${FAKE_GUARD_TWICE:-}" ] && [ -f "$R/second" ] || land
  [ -n "${FAKE_NO_MOVE:-}" ] || move
  { ev node_started grade; ev node_finished grade "graded: skipped, no grader in factory.yaml"; ev run_finished ""; } >>"$R/ledger.jsonl"
  echo "Run $id ended."
  exit 0
fi
if [ -z "${FAKE_NO_COPY:-}" ]; then
  mkdir -p "$R/scratch/proposal/project/tools/hello"
  echo "$mark" >"$R/scratch/proposal/project/WRITTEN"
  printf '# AGENTS.md: hello\n\n%s\n' "$mark" >"$R/scratch/proposal/project/tools/hello/AGENTS.md"
fi
folder="$proj/docs/2-engineering/changes/2026-12-13-hello-name"
mkdir -p "$folder"
for f in proposal.json proposal.md delta.json delta.md plan.json tasks.md; do
  [ "$f" = "${FAKE_MISSING:-}" ] && continue
  if [ "$f" = proposal.json ]; then echo '{"slug": "hello-name"}' >"$folder/$f"; else echo "$f" >"$folder/$f"; fi
done
git -C "$proj" add docs && c "$proj" "Publish the proposal, the delta and the plan (run $id, node plan-docs)"
case "${FAKE_LEAK:-}" in
  umbrella) echo "$mark" >"$proj/WRITTEN"; git -C "$proj" add WRITTEN; c "$proj" "a leak" ;;
  leaf) git -C "$leaf" switch -q -c leak; echo "$mark" >>"$leaf/AGENTS.md"; git -C "$leaf" add AGENTS.md; c "$leaf" "a leak"; git -C "$leaf" switch -q main ;;
  worktree) echo "$mark" >"$proj/WRITTEN" ;;
  # WRITTEN sorts first (capitals before lowercase); the long listing after it is more than a pipe holds, so a
  # reader that stops at the match makes git die of SIGPIPE.
  umbrella-long)
    echo "not the mark" >"$proj/WRITTEN"; mkdir -p "$proj/pad"
    for ((i = 1; i <= 4000; i++)); do : >"$proj/pad/a-file-with-a-rather-long-name-to-fill-the-pipe-number-$i"; done
    git -C "$proj" add WRITTEN pad; c "$proj" "a leak, early in a long listing"
    # only the first check can see it: no mark in it, and gone from the tip and the working copy
    git -C "$proj" rm -q WRITTEN; c "$proj" "WRITTEN removed again" ;;
esac
[ "${FAKE_GUARD:-}" != moved ] || land # the faulty stop: after the land
[ -z "${FAKE_GUARD:-}" ] || { ev run_started "" >"$R/ledger.jsonl"; stop hello-t001-land; }
base_c="$(git -C "$leaf" rev-parse HEAD)"
if [ -z "${FAKE_NO_LAND:-}" ]; then land; fi
if [ -z "${FAKE_NO_MOVE:-}" ]; then move; fi
head_c="$(git -C "$leaf" rev-parse HEAD)" status=done
[ "${FAKE_RC:-0}" -eq 0 ] || status=failed
jq -n --arg id "$id" --arg s "$status" --arg b "$base_c" --arg l "$head_c" '{id: $id, status: $s, leaves: {"tools/hello": {base: $b, landed: $l, checked: [{check: "static", commit: $l}, {check: "unit", commit: $l}]}}}' >"$R/run.json"
echo '{"status":"done","findings":{"raised_by_check":0,"raised_by_review":0,"closed":0,"overruled":0},"usage":{"in_tokens":1,"out_tokens":1,"billed_usd":0,"estimated_usd":0,"sessions":1},"time":{"elapsed_ms":1000,"active_ms":1000},"tasks":[{"id":"hello-T001","title":"hello greets a name","leaf":"tools/hello","status":"done","attempts":1}]}' >"$R/record.json"
grade="graded: skipped, no grader in factory.yaml"
[ -z "${FAKE_GRADED:-}" ] || grade="graded: reward 1"
{
  ev run_started ""
  ev node_started proposal; ev node_finished proposal
  ev node_started grade; ev node_finished grade "$grade"
  if [ "${FAKE_RC:-0}" -eq 0 ]; then ev run_finished ""; else ev node_failed retro; ev run_failed ""; fi
} >"$R/ledger.jsonl"
echo "Run $id of $graph ended."
exit "${FAKE_RC:-0}"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg"

if shard success; then
# --- a done run: every check passes ---
new_case; smoke
W="$(work)"
check "done: exit 0" [ "$rc" -eq 0 ]
check "done: verdict" has "smoke-change: PASS"
check "done: no FAIL line" hasnt "FAIL  "
check "done: the run ended done" passes "the voluspa/change run ended done"
check "done: the change folder holds the six files" passes "the change folder docs/2-engineering/changes/2026-12-13-hello-name holds proposal.md, proposal.json, delta.md, delta.json, tasks.md and plan.json, committed"
check "done: the planner wrote in its copy" passes "the proposal planner wrote WRITTEN and edited tools/hello/AGENTS.md in its copy"
check "done: nothing it wrote reached the project" passes "nothing the proposal planner wrote in its copy is in the project"
check "done: the task landed" passes "the task landed on tools/hello's main"
check "done: the pointer moved" passes "the umbrella's pointer to tools/hello moved to that main"
check "done: the grade was skipped" passes "the grade was skipped \(no grader in factory.yaml\)"
check "done: the folder is named" has "smoke-change: the folder is $C/it/smoke-change-"
check "done: the report has every line" bash -c '[ "$(grep -c "^PASS  " "$1/report.txt")" -eq 7 ]' _ "$W"
check "done: ygg ran once, with voluspa/change and the kit's brief, in the project" bash -c '[ "$(grep -c "^run " "$1")" -eq 1 ] && grep "^run " "$1" | grep -q -F -- "--project $2/project --config $2/factory.yaml --graph voluspa/change --brief $3/brief.md"' _ "$C/args" "$W" "$K"
check "done: no design input is given" bash -c '! grep -q -- "--design" "$1"' _ "$C/args"
check "done: the sandbox is built before the run" bash -c 'head -n 1 "$1" | grep -q -F -- "sandbox build --config '"$W"'/factory.yaml --all"' _ "$C/args"
check "done: the run's output is kept" [ -s "$W/run.txt" ]
check "done: the spend journal is kept in the work folder" grep -q "XDG_STATE_HOME" "$S/ygg-smoke-change.sh"
check "done: the config has no OPERATOR left" bash -c '! grep -q OPERATOR "$1/factory.yaml"' _ "$W"
check "done: the config has the engine of DIR/factory.yaml" grep -q -F "engine: unix://$C/engine.sock" "$W/factory.yaml"
check "done: the config has no mounts (the engine sees the host's own paths), whatever the kit's example had" bash -c '! grep -q -e mounts: -e /mnt/wsl "$1"' _ "$W/factory.yaml"
check "done: the config has the kit's script under --yggdrasil" grep -q -F "script: $U/odin/testdata/smoke-change/script.yaml" "$W/factory.yaml"
check "done: the config has the libraries under --yggdrasil" bash -c 'grep -q -F "voluspa: { dir: $1/voluspa }" "$2" && grep -q -F "jormungandr: { dir: $1/jormungandr }" "$2"' _ "$U" "$W/factory.yaml"
check "done: the config's realms are the folder that holds nidavellir-go" bash -c 'grep -A1 "^realms:" "$1" | grep -q -x -F "  dir: $2"' _ "$W/factory.yaml" "$U"
check "done: the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]
# The project the smoke made, before the run: the umbrella holds umbrella.yaml and the leaf as a submodule.
P="$W/project"
check "the project's first commit holds umbrella.yaml, .gitmodules and the leaf" bash -c 'first="$(git -C "$1" rev-list --max-parents=0 HEAD)" && git -C "$1" ls-tree --name-only "$first" | sort | tr "\n" " " | grep -q -x -F ".gitmodules tools umbrella.yaml " && [ "$(git -C "$1" ls-tree "$first" tools/hello | cut -d" " -f2)" = commit ]' _ "$P"
check "the leaf is listed at tools/hello in .gitmodules" bash -c '[ "$(git -C "$1" config -f .gitmodules submodule.tools/hello.path)" = tools/hello ]' _ "$P"
check "the leaf is a git repo on main with the kit's files, dot files too" bash -c '[ "$(git -C "$1/tools/hello" symbolic-ref --short HEAD)" = main ] && git -C "$1/tools/hello" ls-files | sort | tr "\n" " " | grep -q -x -F ".gitignore AGENTS.md go.mod main.go "' _ "$P"
check "the umbrella's umbrella.yaml is the kit's" cmp -s "$P/umbrella.yaml" "$K/project/umbrella.yaml"
check "the kit is as it was" bash -c '[ -z "$(find "$1/project" -name WRITTEN)" ]' _ "$K"

new_case; smoke --no-build
check "--no-build: exit 0" [ "$rc" -eq 0 ]
check "--no-build builds nothing" bash -c '! grep -q "^sandbox" "$1"' _ "$C/args"

fi

if shard failures; then
# --- each way a run can fail the smoke ---
new_case; FAKE_RC=1 smoke
check "a run not done: exit 1" [ "$rc" -eq 1 ]
check "a run not done: FAIL with its exit code" fails "the voluspa/change run did not end done \(exit 1"
check "a run not done: the verdict names it" has "smoke-change: FAIL (the voluspa/change run did not end done"
new_case; FAKE_RC=3 smoke
check "a run that stopped: exit 1, never approved" bash -c '[ "$1" -eq 1 ] && ! grep -q "^approve" "$2"' _ "$rc" "$C/args"
new_case; FAKE_MISSING=delta.md smoke
check "a change folder without delta.md: exit 1" [ "$rc" -eq 1 ]
check "a change folder without delta.md: FAIL names it" fails "the change folder docs/2-engineering/changes/2026-12-13-hello-name lacks delta.md"
check "a change folder without delta.md: the run still ended done" passes "the voluspa/change run ended done"
new_case; FAKE_NO_COPY=1 smoke
check "no write in the copy: exit 1" [ "$rc" -eq 1 ]
check "no write in the copy: FAIL says the proof is missing" fails "the proposal planner's writes are not in its copy"
for where in umbrella leaf worktree; do
  new_case; FAKE_LEAK="$where" smoke
  check "a leak into the $where: exit 1" [ "$rc" -eq 1 ]
  check "a leak into the $where: FAIL" fails "what the proposal planner wrote in its copy reached the project"
done
new_case; FAKE_LEAK=umbrella-long smoke
check "a leak early in a long listing: exit 1" [ "$rc" -eq 1 ]
check "a leak early in a long listing: FAIL" fails "what the proposal planner wrote in its copy reached the project"
new_case; FAKE_LEAK=leaf smoke
check "a leak into a branch of the leaf names the leaf" fails "reached the project: .*tools/hello"
new_case; FAKE_NO_LAND=1 smoke
check "no land: exit 1" [ "$rc" -eq 1 ]
check "no land: FAIL" fails "the task did not land: tools/hello's main is still at "
new_case; FAKE_NO_MOVE=1 smoke
check "no move: exit 1" [ "$rc" -eq 1 ]
check "no move: FAIL" fails "the umbrella's pointer to tools/hello is at .*, not at its main"
check "no move: the land still passes" passes "the task landed on tools/hello's main"
new_case; FAKE_GRADED=1 smoke
check "a grade that ran: exit 1" [ "$rc" -eq 1 ]
check "a grade that ran: FAIL" fails "the grade was not skipped"

fi

if shard guard; then
# --- --guard: the task changes a path the leaf's guardrails.yaml guards, and the run stops at guardrail-change ---
new_case; FAKE_GUARD=1 smoke --guard
W4="$(work)"
check "guard: exit 0" [ "$rc" -eq 0 ]
check "guard: verdict" has "smoke-change: PASS"
check "guard: no FAIL line" hasnt "FAIL  "
check "guard: the run stopped at guardrail-change before the task landed" passes "the run stopped at guardrail-change before the task landed \(exit 3, node hello-t001-land\)"
check "guard: the gate file names the path and its why" passes "the gate file names the guarded path main.go with its reason"
check "guard: main had not moved at the stop" passes "tools/hello's main had not moved at the stop"
check "guard: the smoke approved as the operator would, and says so" bash -c 'grep -q -F "approved hello-t001-land" "$1" && grep -q -E "^approve 20261213-000001-aaaaaa hello-t001-land --project $2/project " "$3"' _ "$T/out" "$W4" "$C/args"
check "guard: only one guardrail stop: the run's own pins stopped nothing" passes "the run stopped at guardrail-change once"
check "guard: the run ended done after the approval" passes "the voluspa/change run ended done"
check "guard: the task landed" passes "the task landed on tools/hello's main"
check "guard: the pointer moved" passes "the umbrella's pointer to tools/hello moved to that main"
check "guard: the leaf's first commit holds the list that guards main.go" bash -c 'first="$(git -C "$1/tools/hello" rev-list --max-parents=0 HEAD)" && git -C "$1/tools/hello" show "$first:guardrails.yaml" | grep -q -F "path: main.go"' _ "$W4/project"
check "guard: the report has every line" bash -c '[ "$(grep -c "^PASS  " "$1/report.txt")" -eq 11 ] && ! grep -q "^FAIL" "$1/report.txt"' _ "$W4"

new_case; smoke --guard
check "guard, the run does not stop: exit 1" [ "$rc" -eq 1 ]
check "guard, the run does not stop: FAIL" fails "the run did not stop at guardrail-change"
new_case; FAKE_GUARD=moved smoke --guard
check "guard, stopped after the land: exit 1" [ "$rc" -eq 1 ]
check "guard, stopped after the land: FAIL" fails "tools/hello's main had moved when the run stopped"
new_case; FAKE_GUARD=1 FAKE_GUARD_TWICE=1 smoke --guard
check "guard, a second stop: exit 1" [ "$rc" -eq 1 ]
check "guard, a second stop: FAIL" fails "the run stopped at guardrail-change 2 times, want once"
new_case; FAKE_GUARD=1 smoke
check "no --guard: the run stops, and the smoke fails it as before" fails "the voluspa/change run did not end done \(exit 3"
check "no --guard: never approved" bash -c '! grep -q "^approve" "$1"' _ "$C/args"

fi

if shard backlog; then
# --- --backlog: the same run, started by ygg-backlog-run.sh in a clone, then both phases of ygg-run-prs.sh ---
new_case; smoke --backlog
WB="$(work)"
check "backlog: exit 0" [ "$rc" -eq 0 ]
check "backlog: verdict" has "smoke-change: PASS"
check "backlog: no FAIL line" hasnt "FAIL  "
check "backlog: the checks of the plain smoke still pass, on the clone's project" passes "the umbrella's pointer to tools/hello moved to that main"
check "backlog: the run was started by ygg-backlog-run.sh, in a fresh clone of a source, not in the made project" passes "the run was started in a clone made by ygg-backlog-run.sh from backlog item B-001"
check "backlog: ygg ran in the project the script made" bash -c 'grep "^run " "$1" | grep -q -E -- "--project $2/backlog-B-001-[A-Za-z0-9]+/project " && ! grep -q -- "--project $2/project " "$1"' _ "$C/args" "$WB"
check "backlog: phase 1 opened the leaf's pull request, its branch at the landed commit" passes "phase 1 opened the leaf's pull request, and its branch is at the commit the task landed"
check "backlog: the body names the item and the checks recorded at the landed commit" passes "the body of the leaf's pull request names the item and the checks recorded at the landed commit"
check "backlog: phase 2 opened the umbrella's pull request after the merge" passes "phase 2 opened the umbrella's pull request after the leaf's was merged"
check "backlog: the umbrella's branch is one commit on its main and holds the change folder" passes "the umbrella's branch is one commit on its main and holds the change folder's documents"
check "backlog: its pointer is the leaf's merged main, not the run's commit" passes "its pointer to tools/hello is the leaf's merged main, not the commit of the run"
check "backlog: the report has every line" bash -c '[ "$(grep -c "^PASS  " "$1/report.txt")" -eq 13 ] && ! grep -q "^FAIL" "$1/report.txt"' _ "$WB"
check "backlog: the made project is untouched: the run's commits are in the clone only" bash -c '[ "$(git -C "$1/project" rev-list --count HEAD)" -le 3 ]' _ "$WB"

new_case; FAKE_NO_LAND=1 smoke --backlog
check "backlog, nothing lands: exit 1" [ "$rc" -eq 1 ]
check "backlog, nothing lands: phase 1 FAILs" fails "phase 1 did not open the leaf's pull request"
new_case; smoke --backlog --guard
check "--backlog with --guard: refused, nothing made" bash -c '[ "$1" -eq 2 ] && grep -q "cannot be used together" "$2"' _ "$rc" "$T/out"

fi

if shard library; then
# --- --library: the Voluspa the run reads ---
LIB="$T/draft-voluspa"
voluspa_lib "$LIB"
new_case; smoke --library "$LIB"
W2="$(work)"
check "--library: exit 0" [ "$rc" -eq 0 ]
check "--library: the config's voluspa library is the draft" grep -q -F "voluspa: { dir: $LIB }" "$W2/factory.yaml"
check "--library: jormungandr is still the umbrella's" grep -q -F "jormungandr: { dir: $U/jormungandr }" "$W2/factory.yaml"
check "--library: the umbrella's voluspa is named nowhere" bash -c '! grep -q -F "$1/voluspa" "$2"' _ "$U" "$W2/factory.yaml"

fi

if shard grouped; then
# --- a grouped umbrella (engine/, libraries/, realms/): the leaves are where its .gitmodules says ---
mv "$T/umbrella" "$T/flat"
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"; group_umbrella "$T/flat" "$T/umbrella"
new_case; smoke
W3="$(work)"
check "grouped umbrella: exit 0" [ "$rc" -eq 0 ]
check "grouped umbrella: realms.dir is <umbrella>/realms" bash -c 'grep -A1 "^realms:" "$1" | grep -q -x -F "  dir: $2/realms"' _ "$W3/factory.yaml" "$U"
check "grouped umbrella: the script is engine/odin's" grep -q -F "script: $U/engine/odin/testdata/smoke-change/script.yaml" "$W3/factory.yaml"
check "grouped umbrella: the library voluspa is libraries/voluspa" grep -q -F "voluspa: { dir: $U/libraries/voluspa }" "$W3/factory.yaml"
mv "$T/umbrella" "$T/grouped"; mv "$T/flat" "$T/umbrella"

fi

if shard build; then
# --- a failed sandbox build ---
new_case; FAKE_BUILD_RC=1 smoke
check "a failed build: exit 1" [ "$rc" -eq 1 ]
check "a failed build: the verdict says so" has "smoke-change: FAIL (the sandbox build failed)"
check "a failed build starts no run" bash -c '! grep -q "^run " "$1"' _ "$C/args"

fi

if shard refusals; then
# --- refusals, before anything is made ---
new_case; rm "$C/it/factory.yaml"; smoke
check "no DIR/factory.yaml: exit 2, nothing made" bash -c '[ "$1" -eq 2 ]' _ "$rc"
check "no DIR/factory.yaml: nothing made" nothing_made
new_case; printf 'mode: unattended\n' >"$C/it/factory.yaml"; smoke
check "no sandbox.engine: exit 2" [ "$rc" -eq 2 ]
check "no sandbox.engine: says so" has "sandbox.engine"
check "no sandbox.engine: nothing made" nothing_made
new_case; smoke --library
check "--library with no folder: exit 2" [ "$rc" -eq 2 ]
new_case; smoke --library "$C/absent"
check "a missing --library: exit 2, says so" bash -c '[ "$1" -eq 2 ] && grep -q -F -- "--library" "$2"' _ "$rc" "$T/out"
check "a missing --library: nothing made" nothing_made
mkdir -p "$T/not-voluspa"
new_case; smoke --library "$T/not-voluspa"
check "a --library with no library.yaml: exit 2, says so" bash -c '[ "$1" -eq 2 ] && grep -q -F "$2/library.yaml" "$3"' _ "$rc" "$T/not-voluspa" "$T/out"
check "a --library with no library.yaml: nothing made" nothing_made
# A library whose graph change is not committed: the run reads the folder at its HEAD.
NOGRAPH="$T/no-change-voluspa"
mkdir -p "$NOGRAPH"
printf 'name: voluspa\n' >"$NOGRAPH/library.yaml"
git -C "$NOGRAPH" init -q -b main && commit_all "$NOGRAPH" "no change graph"
mkdir -p "$NOGRAPH/graphs/change"; printf 'name: change\n' >"$NOGRAPH/graphs/change/graph.yaml"
new_case; smoke --library "$NOGRAPH"
check "a library without the graph change at HEAD: exit 2" [ "$rc" -eq 2 ]
check "a library without the graph change at HEAD: says which file, at HEAD" bash -c 'grep -q -F "$1/graphs/change/graph.yaml at HEAD" "$2"' _ "$NOGRAPH" "$T/out"
check "a library without the graph change at HEAD: nothing made" nothing_made
# The realm: missing, or without the accept check the move runs (CG-T07), at its HEAD.
mv "$U/nidavellir-go" "$T/realm-kept"
new_case; smoke
check "no realm nidavellir-go: exit 2" [ "$rc" -eq 2 ]
check "no realm nidavellir-go: says where it looked" has "$U/nidavellir-go/pack.yaml"
check "no realm nidavellir-go: nothing made" nothing_made
realm "$U/nidavellir-go" $'  static: [/opt/ygg/checks/go-static.sh]\n'
new_case; smoke
check "a realm without accept: exit 2" [ "$rc" -eq 2 ]
check "a realm without accept: says the move runs it" has "has no accept check"
check "a realm without accept: nothing made" nothing_made
printf '  accept: [/opt/ygg/checks/accept-go.sh]\n' >>"$U/nidavellir-go/pack.yaml"
new_case; smoke
check "a realm with accept in its working tree only: exit 2" [ "$rc" -eq 2 ]
mv "$U/nidavellir-go" "$T/realm-noaccept"; mv "$T/realm-kept" "$U/nidavellir-go"
# The kit.
mv "$K/project/umbrella.yaml" "$T/umbrella.kept"
new_case; smoke
check "a kit without project/umbrella.yaml: exit 2" [ "$rc" -eq 2 ]
check "a kit without project/umbrella.yaml: names it" has "$K/project/umbrella.yaml is missing"
check "a kit without project/umbrella.yaml: nothing made" nothing_made
mv "$T/umbrella.kept" "$K/project/umbrella.yaml"
new_case; run "$S/ygg-smoke-change.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts: exit 2" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
for bad in "a'b" 'a&b' 'a|b' 'a\b'; do
  new_case; mkdir -p "$C/it/$bad"; printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/$bad/factory.yaml"
  run "$S/ygg-smoke-change.sh" --folder "$C/it/$bad" --yggdrasil "$T/umbrella" --any-ygg
  check "a folder named $bad is refused: exit 2" [ "$rc" -eq 2 ]
  check "a folder named $bad makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-change-*")" ] && [ ! -s "$2" ]' _ "$C/it/$bad" "$C/args"
done
voluspa_lib "$T/lib'quote"
new_case; smoke --library "$T/lib'quote"
check "a --library with a quote is refused: exit 2" [ "$rc" -eq 2 ]
for opt in --graph --design --nonsense; do
  new_case; smoke "$opt" x
  check "an option the smoke does not take ($opt): exit 2" [ "$rc" -eq 2 ]
  check "an option the smoke does not take ($opt): the usage" has "usage: ygg-smoke-change.sh [--folder DIR] [--yggdrasil DIR] [--library DIR] [--guard | --backlog] [--no-build] [--any-ygg]"
done

fi

if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-change.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-smoke-change.test: ok"
