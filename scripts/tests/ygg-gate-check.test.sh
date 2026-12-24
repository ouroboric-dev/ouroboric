#!/usr/bin/env bash
# Tests for ygg-gate-check.py: every answer to a gate carries a quote of an accepted artifact, or says a human must answer.
#   scripts/tests/ygg-gate-check.test.sh
# shellcheck disable=SC2016,SC2329 # backticks in JSON are literal; check calls has by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../ygg-gate-check.py"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out" "$T/err"; fi; }
run() { python3 -I "$S" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
has() { grep -q -F -- "$1" "$T/out" "$T/err"; }

mkdir -p "$T/root/docs"
cat >"$T/root/docs/proposal.md" <<'E2'
# A proposal

`ygg-gpu.sh` maps to `ygg doctor --gpu` (the check) and `ygg models setup` (the repair). No `ygg gpu` command and
no `--fix`. Nothing else is said of it here.
E2
dec() { printf '%s' "$1" >"$T/d.json"; }
Q1='"source":{"file":"docs/proposal.md","quote":"No `ygg gpu` command and no `--fix`"}'

dec '{"decisions":[{"id":"q1","text":"No ygg gpu.",'"$Q1"'}]}'
run --root "$T/root" "$T/d.json"
check "an answer with a quote found in its file passes" test "$rc" -eq 0
dec '{"decisions":[{"id":"q1","text":"No ygg gpu.","source":{"file":"docs/proposal.md","quote":"No `ygg gpu` command\nand   no `--fix`"}}]}'
run --root "$T/root" "$T/d.json"
check "a quote matches across a line break and spaces, as markdown wraps lines" test "$rc" -eq 0
dec '{"decisions":[{"id":"q1","text":"No ygg gpu.","source":{"file":"docs/proposal.md","quote":"A command that the file does not say"}}]}'
run --root "$T/root" "$T/d.json"
check "a quote that is not in the file is refused, exit 1" test "$rc" -eq 1
check "and the finding names the id" has "q1"
dec '{"decisions":[{"id":"q1","text":"x","source":{"file":"docs/missing.md","quote":"No `ygg gpu` command and no `--fix`"}}]}'
run --root "$T/root" "$T/d.json"
check "a file that does not exist is refused, exit 1" test "$rc" -eq 1
dec '{"decisions":[{"id":"q1","text":"x","source":{"file":"../outside.md","quote":"No `ygg gpu` command and no `--fix`"}}]}'
run --root "$T/root" "$T/d.json"
check "a file outside the root is refused, exit 1" test "$rc" -eq 1
dec '{"decisions":[{"id":"q1","text":"x","source":{"file":"docs/proposal.md","quote":"No"}}]}'
run --root "$T/root" "$T/d.json"
check "a quote too short to prove anything is refused" test "$rc" -eq 1
dec '{"decisions":[{"id":"q1","text":"x"}]}'
run --root "$T/root" "$T/d.json"
check "an answer with no source and no needs-human is refused" test "$rc" -eq 1
dec '{"decisions":[{"id":"q1","text":"x",'"$Q1"',"needs-human":true}]}'
run --root "$T/root" "$T/d.json"
check "an answer with both is refused" test "$rc" -eq 1
dec '{"decisions":[{"id":"q1","text":"x",'"$Q1"'},{"id":"q2","text":"y","needs-human":true}]}'
run --root "$T/root" "$T/d.json"
check "needs-human fails the check, exit 1" test "$rc" -eq 1
check "and names the question a person must answer" has "q2"
dec '{"decisions":[{"id":"q1","text":"x",'"$Q1"'},{"id":"q1","text":"y",'"$Q1"'}]}'
run --root "$T/root" "$T/d.json"
check "a repeated id is refused" test "$rc" -eq 1
dec '{"decisions":[{"id":"q1","text":"x",'"$Q1"'}]}'
run --root "$T/root" --ids q1,q2 "$T/d.json"
check "--ids: a question with no answer is refused, and named" bash -c '[ "$1" -eq 1 ] && grep -q q2 "$2"' _ "$rc" "$T/err"
run --root "$T/root" --ids q1 "$T/d.json"
check "--ids: all answered passes" test "$rc" -eq 0
run --root "$T/root" --strip "$T/for-ygg.json" "$T/d.json"
only_id_and_text() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d == {"decisions": [{"id": "q1", "text": "x"}]} else 1)' "$1"; }
check "--strip writes the file ygg takes: only id and text" bash -c '[ "$1" -eq 0 ]' _ "$rc"
check "and that file holds only id and text" only_id_and_text "$T/for-ygg.json"
dec '{"decisions":[{"id":"q1","text":"x","source":{"file":"docs/proposal.md","quote":"not there at all in the file"}}]}'
rm -f "$T/stripped2.json"
run --root "$T/root" --strip "$T/stripped2.json" "$T/d.json"
check "--strip writes nothing when the check fails" bash -c '[ "$1" -eq 1 ] && [ ! -e "$2" ]' _ "$rc" "$T/stripped2.json"
R1='"decisions":[{"id":"q1","text":"No ygg gpu.",'"$Q1"'}]'
dec '{"reason":"Keep it out.","reason-source":{"file":"docs/proposal.md","quote":"No `ygg gpu` command and no `--fix`"},'"$R1"'}'
run --root "$T/root" --strip "$T/reason.json" "$T/d.json"
check "a rejection's reason with a quote passes" test "$rc" -eq 0
check "--strip keeps the reason, without its source" python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d == {"decisions": [{"id": "q1", "text": "No ygg gpu."}], "reason": "Keep it out."} else 1)' "$T/reason.json"
dec '{"reason":"Keep it out.",'"$R1"'}'
run --root "$T/root" "$T/d.json"
check "a reason with no source is a finding, exit 1" bash -c '[ "$1" -eq 1 ] && grep -q "reason: has no source" "$2"' _ "$rc" "$T/err"
dec '{"reason":"Keep it out.","reason-source":{"file":"docs/proposal.md","quote":"not there at all in the file"},'"$R1"'}'
run --root "$T/root" "$T/d.json"
check "a reason whose quote is not in its file is a finding, exit 1" test "$rc" -eq 1
dec '{"reason":" ",'"$R1"'}'
run --root "$T/root" "$T/d.json"
check "an empty reason is a finding, exit 1" test "$rc" -eq 1
printf 'not json' >"$T/d.json"
run --root "$T/root" "$T/d.json"
check "a file that is not JSON is refused, exit 2" test "$rc" -eq 2
run --root "$T/root" "$T/none.json"
check "a missing file is refused, exit 2" test "$rc" -eq 2
run
check "no argument is a usage error, exit 2" test "$rc" -eq 2

exit "$fail"
