#!/usr/bin/env bash
# Say whether one ygg run used the repair path of a loop, read from its ledger (B-109).
#   ygg-repair-path.sh LEDGER
# A thin wrapper of `ygg view metrics --ledger LEDGER` (B-522, B-523). The repair path is three steps, in this order in
# the ledger: a finding raised on the loop's node, an implementer session of that node finished after it, and the
# finding closed by its source after that. ygg prints one line, "repair path: finding raised, fixed, closed (...)" or
# "repair path: missing step STEP: ...", for the finding that came furthest. This script keeps those lines, leaves out
# the cost lines ygg prints beside them, and exits as ygg does: 0 when one finding took the whole path, 1 when none
# did, 2 for a refusal. YGG_CMD names ygg (default: the one on PATH). The ledger holds no credential; this script reads
# nothing else.
set -euo pipefail
[ $# -eq 1 ] || { echo "usage: ygg-repair-path.sh LEDGER" >&2; exit 2; }
[ -f "$1" ] || { echo "ygg-repair-path: no ledger at $1" >&2; exit 2; }
rc=0
# shellcheck disable=SC2086 # YGG_CMD may be several words
out="$(${YGG_CMD:-ygg} view metrics --ledger "$1" 2>&1)" || rc=$?
lines="$(printf '%s\n' "$out" | grep '^repair path:' || true)"
[ -n "$lines" ] || { echo "ygg-repair-path: ygg could not read the ledger: $out" >&2; exit 2; }
printf '%s\n' "$lines"
exit "$rc"
