#!/usr/bin/env bash
# Tests for experiment.py (plan, score, report, extend, run).   scripts/tests/experiment-cli.test.sh
# The cells are written with the fake engine of experiment-run.test.sh, then the CLI reads them.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
M="$SCRIPTS/testdata/experiment/metrics"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
EXP() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment.py" "$@"; }
printf 'active_time_min: 3\nturns: 1\nharness_repairs: 3\n' > "$T/weights.yaml"
W="$(sha256sum "$T/weights.yaml" | cut -d' ' -f1)"
sed -E "s/^weights_sha256: .*/weights_sha256: \"$W\"/" "$FIX" > "$T/spec.yaml"
# cells <out> [failing-arm]: run the fake engine over the spec; the failing arm hits the time cap.
cells() {
  uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "
import sys, json, pathlib; sys.path.insert(0, sys.argv[1])
import experiment_spec as es, experiment_run as er
class E:
    def env(self): return {'ygg_build': 'b1', 'lab_sha256': 'l', 'reviewer': 'r'}
    def load(self, entry): return (True, '', 1.0)
    def run_cell(self, spec, arm, cell, project):
        return er.Outcome('r-' + arm.name, 'time cap' if arm.name == sys.argv[4] else None, json.load(open(sys.argv[2] + '/pass.json')), 'f' * 64, 0, 1, 'b1', 'leaf-T001')
spec = es.load_spec(sys.argv[3] + '/spec.yaml'); er.run_experiment(spec, sys.argv[3] + '/spec.yaml', E(), pathlib.Path(sys.argv[5]), reuse='no')
" "$SCRIPTS" "$M" "$T" "${2:-none}" "$1"
}

out="$(EXP plan --spec "$T/spec.yaml")"
check "plan prints one line per cell, in order, with the arm and the repeat" bash -c "[ \$(printf '%s\n' '$out' | wc -l) -eq 4 ] && printf '%s\n' '$out' | grep -qE '^0 +[a-z0-9-]+ +0\$' && printf '%s\n' '$out' | grep -q baseline"
cells "$T/o1"
EXP report --spec "$T/spec.yaml" --out "$T/o1" --weights "$T/weights.yaml" > "$T/report.out" 2>&1; rc=$?
check "report writes report.md in the folder and exits 0" bash -c "[ $rc -eq 0 ] && test -s '$T/o1/report.md' && grep -q 'screening:' '$T/o1/report.md'"
check "report.md names the weights hash of the spec" grep -q "${W:0:12}" "$T/o1/report.md"
printf 'turns: 9\n' > "$T/other-weights.yaml"
EXP report --spec "$T/spec.yaml" --out "$T/o1" --weights "$T/other-weights.yaml" > "$T/w.out" 2>&1; rc=$?
check "a weights file whose hash is not the spec's is refused" bash -c "[ $rc -eq 2 ] && grep -qi 'weights' '$T/w.out'"
cells "$T/o2" baseline
EXP report --spec "$T/spec.yaml" --out "$T/o2" --weights "$T/weights.yaml" > "$T/b.out" 2>&1; rc=$?
check "a baseline that fails is refused, and says so" bash -c "[ $rc -eq 1 ] && grep -qi 'baseline' '$T/b.out'"
EXP diagnose --spec "$T/spec.yaml" --out "$T/o1" --weights "$T/weights.yaml" > "$T/d.out" 2>&1; rc=$?
check "diagnose writes diagnostics.json with the gate saturation and the confounding" bash -c "[ $rc -eq 0 ] && grep -q gate_saturation '$T/o1/diagnostics.json' && grep -q confounding '$T/o1/diagnostics.json'"
EXP extend --out "$T/o1" --repeats 2 > /dev/null 2>&1
check "extend writes extend.json" grep -q '"extra": 2' "$T/o1/extend.json"
EXP run --spec "$T/spec.yaml" --out "$T/o3" --weights "$T/weights.yaml" --models "$T/none" > "$T/run.out" 2>&1; rc=$?
check "run without the real engine says so and exits 2" bash -c "[ $rc -eq 2 ] && grep -qi 'engine' '$T/run.out'"
mkdir -p "$T/frozen"; : > "$T/base.yaml"
EXP run --spec "$T/spec.yaml" --out "$T/o3" --weights "$T/weights.yaml" --frozen "$T/frozen" --ygg-config "$T/base.yaml" > "$T/run.out" 2>&1; rc=$?
check "run with an arm that ygg-models.sh loads needs --models" bash -c "[ $rc -eq 2 ] && grep -q -- '--models' '$T/run.out' && [ ! -e '$T/o3' ]"
EXP smoke --spec "$T/spec.yaml" --ygg-config "$T/base.yaml" --frozen "$T/frozen" > "$T/smoke.out" 2>&1; rc=$?
check "smoke hands its flags on" bash -c "[ $rc -eq 2 ] && grep -q '^experiment-smoke: .*--models' '$T/smoke.out'"
exit "$fail"
