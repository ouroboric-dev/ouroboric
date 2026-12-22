#!/usr/bin/env bash
# Tests for ygg-gate-pack.py: what an agent needs to answer a gate, gathered and not decided.
#   scripts/tests/ygg-gate-pack.test.sh
# A made-up work folder (brief, project with a run, its gate and its design questions), a made-up folder of documents
# and a fake ygg (YGG_CMD) that prints a `ygg view status` stand in for the real ones.
# shellcheck disable=SC2016,SC2329 # backticks in the text are literal; check calls has and hasnt by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../ygg-gate-pack.py"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out" "$T/err"; fi; }
run() { python3 -I "$S" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }

W="$T/work/backlog-B-9-abc"; R=run-1
mkdir -p "$W/project/.factory/runs/$R/gates" "$W/project/.factory/runs/$R/scratch/proposal/out" "$T/docs/2-engineering/changes/c1"
cat >"$T/docs/2-engineering/changes/c1/proposal.md" <<'E2'
# The proposal
| `ygg-gpu.sh` | `ygg doctor --gpu` (the check) | No `ygg gpu` command and no `--fix`. |
The word zebra is not here.
E2
printf '# Backlog\n' >"$T/docs/2-engineering/backlog.md"
cat >"$W/brief.md" <<'E2'
# Change request from backlog item B-9: undo it

## The backlog item

- **Problem:** the accepted change [the commands](changes/c1/proposal.md) says no `ygg gpu`. See also [a gone one](changes/gone.md).
E2
printf '## What happened\n\n- proposal (agent): it asks q1.\n\n## Decide\n\n    ygg run approve\n' >"$W/project/.factory/runs/$R/gates/proposal-gate-1.md"
printf '## What happened\n\n- an older gate\n' >"$W/project/.factory/runs/$R/gates/proposal-gate-0.md"
cat >"$W/project/.factory/runs/$R/scratch/proposal/out/proposal.json" <<'E2'
{"title":"t","open_questions":[{"id":"q1","question":"May `ygg gpu` stay? And `ygg doctor --gpu`?","who_can_answer":"owner"},{"id":"q2","question":"Where does zebra go?"}]}
E2
printf '{"decisions":[{"id":"owner-q1","text":"An earlier answer."}]}' >"$T/work/decisions-old.json"
mkdir -p "$T/bin"
cat >"$T/bin/ygg" <<'E2'
#!/bin/sh
echo "run:      run-1"; echo "status:   stopped"; echo "waiting:  proposal-gate (design)"
E2
chmod +x "$T/bin/ygg"
export YGG_CMD="$T/bin/ygg"
args=(--project "$W/project" --yggdrasil "$T" "$R")

run "${args[@]}"
check "the pack exits 0" test "$rc" -eq 0
check "it says what the run waits at" has "waiting:  proposal-gate (design)"
check "it prints the latest numbered gate file's account" has "it asks q1"
check "and not an older one" hasnt "an older gate"
check "it lists the open questions with their ids" has "q1: May \`ygg gpu\` stay?"
check "the second question too" has "q2: Where does zebra go?"
check "it prints the backlog item the brief holds" has "the accepted change [the commands]"
check "it lists the governing artifact a link names, found" has "changes/c1/proposal.md"
check "and one that is not there, as missing" bash -c 'grep -q -i "missing.*changes/gone.md\|changes/gone.md.*missing" "$1"' _ "$T/out"
check "a backticked term of a question is searched in the artifacts, with line numbers" bash -c 'grep -q -F "No \`ygg gpu\` command" "$1" && grep -q -E ":2:" "$1"' _ "$T/out"
check "a question whose terms are in no artifact says so" has "q2: no line of the artifacts holds its terms"
check "an earlier decisions file is listed" has "decisions-old.json"
check "a skeleton of the decisions file is printed, one entry per question" bash -c 'grep -q "\"id\": \"q1\"" "$1" && grep -q "\"id\": \"q2\"" "$1" && grep -q "\"quote\"" "$1"' _ "$T/out"
check "the pack names the rule: no accepted artifact, no answer" has "needs-human"

run --project "$W/project" --yggdrasil "$T" nope
check "a run that does not exist is refused, exit 2" test "$rc" -eq 2
run --project "$T/nowhere" --yggdrasil "$T" "$R"
check "a project that does not exist is refused, exit 2" test "$rc" -eq 2
run
check "no argument is a usage error, exit 2" test "$rc" -eq 2
rm "$W/brief.md"
run "${args[@]}"
check "a work folder with no brief still gives the gate and the questions" bash -c '[ "$1" -eq 0 ] && grep -q "it asks q1" "$2"' _ "$rc" "$T/out"

exit "$fail"
