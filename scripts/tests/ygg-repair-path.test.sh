#!/usr/bin/env bash
# Tests for ygg-repair-path.sh, a thin wrapper of `ygg view metrics --ledger` (B-522, B-523).
#   scripts/tests/ygg-repair-path.test.sh
# Whether a ledger shows one finding raised, fixed and closed is tested in odin; here a fake ygg stands in for it and
# the script is checked for what it hands over, what it keeps and the exit code it passes on.
# shellcheck disable=SC2329 # check calls has and hasnt by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
run() { "$S/ygg-repair-path.sh" "$@" >"$T/out" 2>&1; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }

# A fake ygg: records its arguments, prints the cost lines and then FAKE_VERDICT, and exits FAKE_RC.
cat >"$T/fake-ygg" <<'F'
#!/usr/bin/env bash
echo "$*" >"$FAKE_YGG_ARGS"
echo "ygg-cost: cost \$0.5000"
[ -z "${FAKE_VERDICT:-}" ] || echo "$FAKE_VERDICT"
exit "${FAKE_RC:-0}"
F
chmod +x "$T/fake-ygg"
export YGG_CMD="$T/fake-ygg" FAKE_YGG_ARGS="$T/args"
echo '{"event":"run_started"}' >"$T/l.jsonl"

FAKE_RC=0 FAKE_VERDICT="repair path: finding raised, fixed, closed (finding F1 from review)" run "$T/l.jsonl"
check "the whole path exits 0" test "$rc" -eq 0
check "it prints ygg's verdict" has "repair path: finding raised, fixed, closed (finding F1 from review)"
check "it leaves the cost lines out" hasnt "ygg-cost"
check "it hands ygg the ledger" test "$(cat "$T/args")" = "view metrics --ledger $T/l.jsonl"

FAKE_RC=1 FAKE_VERDICT="repair path: missing step raised: no finding_raised line" run "$T/l.jsonl"
check "a path not taken exits 1 and says the step" test "$rc" -eq 1
check "and prints the verdict" has "repair path: missing step raised"

FAKE_RC=1 FAKE_VERDICT="" run "$T/l.jsonl"
check "ygg with no verdict is a refusal" test "$rc" -eq 2

run "$T/none.jsonl"
check "a missing ledger is refused" test "$rc" -eq 2
run
check "no argument is refused" test "$rc" -eq 2

exit "$fail"
