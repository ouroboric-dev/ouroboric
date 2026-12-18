#!/usr/bin/env bash
# Tests the /experiment skill: it names only scripts that exist, no operator path, and the steps in order.
#   scripts/tests/skills-experiment.test.sh
# shellcheck disable=SC2329  # the functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SKILL="$ROOT/.claude/skills/experiment/SKILL.md"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
check "the skill is there with a name and a description" bash -c "head -5 '$SKILL' | grep -q '^name: experiment' && head -5 '$SKILL' | grep -q '^description: '"
missing() {
  local n=0 s
  while IFS= read -r s; do [ -e "$ROOT/$s" ] || { echo "no such script: $s"; n=1; }; done < <(grep -oE 'scripts/[A-Za-z0-9_./-]+\.(py|sh)' "$SKILL" | sort -u)
  return "$n"
}
check "every script it names exists" missing
no_operator() { ! grep -qE "/home/|/Users/|C:\\\\|\\\$HOME|~/" "$SKILL"; }
check "it names no home path" no_operator
order() {
  local last=0 w n
  for w in "experiment.py plan" "experiment-smoke.py" "experiment.py run" "experiment.py report" "experiment.py diagnose" "experiment-retro-copy.py" "experiment-record.py --mimir"; do
    n="$(grep -n -m1 -F -- "$w" "$SKILL" | cut -d: -f1)"
    [ -n "$n" ] && [ "$n" -gt "$last" ] || { echo "out of order or missing: $w"; return 1; }
    last="$n"
  done
}
check "the steps come in order: plan, smoke, run, report, diagnose, retro copy, record" order
check "it says where to ask the operator" grep -q "Ask the operator" "$SKILL"
exit "$fail"
