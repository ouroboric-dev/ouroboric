#!/usr/bin/env bash
# Tests for experiment_plan.py.   scripts/tests/experiment-plan.test.sh
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
# py <code> [args]: python with experiment_spec as es and experiment_plan as ep; the fixture is argument 1.
py() {
  local code="$1"; shift
  uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "import sys; sys.path.insert(0, sys.argv.pop(1)); import experiment_spec as es, experiment_plan as ep
$code" "$SCRIPTS" "$@"
}
sed -E 's/^mode: fast/mode: full/' "$FIX" > "$T/full.yaml"
sed -E 's/^mode: fast/mode: full/; s/^seed: .*/seed: 7/' "$FIX" > "$T/full-seed7.yaml"

check "the same spec gives the same order twice" py '
s = es.load_spec(sys.argv[1]); assert ep.plan_cells(s) == ep.plan_cells(s)' "$FIX"
check "a different seed gives another order" py '
a = ep.plan_cells(es.load_spec(sys.argv[1])); b = ep.plan_cells(es.load_spec(sys.argv[2]))
assert [c.arm for c in a] != [c.arm for c in b]' "$T/full.yaml" "$T/full-seed7.yaml"
check "fast mode is one block with every arm once" py '
cells = ep.plan_cells(es.load_spec(sys.argv[1]))
assert sorted(c.arm for c in cells) == ["baseline", "iq3-100k", "iq3-256k", "iq3-512k"], cells
assert [c.position for c in cells] == [0, 1, 2, 3] and {c.repeat for c in cells} == {0}' "$FIX"
check "full mode has a block per repeat, and the baseline is in all six" py '
cells = ep.plan_cells(es.load_spec(sys.argv[1]))
assert len(cells) == 6 + 3 * 3, len(cells)
assert sorted(c.repeat for c in cells if c.arm == "baseline") == [0, 1, 2, 3, 4, 5]
assert sorted(c.repeat for c in cells if c.arm == "iq3-256k") == [0, 1, 2]
for r in range(3):
    assert sorted(c.arm for c in cells if c.repeat == r) == ["baseline", "iq3-100k", "iq3-256k", "iq3-512k"]
assert [c.position for c in cells] == list(range(len(cells)))
assert [c.repeat for c in cells] == sorted(c.repeat for c in cells), "a block must finish before the next begins"' "$T/full.yaml"
check "a reused baseline is left out and the others keep their relative order" py '
s = es.load_spec(sys.argv[1])
full = [c for c in ep.plan_cells(s) if c.arm != "baseline"]
cut = ep.plan_cells(s, reuse=frozenset({"baseline"}))
assert [(c.arm, c.repeat) for c in cut] == [(c.arm, c.repeat) for c in full]
assert [c.position for c in cut] == list(range(len(cut)))' "$T/full.yaml"
exit "$fail"
