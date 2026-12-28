#!/usr/bin/env bash
# Tests for ygg-gate-send.sh: an answer to a gate is checked, logged and sent detached, in the engine's environment.
#   scripts/tests/ygg-gate-send.test.sh
# A fake ygg-engine.sh (YGG_ENGINE_SH) logs its arguments and runs the command it is given; a fake ygg (YGG_CMD) logs
# its own, says whether the credential variable is set and what the decisions file holds, and sleeps a second.
# shellcheck disable=SC2016,SC2329 # backticks in the text are literal; check calls has and hasnt by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../ygg-gate-send.sh"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out" "$T/err"; fi; }
run() { "$S" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out" "$T/err"; }

export HOME="$T/home" YGG_HOME="$T/yhome"; mkdir -p "$YGG_HOME" "$T/bin" "$T/work/backlog-B-9-abc/project/.factory/runs/run-1" "$T/root/docs"
SECRET='tok-0123456789-not-real'
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" >"$YGG_HOME/factory.env"
printf '# Proposal\nNo `ygg gpu` command and no `--fix`. Said once.\n' >"$T/root/docs/p.md"
P="$T/work/backlog-B-9-abc/project"
CALLS="$T/calls"; : >"$CALLS"
cat >"$T/engine.sh" <<'E2'
#!/bin/bash
echo "engine $*" >>"$FAKE_CALLS"
[ "$1" = run ] || exit 64
shift; [ "$1" = --folder ] && shift 2; [ "$1" = -- ] && shift
exec "$@"
E2
cat >"$T/bin/ygg" <<'E2'
#!/bin/sh
case "$1 $2" in
  "view status")
    if [ -n "${FAKE_STATUS_ERR:-}" ]; then echo "ygg: $FAKE_STATUS_ERR" >&2; exit 2; fi
    echo "status $*" >>"$FAKE_STATUS"; echo "name:     folder:   /a/name"
    [ -z "${FAKE_FOLDER:-}" ] || { echo "project:  $FAKE_PROJECT"; echo "folder:   $FAKE_FOLDER"; }
    echo "status:   stopped"; echo "waiting:  next-gate (spec)"; exit 0 ;;
esac
echo "ygg $*" >>"$FAKE_CALLS"
for a in "$@"; do case "$prev" in --decisions) cp "$a" "$FAKE_DEC" ;; esac; prev="$a"; done
[ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && echo "no credential" >>"$FAKE_CALLS" || echo "credential set" >>"$FAKE_CALLS"
sleep 1; echo done >"$FAKE_DONE"
E2
chmod +x "$T/engine.sh" "$T/bin/ygg"
export YGG_ENGINE_SH="$T/engine.sh" YGG_CMD="$T/bin/ygg" FAKE_CALLS="$CALLS" FAKE_DEC="$T/sent.json" FAKE_DONE="$T/done" FAKE_STATUS="$T/status"
LOG="$T/work/gate-decisions.jsonl"
printf '%s' '{"decisions":[{"id":"q1","text":"No ygg gpu.","source":{"file":"docs/p.md","quote":"No `ygg gpu` command and no `--fix`"}}]}' >"$T/ok.json"
a=(--project "$P" --root "$T/root")

run "${a[@]}" approve run-1 proposal-gate "$T/ok.json"
check "an approval with a grounded answer is sent, exit 0" test "$rc" -eq 0
check "it returns before ygg ends (detached)" test ! -e "$T/done"
sleep 2
check "ygg ran in the engine's environment, as ygg run approve with the run and the gate" grep -q -F "ygg run approve --project $P run-1 proposal-gate --decisions" "$CALLS"
check "ygg got the stripped file: only id and text" bash -c 'python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d == {\"decisions\": [{\"id\": \"q1\", \"text\": \"No ygg gpu.\"}]} else 1)" "$1"' _ "$T/sent.json"
check "the credential was in ygg's environment" grep -q "credential set" "$CALLS"
check "and is printed nowhere" hasnt "$SECRET"
check "the log has a line with the run, the gate, the answers and their sources" bash -c 'grep -q "\"run\": \"run-1\"" "$1" && grep -q "proposal-gate" "$1" && grep -q "docs/p.md" "$1" && grep -q "approve" "$1"' _ "$LOG"
check "the log says an agent answered" grep -q '"answered_by": "agent"' "$LOG"

: >"$CALLS"; rm -f "$T/done"
printf '%s' '{"decisions":[{"id":"q1","text":"x","source":{"file":"docs/p.md","quote":"A line that is not there at all"}}]}' >"$T/bad.json"
run "${a[@]}" approve run-1 proposal-gate "$T/bad.json"
check "an answer whose quote is not in the file is refused, exit 1" test "$rc" -eq 1
check "and nothing is sent" test ! -s "$CALLS"
printf '%s' '{"decisions":[{"id":"q1","text":"x","needs-human":true}]}' >"$T/nh.json"
run "${a[@]}" approve run-1 proposal-gate "$T/nh.json"
check "a needs-human answer is refused, exit 1, and nothing is sent" bash -c '[ "$1" -eq 1 ] && [ ! -s "$2" ]' _ "$rc" "$CALLS"
run "${a[@]}" --ids q1,q2 approve run-1 proposal-gate "$T/ok.json"
check "--ids: a question with no answer is refused and nothing is sent" bash -c '[ "$1" -eq 1 ] && [ ! -s "$2" ]' _ "$rc" "$CALLS"

run "${a[@]}" --overrule f1,f2 --cite docs/p.md --quote 'No `ygg gpu` command and no `--fix`' reject run-1 loop-gate --reason "Keep it out."
sleep 2
check "a reject with a reason, a citation and --overrule is sent" grep -q -F -e "ygg run reject --project $P run-1 loop-gate --reason Keep it out. --overrule f1,f2" "$CALLS"
run "${a[@]}" reject run-1 loop-gate --reason "Keep it out."
check "a reason with no citation is refused, exit 1" test "$rc" -eq 1
run "${a[@]}" --cite docs/p.md --quote 'Said once, but not here' reject run-1 loop-gate --reason "x"
check "a reason whose quote is not in the file is refused, exit 1" test "$rc" -eq 1
run "${a[@]}" --cite docs/p.md --quote 'No `ygg gpu` command and no `--fix`' approve run-1 loop-gate --note "Go on as it is."
sleep 2
check "an approval with a note and a citation is sent" grep -q -F -e "ygg run approve --project $P run-1 loop-gate --note Go on as it is." "$CALLS"

printf '%s' '{"reason":"Draw it again.","reason-source":{"file":"docs/p.md","quote":"No `ygg gpu` command and no `--fix`"},"decisions":[{"id":"q1","text":"No ygg gpu.","source":{"file":"docs/p.md","quote":"No `ygg gpu` command and no `--fix`"}}]}' >"$T/reason.json"
: >"$CALLS"; rm -f "$T/sent.json"
run "${a[@]}" approve run-1 ui-gate "$T/reason.json"
check "an approval with a file that holds a reason is refused, exit 2, and nothing is sent or logged" bash -c '[ "$1" -eq 2 ] && [ ! -s "$2" ] && ! grep -q "ui-gate" "$3"' _ "$rc" "$CALLS" "$LOG"
run "${a[@]}" reject run-1 ui-gate "$T/reason.json"
sleep 2
check "a rejection with a file that holds a reason is sent with it" bash -c '[ "$1" -eq 0 ] && grep -q "\"reason\": \"Draw it again.\"" "$2"' _ "$rc" "$T/sent.json"
check "and the log has the reason and its source" bash -c 'tail -1 "$1" | grep -q "\"reason\": {\"text\": \"Draw it again.\", \"source\""' _ "$LOG"

rm -f "$T/done"; : >"$CALLS"
run "${a[@]}" --wait 20 approve run-1 proposal-gate "$T/ok.json"
check "--wait returns when ygg ends (the run stopped again), and prints where it stopped" bash -c '[ "$1" -eq 0 ] && [ -e "$3" ] && grep -q "waiting:  next-gate" "$2"' _ "$rc" "$T/out" "$T/done"
run "${a[@]}" nonsense run-1 proposal-gate "$T/ok.json"
check "an unknown action is a usage error, exit 2" test "$rc" -eq 2
run "${a[@]}" approve run-1
check "a missing gate is a usage error, exit 2" test "$rc" -eq 2
run --project "$T/nowhere" --root "$T/root" approve run-1 proposal-gate "$T/ok.json"
check "a project that does not exist is refused, exit 2" test "$rc" -eq 2
run --project "$P" --root "$T/root" approve run-404 proposal-gate "$T/ok.json"
check "a run that is nowhere is refused, exit 2" bash -c '[ "$1" -eq 2 ] && grep -q "no run run-404 in" "$2"' _ "$rc" "$T/err"

# A run that works in a copy: its records are in the folder that ygg view status prints, and none are in the project.
CP="$T/work/first/project"; COPY="$T/work/runs/run-7/slotbook"; mkdir -p "$CP" "$COPY/.factory/runs/run-7"
copied() { : >"$CALLS"; rm -f "$T/done" "$T/status" "$LOG"; FAKE_PROJECT="$CP" FAKE_FOLDER="${FOLDER:-$COPY/.factory/runs/run-7}" run "$@"; }
sent_from_project() { # the run answered is the copy's; the folder of the output and of the log is the project's
  [ "$rc" -eq 0 ] && grep -q -F "ygg run approve --project $COPY run-7 proposal-gate --decisions $T/work/first/gate-send-" "$CALLS" &&
    grep -q '"run": "run-7"' "$LOG" && [ "$(ls "$T/work/runs/run-7")" = slotbook ]
}
copied --project "$CP" --root "$T/root" --wait 20 approve run-7 proposal-gate "$T/ok.json"
check "a run in a copy is found by the folder line of ygg view status, and sent" sent_from_project
check "ygg was asked about the project that --project names" bash -c 'head -n 1 "$1" | grep -q -F -x "status view status --project $2 run-7"' _ "$T/status" "$CP"
check "and at the end about the folder that holds the records" bash -c 'tail -n 1 "$1" | grep -q -F -x "status view status --project $2 run-7"' _ "$T/status" "$COPY"
mkdir -p "$CP/.factory/runs/run-7"
copied --project "$CP" --root "$T/root" --wait 20 approve run-7 proposal-gate "$T/ok.json"
check "an id that is in place and in a copy: the run answered is the one whose records ygg named" sent_from_project
rm -r "$CP/.factory"
FOLDER="$T/root/docs" copied --project "$CP" --root "$T/root" approve run-7 proposal-gate "$T/ok.json"
check "a folder that is not the records of that run is refused, exit 2, and nothing is sent or logged" bash -c '[ "$1" -eq 2 ] && [ ! -s "$2" ] && [ ! -e "$3" ]' _ "$rc" "$CALLS" "$LOG"
copied --project "$COPY" --root "$T/root" --wait 20 approve run-7 proposal-gate "$T/ok.json"
check "--project with the copy itself: nothing is written into the folder of the run's copy" sent_from_project
copied --root "$T/root" --wait 20 approve run-7 proposal-gate "$T/ok.json"
check "with no --project the run is found by its id" sent_from_project
check "and ygg was asked with no --project" bash -c 'head -n 1 "$1" | grep -q -x "status view status run-7"' _ "$T/status"
FOLDER="$T/work/gone/.factory/runs/run-7" copied --project "$CP" --root "$T/root" approve run-7 proposal-gate "$T/ok.json"
check "a folder that is not there is refused, exit 2, and nothing is sent or logged" bash -c '[ "$1" -eq 2 ] && [ ! -s "$2" ] && [ ! -e "$3" ]' _ "$rc" "$CALLS" "$LOG"
FAKE_STATUS_ERR="run run-7 is a run of another project" run --project "$CP" --root "$T/root" approve run-7 proposal-gate "$T/ok.json"
check "when ygg finds no such run, its reason is shown" bash -c '[ "$1" -eq 2 ] && grep -q "refused run run-7: ygg: run run-7 is a run of another project" "$2"' _ "$rc" "$T/err"

# ygg may refuse a run on purpose, as one whose id two projects hold: its refusal is the script's.
printf 'touch "%s"\nCLAUDE_CODE_OAUTH_TOKEN=%s\n' "$T/loaded" "$SECRET" >"$YGG_HOME/factory.env"
: >"$CALLS"; rm -f "$LOG"; before="$(ls "$T/work/backlog-B-9-abc")"
FAKE_STATUS_ERR="more than one project holds run-1" run "${a[@]}" approve run-1 proposal-gate "$T/ok.json"
check "ygg view status fails and the run folder is there: refused, exit 2, with ygg's reason" bash -c '[ "$1" -eq 2 ] && grep -q "ygg view status refused run run-1: ygg: more than one project holds run-1" "$2"' _ "$rc" "$T/err"
sleep 1
check "and nothing is sent, logged or written, and the credentials file is not loaded" bash -c '[ ! -s "$1" ] && [ ! -e "$2" ] && [ ! -e "$3" ] && [ "$4" = "$5" ]' _ "$CALLS" "$LOG" "$T/loaded" "$before" "$(ls "$T/work/backlog-B-9-abc")"
(cd "$P" && FAKE_STATUS_ERR="more than one project holds run-1" run --root "$T/root" approve run-1 proposal-gate "$T/ok.json"; exit "$rc")
check "and so with no --project, in the project's folder" test "$?" -eq 2
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" >"$YGG_HOME/factory.env"

rm -f "$YGG_HOME/factory.env"
run "${a[@]}" approve run-1 proposal-gate "$T/ok.json"
check "with no credentials file it still sends (a run that needs none), and says so" bash -c '[ "$1" -eq 0 ] && grep -q -i "no credentials file" "$2"' _ "$rc" "$T/err"

check "runs with no credentials file: ygg is sent, with no credential in its environment" bash -c 'sleep 2; grep -q "no credential" "$1"' _ "$CALLS"
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" >"$YGG_HOME/factory.env"
: >"$CALLS"; bash -x "$S" "${a[@]}" approve run-1 proposal-gate "$T/ok.json" >"$T/out" 2>"$T/err"; rc=$?
sleep 2
check "bash -x: the file is loaded and no value of it is in the trace" bash -c '[ "$1" -eq 0 ] && grep -q "credential set" "$2" && ! grep -q -F -- "$3" "$4" "$5"' _ "$rc" "$CALLS" "$SECRET" "$T/out" "$T/err"
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s (\n' "$SECRET" >"$YGG_HOME/factory.env"
: >"$CALLS"; run "${a[@]}" approve run-1 proposal-gate "$T/ok.json"
sleep 2
check "a file that cannot be loaded: refused (exit 2), nothing is sent, the file is named" bash -c '[ "$1" -eq 2 ] && [ ! -s "$2" ] && grep -q -F -- "$3" "$4"' _ "$rc" "$CALLS" "$YGG_HOME/factory.env" "$T/err"
check "and no value or line of it is shown" hasnt "$SECRET"

printf '#!/bin/sh\necho run >>"%s/tool.runs"\necho counted-made-up-VALUE-13\n' "$T" >"$T/count-tool"; chmod +x "$T/count-tool"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(%s)\n' "$T/count-tool" >"$YGG_HOME/factory.env"
: >"$CALLS"; run "${a[@]}" --wait 20 approve run-1 proposal-gate "$T/ok.json"
check "a command in the file runs once in a gate send" bash -c '[ "$1" -eq 0 ] && [ "$(wc -l <"$2")" -eq 1 ]' _ "$rc" "$T/tool.runs"

exit "$fail"
