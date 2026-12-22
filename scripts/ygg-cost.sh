#!/usr/bin/env bash
# Print what one ygg run spent, read from its ledger.
#   ygg-cost.sh LEDGER [FACTORY_YAML]
# A thin wrapper of `ygg view metrics --ledger LEDGER [--config FACTORY_YAML]` (B-522, B-523): ygg adds up every ledger
# line that carries a session's usage (the run's own totals repeat the sessions and are left out), marks a cost the
# adapter estimated, and with a config prints the per_run cap beside the spend. ygg also prints the repair-path verdict
# of the ledger and exits 1 when no finding took the path; this script keeps the cost lines only, and exits 0 when it
# found them. YGG_CMD names ygg (default: the one on PATH). The ledger holds no credential; this script reads nothing else.
set -euo pipefail
[ $# -ge 1 ] && [ $# -le 2 ] || { echo "usage: ygg-cost.sh LEDGER [FACTORY_YAML]" >&2; exit 2; }
[ -f "$1" ] || { echo "ygg-cost: no ledger at $1" >&2; exit 2; }
args=(view metrics --ledger "$1")
if [ $# -eq 2 ] && [ -f "$2" ]; then args+=(--config "$2"); fi
# shellcheck disable=SC2086 # YGG_CMD may be several words
out="$(${YGG_CMD:-ygg} "${args[@]}" 2>&1 || true)"
lines="$(printf '%s\n' "$out" | grep '^ygg-cost:' || true)"
[ -n "$lines" ] || { echo "ygg-cost: ygg could not read the cost: $out" >&2; exit 1; }
printf '%s\n' "$lines"
