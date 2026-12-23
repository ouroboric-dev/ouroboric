#!/usr/bin/env bash
# B-538: no live script, skill or AGENTS.md calls an old ygg command name: the aliases are gone (B-539). Dated plans,
# specs and the journal are history and are not read. Run from anywhere; exits 1 and names each hit.
set -u
cd "$(dirname "$0")/../.." || exit 2
old='\bygg (runs rm|starter|pin|deps|workspace|resume|approve|reject|retry|review|grade|score|record|report|status|metrics|board)\b'
hits=$(grep -rnE "$old" scripts .claude AGENTS.md --include='*.sh' --include='*.py' --include='*.md' --include='*.yaml' \
  | grep -v '^scripts/tests/old-command-names.test.sh' || true)
args=$(grep -rnE '\$\{ygg_arr\[@\]\}"? +"?(resume|approve|reject|retry|review|grade|score|record|report|status|metrics|board)\b' scripts \
  --include='*.sh' --include='*.py' || true)
# The array of a quoted command followed directly by a verb, as in `$(q "${ygg_arr[@]}")score` (a line a script prints for the
# operator to paste: ygg-proof-run.sh had one).
joined=$(grep -rnE '\[@\]\}"\)(resume|approve|reject|retry|review|grade|score|record|report|status|metrics|board)\b' scripts \
  --include='*.sh' --include='*.py' | grep -v '^scripts/tests/old-command-names.test.sh' || true)
args="$args$joined"
if [ -n "$hits$args" ]; then echo "FAIL a script or guide calls an old ygg command name:"; printf '%s\n%s\n' "$hits" "$args" | grep . | cut -c1-160; exit 1; fi
echo "ok   no script or guide calls an old ygg command name"
