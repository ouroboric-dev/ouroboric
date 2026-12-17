#!/usr/bin/env bash
# Tests for experiment_score.py.   scripts/tests/experiment-score.test.sh
# The expected numbers are worked out by hand in the cases, with math.log: the score is -sum(w * s * ln(arm / baseline)).
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
sed -E 's/^mode: fast/mode: full/' "$FIX" > "$T/full.yaml"
# py <code>: python with the full spec as FULL and the fast one as FAST, and cells(arm, classes, **kpis) to build cells:
# a kpi given as a list is one value per cell (in order), a number is the same for every cell.
py() {
  local code="$1"; shift
  uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "import sys, math; sys.path.insert(0, sys.argv.pop(1)); import experiment_spec as es, experiment_score as sc
FULL = es.load_spec(sys.argv[1]); FAST = es.load_spec(sys.argv[2])
def cells(arm, classes, **kpis):
    out = []
    for i, c in enumerate(classes):
        k = {n: (v[i] if isinstance(v, list) else v) for n, v in kpis.items()}
        out.append(sc.CellResult(arm, i, c, '', k))
    return out
P = 'pass'
$code" "$SCRIPTS" "$T/full.yaml" "$FIX"
}

check "a clear KPI scores -w * ln(arm median / baseline median) for a lower-is-better KPI" py '
base = cells("baseline", [P]*3, active_time_min=[10, 12, 11]); arm = cells("a", [P]*3, active_time_min=[6, 7, 8])
r = sc.score_arm(FULL, base, arm, {"active_time_min": 3})
assert r.rows["active_time_min"].label == "clear-better", r.rows["active_time_min"]
assert abs(r.score - (-3 * math.log(7 / 11))) < 1e-9, r.score
assert r.score_kind == "score"'
check "a KPI where one cell is not better is inconclusive, scores zero, and is counted" py '
base = cells("baseline", [P]*3, active_time_min=[10, 12, 11]); arm = cells("a", [P]*3, active_time_min=[6, 9, 13])
r = sc.score_arm(FULL, base, arm, {"active_time_min": 3})
assert r.rows["active_time_min"].label == "inconclusive" and r.score == 0 and r.inconclusive_count == 1, r'
check "a KPI that is zero in both is the same, and says it is not scored" py '
base = cells("baseline", [P]*3, cost_usd=0.0); arm = cells("a", [P]*3, cost_usd=0.0)
row = sc.score_arm(FULL, base, arm, {"cost_usd": 1}).rows["cost_usd"]
assert row.label == "same" and "zero in the baseline" in row.why and row.d is None, row'
check "a KPI that is zero in the baseline and not in the arm is compared, and not scored" py '
base = cells("baseline", [P]*3, cost_usd=0.0); arm = cells("a", [P]*3, cost_usd=[1.0, 2.0, 1.0])
r = sc.score_arm(FULL, base, arm, {"cost_usd": 5})
row = r.rows["cost_usd"]
assert row.label == "clear-worse" and row.d is None and "zero in the baseline" in row.why and r.score == 0, row'
check "a KPI no cell holds is left out" py '
base = cells("baseline", [P]*3, compactions=None); arm = cells("a", [P]*3, compactions=None)
assert sc.score_arm(FULL, base, arm, {}).rows["compactions"].label == "left out"'
check "a higher-is-better KPI that falls scores negatively; a count is of the medians plus one" py '
base = cells("baseline", [P]*3, first_pass=1.0); arm = cells("a", [P]*3, first_pass=0.0)
r = sc.score_arm(FULL, base, arm, {"first_pass": 2})
assert r.rows["first_pass"].label == "clear-worse"
assert abs(r.score - (2 * math.log(1 / 2))) < 1e-9, r.score'
check "a count that falls to zero scores a finite amount, a continuous KPI is floored at 1% of the baseline" py '
base = cells("baseline", [P]*3, compactions=[2, 2, 3], tokens_out=100.0); arm = cells("a", [P]*3, compactions=0, tokens_out=0.0)
r = sc.score_arm(FULL, base, arm, {"compactions": 2, "tokens_out": 1})
assert abs(r.score - (-2 * math.log(1 / 3) - math.log(0.01))) < 1e-9, r.score'
check "a KPI without a weight is shown and not scored" py '
base = cells("baseline", [P]*3, turns=[50, 52, 51]); arm = cells("a", [P]*3, turns=[20, 21, 22])
r = sc.score_arm(FULL, base, arm, {})
assert r.rows["turns"].label == "clear-better" and r.score == 0'
check "invalid cells are not counted in the pass rate" py '
base = cells("baseline", [P]*3, turns=50); arm = cells("a", [P, P, "invalid"], turns=50)
r = sc.score_arm(FULL, base, arm, {})
assert r.pass_rate == 1.0 and r.n_valid == 2 and r.n_invalid == 1, r'
check "an arm that passes a smaller share than the baseline is unreliable and still scored" py '
base = cells("baseline", [P]*3, turns=[50, 52, 51]); arm = cells("a", [P, P, "fail"], turns=[20, 21, 22])
r = sc.score_arm(FULL, base, arm, {"turns": 1})
assert r.unreliable and r.pass_rate == 2 / 3 and r.score is not None, r'
check "close enough needs every quality KPI clear-better or the same: here the pass rate and the repairs are the same, the attempts clear-better" py '
base = cells("baseline", [P]*3, attempts=[3, 3, 2], harness_repairs=0)
arm = cells("a", [P]*3, attempts=[1, 1, 1], harness_repairs=0)
assert sc.score_arm(FULL, base, arm, {}).closeness == "close enough"'
check "inconclusive quality KPIs are not evidence of equality" py '
base = cells("baseline", [P]*3, attempts=[1, 2, 3], harness_repairs=0)
arm = cells("a", [P]*3, attempts=[2, 2, 2], harness_repairs=0)
assert sc.score_arm(FULL, base, arm, {}).closeness == "inconclusive"'
check "a clear-worse quality KPI is not close enough" py '
base = cells("baseline", [P]*3, attempts=[1, 1, 1], harness_repairs=0)
arm = cells("a", [P]*3, attempts=[2, 3, 2], harness_repairs=0)
assert sc.score_arm(FULL, base, arm, {}).closeness == "not close enough"'
check "a lower pass rate is not close enough" py '
base = cells("baseline", [P]*3, attempts=[1, 1, 1], harness_repairs=0)
arm = cells("a", [P, P, "fail"], attempts=[1, 1, 1], harness_repairs=0)
assert sc.score_arm(FULL, base, arm, {}).closeness == "not close enough"'
check "the speed wins are the clear-better ones among active time, turns and compactions" py '
base = cells("baseline", [P]*3, turns=[50, 52, 51], active_time_min=[10, 12, 11], compactions=[2, 2, 3])
arm = cells("a", [P]*3, turns=[20, 21, 22], active_time_min=[10, 12, 13], compactions=[0, 0, 0])
assert sc.score_arm(FULL, base, arm, {}).wins == ["compactions", "turns"], sc.score_arm(FULL, base, arm, {}).wins'
check "fast mode never says clear: labels are better, worse or same, and the verdict is a screening" py '
base = cells("baseline", [P], turns=50, attempts=2, harness_repairs=1); arm = cells("a", [P], turns=20, attempts=1, harness_repairs=0)
r = sc.score_arm(FAST, base, arm, {"turns": 1})
assert all(not row.label.startswith("clear") for row in r.rows.values()), r.rows
assert r.rows["turns"].label == "better" and r.closeness == "screening: promising", (r.rows["turns"], r.closeness)
assert r.score_kind == "indicative" and abs(r.score - (-math.log(21 / 51))) < 1e-9'
check "fast mode: a lower pass rate is screening: worse" py '
base = cells("baseline", [P], turns=50, attempts=2, harness_repairs=1); arm = cells("a", ["fail"], turns=20)
assert sc.score_arm(FAST, base, arm, {}).closeness == "screening: worse"'
check "fast mode: no data to tell is screening: unclear" py '
base = cells("baseline", [P], turns=50); arm = cells("a", [P], turns=50)
assert sc.score_arm(FAST, base, arm, {}).closeness == "screening: unclear"'
check "an arm with no valid cell is not scored" py '
r = sc.score_arm(FULL, cells("baseline", [P]*3, turns=50), cells("a", ["invalid"]*2, turns=50), {"turns": 1})
assert r.score is None and r.closeness == "not scored: no valid cell", r'
check "the baseline is refused below 2 of 3 passing" py '
assert sc.baseline_ok(cells("b", [P, P, "fail"], turns=1)) and not sc.baseline_ok(cells("b", [P, "fail", "fail"], turns=1))
assert sc.baseline_ok(cells("b", [P], turns=1)) and not sc.baseline_ok(cells("b", ["fail"], turns=1))
assert not sc.baseline_ok(cells("b", ["invalid"], turns=1))
assert sc.baseline_ok(cells("b", [P]*4 + ["fail"]*2, turns=1))'
exit "$fail"
