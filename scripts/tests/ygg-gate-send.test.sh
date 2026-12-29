#!/usr/bin/env bash
# Tests for ygg-gate-send.sh: an answer to a gate is checked, logged and sent detached, in the engine's environment.
#   scripts/tests/ygg-gate-send.test.sh
# A fake ygg-engine.sh (YGG_ENGINE_SH) logs its arguments and runs the command it is given; a fake ygg (YGG_CMD) logs
# its own, says whether the credential variable is set and what the decisions file holds, and ends when FAKE_HOLD, a
# file, is there (at once when it names none; after a minute in any case).
# shellcheck disable=SC2016,SC2329 # backticks in the text are literal; check calls has and hasnt by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../ygg-gate-send.sh"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
# shellcheck source-path=SCRIPTDIR source=stdin-tty.sh
. "$HERE/stdin-tty.sh"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out" "$T/err"; fi; }
run() { with_tty "$S" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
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
case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
case "$1 $2" in
  "view status")
    if [ -n "${FAKE_STATUS_ERR:-}" ]; then echo "ygg: $FAKE_STATUS_ERR" >&2; exit 2; fi
    echo "status $*" >>"$FAKE_STATUS"; echo "name:     folder:   /a/name"
    if [ -n "${FAKE_STATUS_ERR_LATER:-}" ] && grep -q "^ygg run" "$FAKE_CALLS"; then echo "ygg: $FAKE_STATUS_ERR_LATER" >&2; exit 2; fi
    [ -z "${FAKE_FOLDER:-}" ] || { echo "project:  $FAKE_PROJECT"; echo "folder:   $FAKE_FOLDER"; }
    if grep -q -s -x running "$FAKE_STATE"; then echo "status:   running"; exit 0; fi
    echo "status:   stopped"; echo "waiting:  next-gate (spec)"
    # FAKE_SEEN: the code of the stop; FAKE_SEEN_LATER: another one, from the second time that it is asked for;
    # FAKE_STATE, a file: the code by now, "none" when the run waits at a stop with no code, or "running".
    [ "$(wc -l <"$FAKE_STATUS")" -lt 2 ] || FAKE_SEEN="${FAKE_SEEN_LATER:-${FAKE_SEEN:-}}"
    [ ! -e "$FAKE_STATE" ] || FAKE_SEEN="$(sed s/none// "$FAKE_STATE")"
    [ -z "${FAKE_SEEN:-}" ] || echo "seen:     $FAKE_SEEN"; exit 0 ;;
esac
trap 'echo "ygg got TERM" >>"$FAKE_CALLS"; exit 7' TERM
tr '\0' '\n' <"/proc/$PPID/environ" | grep -q '^CLAUDE_CODE_OAUTH_TOKEN=' && echo "its parent has it" >>"$FAKE_CALLS"
# FAKE_TAKES: what the run waits at once it took the answer, after FAKE_LATE seconds; "no" when it does not take it.
sleep "${FAKE_LATE:-0}"
[ "${FAKE_TAKES:=none}" = no ] || echo "$FAKE_TAKES" >"$FAKE_STATE"
echo "ygg $*" >>"$FAKE_CALLS"
for a in "$@"; do case "$prev" in --decisions) cp "$a" "$FAKE_DEC"; d="${a%.decisions.json}" ;; esac; prev="$a"; done
[ -z "${FAKE_BLOCKS:-}" ] || mkdir "$d.exit.part" # the exit code cannot be written there
[ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && echo "no credential" >>"$FAKE_CALLS" || echo "credential set" >>"$FAKE_CALLS"
[ -z "${FAKE_SAYS:-}" ] || printf '%s\n' "$FAKE_SAYS" >&2
[ -z "${FAKE_LEAKS:-}" ] || echo "saw $CLAUDE_CODE_OAUTH_TOKEN" >&2
i=0; while [ -n "${FAKE_HOLD:-}" ] && [ ! -e "$FAKE_HOLD" ] && [ "$i" -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
echo done >"$FAKE_DONE"; exit "${FAKE_RC:-0}"
E2
chmod +x "$T/engine.sh" "$T/bin/ygg"
export YGG_ENGINE_SH="$T/engine.sh" YGG_CMD="$T/bin/ygg" FAKE_CALLS="$CALLS" FAKE_DEC="$T/sent.json" FAKE_DONE="$T/done" FAKE_STATUS="$T/status" FAKE_STATE="$T/state"
LOG="$T/work/gate-decisions.jsonl"
printf '%s' '{"decisions":[{"id":"q1","text":"No ygg gpu.","source":{"file":"docs/p.md","quote":"No `ygg gpu` command and no `--fix`"}}]}' >"$T/ok.json"
a=(--project "$P" --root "$T/root")

ends() { local i=0; while [ ! -e "$1" ] && [ "$i" -lt 600 ]; do sleep 0.1; i=$((i + 1)); done; [ -e "$1" ]; } # FILE is there in a minute
FAKE_HOLD="$T/go" YGG_SEND_SETTLE=1 run "${a[@]}" approve run-1 proposal-gate "$T/ok.json"
check "an approval with a grounded answer is handed to ygg; with no code to look at it is not known to be taken, exit 3" bash -c '[ "$1" -eq 3 ] && grep -q "handed to ygg run approve" "$2" && grep -q "not known to be taken" "$3"' _ "$rc" "$T/out" "$T/err"
check "it returns before ygg ends (detached)" test ! -e "$T/done"
touch "$T/go"
check "and ygg goes on to its end after that" ends "$T/done"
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
check "and the log has the reason and its source" bash -c 'grep "ui-gate" "$1" | grep -q "\"reason\": {\"text\": \"Draw it again.\", \"source\""' _ "$LOG"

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

# The code of the stop that the answer is for: the one that the pack read. An older ygg prints none.
NOW=4f0c9a2e OLD=0badc0de
coded() { # CODE FILE: ok.json for the stop of that code
  python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["seen"]=sys.argv[2]; json.dump(d, open(sys.argv[3], "w"))' "$T/ok.json" "$1" "$2"
}
coded "$NOW" "$T/now.json"; coded "$OLD" "$T/old.json"
printf 'touch "%s"\nCLAUDE_CODE_OAUTH_TOKEN=%s\n' "$T/loaded" "$SECRET" >"$YGG_HOME/factory.env"
clean() { : >"$CALLS"; rm -f "$LOG" "$T/loaded" "$T/sent.json" "$T/status" "$T/state" "$T/done"; find "$P/.." -maxdepth 1 -name 'gate-send-*' -exec rm -r {} +; }
sending() { clean; FAKE_SEEN="${CODE-$NOW}" run "${a[@]}" "$@"; }
# exit 2 with TEXT; nothing is sent, logged, written or loaded, and the code of the stop is not printed
refused() { [ "$rc" -eq 2 ] && grep -q -F -- "$1" "$T/err" && [ ! -s "$CALLS" ] && [ ! -e "$LOG" ] && [ ! -e "$T/loaded" ] && [ -z "$(find "$P/.." -maxdepth 1 -name 'gate-send-*')" ] && hasnt "$NOW"; }
q='No `ygg gpu` command and no `--fix`'
CODE='' sending --wait 20 approve run-1 proposal-gate "$T/ok.json"
check "a ygg that prints no code gets no --seen, and the log has none" bash -c 'grep -q "ygg run approve .* run-1 proposal-gate --decisions" "$1" && ! grep -q -e --seen "$1" && grep -q proposal-gate "$2" && ! grep -q seen "$2"' _ "$CALLS" "$LOG"
sending --wait 20 approve run-1 proposal-gate "$T/now.json"
check "a file that holds the code of the stop is sent with it" grep -q -F "ygg run approve --project $P run-1 proposal-gate --seen $NOW --decisions" "$CALLS"
check "ygg's own file does not hold the code" bash -c '! grep -q seen "$1"' _ "$T/sent.json"
check "the log says which stop was answered" grep -q "\"seen\": \"$NOW\"" "$LOG"
sending --wait 20 --seen "$NOW" --cite docs/p.md --quote "$q" approve run-1 proposal-gate --note "Go on."
check "a note is sent with the code that --seen gives" grep -q -F "ygg run approve --project $P run-1 proposal-gate --seen $NOW --note Go on." "$CALLS"
check "and it is in the log" grep -q "\"seen\": \"$NOW\"" "$LOG"
sending --wait 20 --seen "$NOW" --cite docs/p.md --quote "$q" reject run-1 loop-gate --reason "Keep it out."
check "and so is a reason" grep -q -F "ygg run reject --project $P run-1 loop-gate --seen $NOW --reason Keep it out." "$CALLS"
sending approve run-1 proposal-gate "$T/ok.json"
check "the stop has a code and the file has none: refused, and the pack is named" refused "ygg-gate-pack.py"
sending --cite docs/p.md --quote "$q" reject run-1 loop-gate --reason "Keep it out."
check "the stop has a code and a reason came with none: refused, and the pack is named" refused "ygg-gate-pack.py"
sending approve run-1 proposal-gate "$T/old.json"
check "the answer is for an earlier stop: refused, and the pack is named" refused "ygg-gate-pack.py"
check "and it says that the answer is for another stop" bash -c 'grep -q "another stop" "$1"' _ "$T/err"
sending --seen "$OLD" --cite docs/p.md --quote "$q" approve run-1 proposal-gate --note "Go on."
check "and so with a note" refused "another stop"
sending --seen "$NOW" approve run-1 proposal-gate "$T/old.json"
check "--seen and a file that holds another code: refused" refused "two codes"
CODE='' sending approve run-1 proposal-gate "$T/now.json"
check "the answer has a code and ygg prints none for the run: refused" bash -c '[ "$1" -eq 2 ] && [ ! -s "$2" ] && [ ! -e "$3" ] && grep -q "ygg-gate-pack.py" "$4"' _ "$rc" "$CALLS" "$LOG" "$T/err"
sending approve run-1 proposal-gate "$T/bad.json"
check "an answer that is not grounded is still exit 1" bash -c '[ "$1" -eq 1 ] && [ ! -s "$2" ] && [ ! -e "$3" ]' _ "$rc" "$CALLS" "$LOG"
# From the pack to the send: the skeleton that the pack prints, filled in, is what the send takes.
mkdir -p "$P/.factory/runs/run-1/scratch/n/out"
printf '{"open_questions":[{"id":"q1","question":"May it stay?"}]}' >"$P/.factory/runs/run-1/scratch/n/out/d.json"
FAKE_SEEN="$NOW" python3 -I "$HERE/../ygg-gate-pack.py" --project "$P" --yggdrasil "$T" run-1 >"$T/pack.txt" 2>&1
sed -n '/^```json$/,/^```$/p' "$T/pack.txt" | sed '1d;$d' | python3 -I -c '
import json, sys
d = json.load(sys.stdin)
for e in d["decisions"]:
    e.update(text="No.", source={"file": "docs/p.md", "quote": sys.argv[1]})
json.dump(d, open(sys.argv[2], "w"))' "$q" "$T/filled.json"
sending --wait 20 --ids q1 approve run-1 proposal-gate "$T/filled.json"
check "the pack's skeleton, filled in, is sent with the code that the pack read" grep -q -F "run-1 proposal-gate --seen $NOW --decisions" "$CALLS"
CODE="$OLD" sending --ids q1 approve run-1 proposal-gate "$T/filled.json"
check "and is refused when the run waits at another stop by then" bash -c '[ "$1" -eq 2 ] && [ ! -s "$2" ] && [ ! -e "$3" ] && ! grep -q "$4" "$5"' _ "$rc" "$CALLS" "$LOG" "$OLD" "$T/err"
FAKE_SEEN_LATER="$OLD" sending --wait 20 approve run-1 proposal-gate "$T/now.json"
check "ygg prints another code from its second status on: the answer keeps its own" bash -c 'grep -q -F -e "run-1 proposal-gate --seen $2 --decisions" "$1" && ! grep -q "$3" "$1" "$4"' _ "$CALLS" "$NOW" "$OLD" "$LOG"
FAKE_SEEN_LATER="$OLD" sending --wait 20 --seen "$NOW" --cite docs/p.md --quote "$q" reject run-1 loop-gate --reason "Keep it out."
check "and so with a reason and --wait, and the new code is not printed" bash -c 'grep -q -F -e "run-1 loop-gate --seen $2 --reason" "$1" && ! grep -q "$3" "$1" "$4" "$5" "$6"' _ "$CALLS" "$NOW" "$OLD" "$LOG" "$T/out" "$T/err"
for f in old ok; do
  sending approve run-1 proposal-gate "$T/$f.json"
  check "the refusal says to start again, and that the stop may be one for a person ($f.json)" bash -c 'grep "start again" "$1" | grep -q "for a person"' _ "$T/err"
done

# What became of the answer is read from the run: does it still wait at the answer's code? The log holds facts: the
# answer, and the exit code of ygg once it ended, which outlives the script.
WHY="ygg: what run run-1 showed at this stop changed since: docs/spec.md. The answer was not given."
until_true() { local i=0; until "$@"; do [ "$i" -lt 600 ] || return 1; sleep 0.1; i=$((i + 1)); done; } # in a minute
exitfile() { find "$P/.." -maxdepth 1 -name 'gate-send-*.exit' | grep .; }
logged() { # N [CODE]: ygg's exit code N is kept, and in the log after the answer's line
  until_true exitfile >/dev/null && [ "$(cat "$(exitfile)")" = "$1" ] && [ "$(wc -l <"$LOG")" -eq 2 ] && ! grep -q refused "$LOG" &&
    grep -q '"answers"' <<<"$(head -n 1 "$LOG")" &&
    python3 -I -c 'import json,sys; d=json.loads(sys.argv[3]); sys.exit(0 if (d["run"], d["gate"], d.get("seen", ""), d["exit"]) == ("run-1", "proposal-gate", sys.argv[2], int(sys.argv[1])) and d["time"] and "answers" not in d else 1)' "$1" "${2-$NOW}" "$(tail -n 1 "$LOG")"
}
says() { grep -q -F -- "$1" "$T/out" "$T/err"; }
not_taken() { [ "$rc" -eq 2 ] && says "run run-1 did not take the answer" && ! says "took the answer" && [ "$(grep -c "^ygg run" "$CALLS")" -eq 1 ]; }
FAKE_TAKES=no FAKE_RC=2 FAKE_SAYS="$WHY" sending approve run-1 proposal-gate "$T/now.json"
check "ygg refuses and the run still waits at the code: not taken, exit 2" not_taken
check "with ygg's reason" says "$WHY"
check "and who records the stop again" bash -c 'grep "a person" "$1" | grep -q "ygg run resume run-1"' _ "$T/err"
check "the log has the answer, and the exit code of ygg" logged 2
FAKE_TAKES=no FAKE_RC=2 FAKE_LEAKS=1 FAKE_SAYS="ygg: read it with --seen $NOW, or seen: $OLD." sending approve run-1 proposal-gate "$T/now.json"
check "of ygg's output only its own last line is shown, with no code" bash -c 'grep -q "ygg: read it with --seen <code>, or seen: <code>." "$1" && ! grep -q -e "$3" -e "$4" -e "$5" "$1" "$2"' _ "$T/err" "$T/out" "$NOW" "$OLD" "$SECRET"
FAKE_TAKES=no FAKE_RC=2 FAKE_LEAKS=1 sending approve run-1 proposal-gate "$T/now.json"
check "and with no such line, only the path of the output" bash -c 'grep -q "gate-send-proposal-gate-.*[.]txt" "$1" && ! grep -q "saw" "$1" "$2"' _ "$T/err" "$T/out"
FAKE_TAKES=no sending approve run-1 proposal-gate "$T/now.json"
check "ygg ends with 0 and the run still waits at the code: not taken" not_taken
sending approve run-1 proposal-gate "$T/now.json"
check "the run no longer waits at the code: taken, exit 0" bash -c '[ "$1" -eq 0 ] && grep -q "run run-1 took the answer" "$2"' _ "$rc" "$T/out"
check "and the log has the exit code" logged 0
check "the process that starts ygg has no credential of the file" bash -c 'grep -q "credential set" "$1" && ! grep -q "its parent has it" "$1"' _ "$CALLS"
FAKE_TAKES="$OLD" FAKE_RC=3 sending approve run-1 proposal-gate "$T/now.json"
check "and so when it waits at its next stop, whose code is not printed" bash -c '[ "$1" -eq 0 ] && grep -q "run run-1 took the answer" "$2" && ! grep -q "$4" "$2" "$3"' _ "$rc" "$T/out" "$T/err" "$OLD"
until_true exitfile >/dev/null; rm -f "$T/go"; FAKE_HOLD="$T/go" FAKE_RC=2 sending approve run-1 proposal-gate "$T/now.json"
check "the answer is taken and ygg runs on: the script says so and ends" bash -c '[ "$1" -eq 0 ] && grep -q "run run-1 took the answer" "$2" && [ ! -e "$3" ]' _ "$rc" "$T/out" "$T/done"
touch "$T/go"
check "a crash of ygg after that, with 2: the log has the 2, and nothing says that the answer was refused" logged 2
rm -f "$T/go"; FAKE_HOLD="$T/go" FAKE_TAKES=no YGG_SEND_SETTLE=1 sending approve run-1 proposal-gate "$T/now.json"
check "the limit passes: exit 3, not known to be taken, with where to look, and nobody reports it as answered" bash -c '[ "$1" -eq 3 ] && grep "handed to ygg, but not known to be taken" "$2" | grep "gate-send-proposal-gate-.*[.]exit" | grep "ygg view status run-1" | grep -q "do not report it as answered until then"' _ "$rc" "$T/err"
touch "$T/go"; check "and ygg goes on to its end" logged 0
rm -f "$T/go"; { sleep 3; touch "$T/go"; } &
FAKE_HOLD="$T/go" FAKE_TAKES=no FAKE_RC=2 FAKE_SAYS="$WHY" YGG_SEND_SETTLE=1 sending --wait 60 approve run-1 proposal-gate "$T/now.json"
check "a refusal that comes only during --wait: not taken" not_taken
FAKE_BLOCKS=1 FAKE_TAKES=no sending approve run-1 proposal-gate "$T/now.json"
check "ygg ended and its exit code is lost: not known, exit 3" bash -c '[ "$1" -eq 3 ] && grep -q "not known to be taken" "$2"' _ "$rc" "$T/err"
FAKE_STATUS_ERR_LATER="the disk is full" sending approve run-1 proposal-gate "$T/now.json"
check "the status fails once the answer is handed over: not known, exit 3, and no claim" bash -c '[ "$1" -eq 3 ] && grep -q "not known to be taken" "$2" && ! grep -q "took the answer" "$2" "$3"' _ "$rc" "$T/err" "$T/out"
# With a ygg that prints no code, the exit code decides, or that the run is no longer stopped.
rm -f "$T/go"; CODE='' FAKE_HOLD="$T/go" FAKE_TAKES=running YGG_SEND_SETTLE=20 sending approve run-1 proposal-gate "$T/ok.json"
check "no code, and the run is no longer stopped: taken, while ygg runs on" bash -c '[ "$1" -eq 0 ] && grep -q "took the answer" "$2" && [ ! -e "$3" ]' _ "$rc" "$T/out" "$T/done"
touch "$T/go"; until_true exitfile >/dev/null
CODE='' FAKE_RC=2 FAKE_SAYS="ygg: run run-1 was stopped by an older ygg" sending approve run-1 proposal-gate "$T/ok.json"
check "no code, and ygg ends with 2: not taken" not_taken
check "and the log has it, with no code" logged 2 ''
CODE='' FAKE_RC=3 sending approve run-1 proposal-gate "$T/ok.json"
check "no code, and ygg ends with 3: taken" bash -c '[ "$1" -eq 0 ] && grep -q "took the answer" "$2"' _ "$rc" "$T/out"

# The script in the background, in a process group of its own, and a ygg that runs until go is there. group: its leader.
background() { clean; rm -f "$T/go"; FAKE_HOLD="$T/go" FAKE_SEEN="$NOW" setsid "$S" "${a[@]}" "$@" >"$T/out" 2>"$T/err" & group=$!; }
at_ygg() { grep -q "^ygg run" "$CALLS"; }
for sig in KILL HUP; do
  FAKE_TAKES=no FAKE_RC=3 background approve run-1 proposal-gate "$T/now.json"
  until_true at_ygg
  check "what is handed over is said before the wait ($sig)" bash -c 'grep "handed to ygg run approve" "$1" | grep "output in " | grep -q "logged in "' _ "$T/out"
  kill "-$sig" -- "-$group"; wait "$group" 2>/dev/null
  touch "$T/go"
  check "the script's process group ends by $sig while it waits: ygg runs on to its end, and its exit code is kept" logged 3
done
FAKE_TAKES=no background approve run-1 proposal-gate "$T/now.json"
until_true at_ygg
number="$(sed -n 's/.*(process \([0-9][0-9]*\)).*/\1/p' "$T/out")"
[ -z "$number" ] || kill -TERM "$number"
[ -n "$number" ] || touch "$T/go"
wait "$group"; rc=$?
check "a TERM to the number that is printed reaches ygg" grep -q "ygg got TERM" "$CALLS"
check "and its exit code is kept" logged 7
check "and the answer was not taken" bash -c '[ "$1" -eq 2 ]' _ "$rc"

# The credentials file is loaded in the process that becomes ygg.
printf 'sleep 4\nCLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" >"$YGG_HOME/factory.env"
FAKE_LATE=1 YGG_SEND_SETTLE=4 sending approve run-1 proposal-gate "$T/now.json"
check "a slow load of the credentials file does not count for the limit" bash -c '[ "$1" -eq 0 ] && grep -q "took the answer" "$2"' _ "$rc" "$T/out"
until_true exitfile >/dev/null
printf 'i=0; while [ ! -e "%s" ] && [ "$i" -lt 600 ]; do sleep 0.1; i=$((i + 1)); done\nCLAUDE_CODE_OAUTH_TOKEN=%s\n' "$T/load" "$SECRET" >"$YGG_HOME/factory.env"
YGG_SEND_LOAD=2 sending approve run-1 proposal-gate "$T/now.json"
check "the credentials file hangs, so ygg never starts: the script ends, with not known, exit 3" bash -c '[ "$1" -eq 3 ] && grep -q "not known to be taken" "$2" && [ ! -s "$3" ]' _ "$rc" "$T/err" "$CALLS"
touch "$T/load"; check "and ygg starts when it is loaded after all" logged 0
rm -f "$T/load"
FAKE_TAKES=no FAKE_RC=2 background approve run-1 proposal-gate "$T/now.json"
until_true grep -q "handed to ygg" "$T/out"
echo "$OLD" >"$T/state"; n="$(wc -l <"$T/status")"
asked_again() { [ "$(wc -l <"$T/status")" -gt "$((n + 1))" ]; }
until_true asked_again; touch "$T/load"; until_true at_ygg; sleep 2; touch "$T/go"; wait "$group"; rc=$?
check "another answer came first: ygg ended with 2 and the run is elsewhere, exit 2, and no claim" bash -c '[ "$1" -eq 2 ] && grep "exit code 2" "$2" | grep "no longer waits" | grep -q "start again" && ! grep -q -e "took the answer" -e "$4" "$2" "$3"' _ "$rc" "$T/err" "$T/out" "$OLD"
for c in "CLAUDE_CODE_OAUTH_TOKEN=$SECRET (" "exit 0"; do
  printf '%s\n' "$c" >"$YGG_HOME/factory.env"
  sending approve run-1 proposal-gate "$T/now.json"
  check "a credentials file that cannot be loaded (${c%%[= ]*}): not taken, ygg is not started, the file is named" bash -c '[ "$1" -eq 2 ] && ! grep -q "^ygg run" "$2" && grep "did not take the answer" "$3" | grep -q -F -- "$4" && ! grep -q -F -- "$5" "$3" "$6"' _ "$rc" "$CALLS" "$T/err" "$YGG_HOME/factory.env" "$SECRET" "$T/out"
  check "and the log says so" bash -c 'tail -n 1 "$1" | grep "\"exit\": 99" | grep -q "credentials file could not be loaded"' _ "$LOG"
done
YGG_SEND_SETTLE=soon sending approve run-1 proposal-gate "$T/now.json"
check "a YGG_SEND_SETTLE that is no number is refused" bash -c '[ "$1" -eq 2 ] && [ ! -s "$2" ] && [ ! -e "$3" ]' _ "$rc" "$CALLS" "$LOG"
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" >"$YGG_HOME/factory.env"

rm -f "$YGG_HOME/factory.env" "$T/state"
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

check "no run is started or answered with a terminal on standard input" stdin_none
[ -n "${SHARD:-}" ] || check "and the runs this test is about were made: approve reject" stdin_none approve reject
check "and no --no-wait is among the arguments" bash -c '! grep -q -F -- --no-wait "$1"' _ "$CALLS"
exit "$fail"
