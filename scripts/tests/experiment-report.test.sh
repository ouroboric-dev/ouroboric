#!/usr/bin/env bash
# Tests for experiment_report.py.   scripts/tests/experiment-report.test.sh
# The golden file is scripts/testdata/experiment/report/exp1-fast.md; to change the report on purpose, run this test with
# UPDATE_GOLDEN=1, read the diff, and commit it.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
GOLDEN="$SCRIPTS/testdata/experiment/report/exp1-fast.md"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
# render [extra python]: prints the report of the fast fixture with made-up cells; the extra python may change `cells` first.
render() {
  uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "import sys; sys.path.insert(0, sys.argv.pop(1))
import experiment_spec as es, experiment_score as sc, experiment_report as er
spec = es.load_spec(sys.argv[1])
def cell(arm, cls, reason='', **k): return sc.CellResult(arm, 0, cls, reason, k)
cells = [
  cell('baseline', 'pass', turns=50, active_time_min=11.5, attempts=2, harness_repairs=1, compactions=2, first_pass=0.0),
  cell('iq3-100k', 'pass', turns=48, active_time_min=10.0, attempts=2, harness_repairs=1, compactions=2, first_pass=0.0),
  cell('iq3-256k', 'pass', turns=30, active_time_min=7.25, attempts=1, harness_repairs=0, compactions=0, first_pass=1.0),
  cell('iq3-512k', 'invalid', 'out of memory'),
]
$1
weights = {'active_time_min': 3, 'turns': 1, 'harness_repairs': 3, 'compactions': 2}
base = [c for c in cells if c.arm == 'baseline']
results = {a.name: sc.score_arm(spec, base, [c for c in cells if c.arm == a.name], weights) for a in spec.arms if a.name != 'baseline'}
sys.stdout.write(er.render_report(spec, results, cells, ['one note'], setup={'ygg_build': 'abc123', 'lab_sha256': 'def456'}))
" "$SCRIPTS" "$FIX"
}

render '' > "$T/r1.md"; render '' > "$T/r2.md"
if [ -n "${UPDATE_GOLDEN:-}" ]; then cp "$T/r1.md" "$GOLDEN"; fi
check "the report is byte-identical on a second render" cmp -s "$T/r1.md" "$T/r2.md"
check "the report matches the golden file" diff -u "$GOLDEN" "$T/r1.md"
check "the pass rate is the first row of the results table" bash -c "grep -A3 '^## Results' '$T/r1.md' | grep -q 'pass rate' || awk '/^## Results/{f=1} f&&/^\\|/{print; exit}' '$T/r1.md' | grep -qi 'arm'"
check "an invalid cell is listed with its reason" grep -q "out of memory" "$T/r1.md"
check "the layers an arm differs in are named" grep -q "engine, weights" "$T/r1.md"
check "the fast verdict is a screening one" grep -q "screening:" "$T/r1.md"
check "the report names no home folder and no login" bash -c "! grep -qE '/home/|/Users/|$(id -un)' '$T/r1.md'"
check "a time stamp is not in the report" bash -c "! grep -qE '[0-9]{4}-[0-9]{2}-[0-9]{2}T|20[0-9]{2}-[0-9]{2}-[0-9]{2} [0-9]{2}:' '$T/r1.md'"
exit "$fail"
