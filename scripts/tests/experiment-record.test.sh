#!/usr/bin/env bash
# Tests for experiment-record.py: an experiment's folder becomes immutable records in Mimir's results/ and loop-tasks/.
#   scripts/tests/experiment-record.test.sh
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
PY() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$@"; }
REC() { CHECK_REPOS_OPERATOR="zzoperator" PY "$SCRIPTS/experiment-record.py" "$@"; }
EXP() { PY "$SCRIPTS/experiment.py" "$@"; }
printf 'active_time_min: 3\nturns: 1\n' > "$T/weights.yaml"
W="$(sha256sum "$T/weights.yaml" | cut -d' ' -f1)"
sed -E "s/^weights_sha256: .*/weights_sha256: \"$W\"/" "$FIX" > "$T/spec.yaml"
# mk <dir> <spec>: cells with the fake engine, the weights, the report, a retro and a frozen task.
mk() {
  PY -c "
import sys, json, pathlib; sys.path.insert(0, sys.argv[1])
import experiment_spec as es, experiment_run as er
class E:
    def env(self): return {'ygg_build': 'b1', 'lab_sha256': 'l', 'reviewer': 'r'}
    def load(self, entry): return (True, '', 1.0)
    def run_cell(self, spec, arm, cell, project):
        return er.Outcome('r-' + arm.name, None, json.load(open(sys.argv[2] + '/pass.json')), 'f' * 64, 0, 1, 'b1', 'leaf-T001')
spec = es.load_spec(sys.argv[3]); er.run_experiment(spec, sys.argv[3], E(), pathlib.Path(sys.argv[4]), reuse='no')
" "$SCRIPTS" "$M" "$2" "$1"
  cp "$T/weights.yaml" "$1/weights.yaml"
  EXP report --spec "$1/experiment.yaml" --out "$1" --weights "$1/weights.yaml" > /dev/null
  printf '# Retro A\nThe loop was fine.\n' > "$1/retro-a.md"
  mkdir -p "$1/task"; printf 'brief\n' > "$1/task/brief.md"
}
mk "$T/e1" "$T/spec.yaml"
MIM="$T/mimir"; mkdir -p "$MIM"

REC --mimir "$MIM" "$T/e1" > "$T/r1.txt" 2>&1; rc=$?
check "recording writes results/<id>/ and loop-tasks/<task>/<version>/ and exits 0" bash -c "[ $rc -eq 0 ] && test -f '$MIM/results/exp1-quant-context/experiment.yaml' && test -f '$MIM/results/exp1-quant-context/cells/baseline-0.json' && test -f '$MIM/results/exp1-quant-context/report.md' && test -f '$MIM/results/exp1-quant-context/retro-a.md' && test -f '$MIM/loop-tasks/go-leaf-attempts/1/brief.md'"
REC --mimir "$MIM" "$T/e1" > "$T/r2.txt" 2>&1; rc=$?
check "recording twice: the second is all kept, nothing is rewritten" bash -c "[ $rc -eq 0 ] && ! grep -q '^recorded' '$T/r2.txt' && grep -q '^kept' '$T/r2.txt'"
REC --check --mimir "$MIM" > "$T/c1.txt" 2>&1; rc=$?
check "--check of a clean tree prints nothing and exits 0" bash -c "[ $rc -eq 0 ] && [ ! -s '$T/c1.txt' ]"
printf '\nhand edit\n' >> "$MIM/results/exp1-quant-context/report.md"
REC --check --mimir "$MIM" > "$T/c2.txt" 2>&1; rc=$?
check "a report edited by hand is STALE REPORT" bash -c "[ $rc -eq 1 ] && grep -q '^STALE REPORT' '$T/c2.txt'"
REC --mimir "$MIM" "$T/e1" > "$T/r3.txt" 2>&1; rc=$?
check "a changed file is never rewritten: REFUSED, exit 1" bash -c "[ $rc -eq 1 ] && grep -q '^REFUSED' '$T/r3.txt' && grep -q 'hand edit' '$MIM/results/exp1-quant-context/report.md'"
rm -rf "$MIM"; mkdir -p "$MIM"; REC --mimir "$MIM" "$T/e1" > /dev/null 2>&1
rm "$MIM/results/exp1-quant-context/weights.yaml"
REC --check --mimir "$MIM" > "$T/c3.txt" 2>&1
check "a missing file is MISSING" grep -q "^MISSING" "$T/c3.txt"
# a cell from another spec
mk "$T/e2" "$T/spec.yaml"; cp "$T/e1/cells/baseline-0.json" "$T/e2/cells/baseline-0.json"
sed -i 's/"spec_sha256": "[0-9a-f]*"/"spec_sha256": "deadbeef"/' "$T/e2/cells/baseline-0.json"
mkdir -p "$T/m2"; REC --mimir "$T/m2" "$T/e2" > "$T/r4.txt" 2>&1; rc=$?
check "a cell run under another spec is refused and nothing is written" bash -c "[ $rc -eq 1 ] && grep -q '^REFUSED' '$T/r4.txt' && [ ! -e '$T/m2/results' ]"
mk "$T/e3" "$T/spec.yaml"; sed -i 's/"arm": "iq3-100k"/"arm": "ghost"/' "$T/e3/cells/iq3-100k-0.json"
mkdir -p "$T/m3"; REC --mimir "$T/m3" "$T/e3" > "$T/r5.txt" 2>&1; rc=$?
check "a cell of an arm not in the spec is refused" bash -c "[ $rc -eq 1 ] && grep -q '^REFUSED' '$T/r5.txt'"
mk "$T/e4" "$T/spec.yaml"; echo "see /home/zzoperator/notes" > "$T/e4/retro-a.md"
mkdir -p "$T/m4"; REC --mimir "$T/m4" "$T/e4" > "$T/r6.txt" 2>&1; rc=$?
check "content that names the operator is refused" bash -c "[ $rc -eq 1 ] && grep -q '^REFUSED' '$T/r6.txt' && [ ! -e '$T/m4/results' ]"
# not comparable: the same task and version, another method_version
sed -E 's/^id: .*/id: exp2-other/; s/^method_version: 1/method_version: 2/' "$T/spec.yaml" > "$T/spec2.yaml"
mk "$T/e5" "$T/spec2.yaml"
REC --mimir "$MIM" "$T/e1" > /dev/null 2>&1; REC --mimir "$MIM" "$T/e5" > /dev/null 2>&1
REC --check --mimir "$MIM" > "$T/c4.txt" 2>&1; rc=$?
check "two experiments of one task with different method_version are NOT COMPARABLE" bash -c "[ $rc -eq 1 ] && grep -q '^NOT COMPARABLE' '$T/c4.txt'"
rm "$MIM/results/INDEX.md"
REC --check --mimir "$MIM" > "$T/c5.txt" 2>&1
check "a missing or changed index is STALE INDEX" grep -q "^STALE INDEX" "$T/c5.txt"
check "--check writes nothing" bash -c "[ ! -e '$MIM/results/INDEX.md' ]"
exit "$fail"
