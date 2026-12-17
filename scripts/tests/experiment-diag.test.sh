#!/usr/bin/env bash
# Tests for experiment_diag.py: the diagnostics of design §6, computed, so that Retro B interprets numbers.
# The expected numbers are worked out by hand in the cases.   scripts/tests/experiment-diag.test.sh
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
# py <code>: python with FULL, FAST specs and rec(arm, repeat, position, cls, load_s, **kpis) building a cell record.
py() {
  local code="$1"; shift
  uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "import sys; sys.path.insert(0, sys.argv.pop(1))
import experiment_spec as es, experiment_diag as ed
FULL = es.load_spec(sys.argv[1]); FAST = es.load_spec(sys.argv[2])
def rec(arm, repeat, position, cls='pass', load_s=0.0, reused=None, **k):
    r = {'arm': arm, 'repeat': repeat, 'position': position, 'class': cls, 'reason': '', 'load_s': load_s, 'kpis': k}
    if reused: r['reused_from'] = reused
    return r
W = {'speed': {'active_time_min': 3, 'turns': 1}}
$code" "$SCRIPTS" "$T/full.yaml" "$FIX"
}

check "the noise floor is the baseline's range and the difference of its two halves, from 4 or more passing cells" py '
base = [rec("baseline", i, i, active_time_min=v) for i, v in enumerate([10.0, 12.0, 11.0, 13.0, 10.0, 12.0])]
d = ed.diagnostics(FULL, base, W)["noise_floor"]
assert d["available"] and d["cells"] == 6, d
k = d["kpis"]["active_time_min"]
assert abs(k["range_rel"] - (13 - 10) / 11.5) < 1e-9, k
assert abs(k["half_diff_rel"] - abs(11.0 - 12.0) / 11.5) < 1e-9, k'
check "the noise floor is unavailable, with the reason, in fast mode" py '
d = ed.diagnostics(FAST, [rec("baseline", 0, 0, active_time_min=10.0)], W)["noise_floor"]
assert not d["available"] and "4" in d["why"], d'
check "power: the smallest difference a clear verdict can see is the baseline's own range" py '
base = [rec("baseline", i, i, turns=v) for i, v in enumerate([48, 50, 52, 50])]
arm = [rec("iq3-100k", i, 10 + i, turns=40) for i in range(3)]
d = ed.diagnostics(FULL, base + arm, W)["power"]
assert d["available"] and d["n_baseline"] == 4 and d["n_arm"]["iq3-100k"] == 3, d
assert abs(d["min_detectable_relative"]["turns"] - 4 / 50) < 1e-9, d'
check "gate saturation: all pass, none pass, mixed" py '
allp = [rec("baseline", i, i, turns=1) for i in range(3)]
g = ed.diagnostics(FULL, allp, W)["gate_saturation"]; assert g["state"] == "all pass" and g["saturated"], g
mixed = allp + [rec("iq3-100k", 0, 3, "fail")]
g = ed.diagnostics(FULL, mixed, W)["gate_saturation"]; assert g["state"] == "mixed" and not g["saturated"] and g["passed"] == 3 and g["valid_cells"] == 4, g
none = [rec("baseline", 0, 0, "fail")]
assert ed.diagnostics(FULL, none, W)["gate_saturation"]["state"] == "none pass"
inv = [rec("baseline", 0, 0, "invalid")]
assert ed.diagnostics(FULL, inv, W)["gate_saturation"]["state"] == "no valid cells"'
check "the clear share counts the clear KPIs of each arm out of those with data" py '
base = [rec("baseline", i, i, turns=v, attempts=3) for i, v in enumerate([50, 52, 51])]
arm = [rec("iq3-100k", i, 10 + i, turns=v, attempts=3) for i, v in enumerate([20, 21, 22])]
d = ed.diagnostics(FULL, base + arm, W)["clear_share"]["iq3-100k"]
assert d["with_data"] == 2 and d["clear"] == 1 and d["share"] == 0.5, d'
check "order effects: a cell that is slower the later it runs is flagged, and so is a slower first cell after a load" py '
base = [rec("baseline", i, i, active_time_min=10.0 + i, load_s=(5.0 if i == 0 else 0.0)) for i in range(6)]
d = ed.diagnostics(FULL, base, W)["order_effects"]
assert d["available"] and d["position_r"]["active_time_min"] > 0.99 and d["flagged"], d
assert d["load_effect"]["after_load_mean"] == 10.0 and abs(d["load_effect"]["no_load_mean"] - 13.0) < 1e-9, d'
check "order effects are unavailable below 4 cells" py '
assert not ed.diagnostics(FAST, [rec("baseline", 0, 0, active_time_min=1.0)], W)["order_effects"]["available"]'
check "weight dominance: the share of each KPI in an arm score, and the ranking under each weights file" py '
base = [rec("baseline", i, i, turns=50, active_time_min=v) for i, v in enumerate([10.0, 12.0, 11.0])]
a = [rec("iq3-100k", i, 10 + i, turns=50, active_time_min=v) for i, v in enumerate([6.0, 7.0, 8.0])]
b = [rec("iq3-256k", i, 20 + i, turns=v, active_time_min=11.0) for i, v in enumerate([20, 21, 22])]
two = {"speed": {"active_time_min": 3, "turns": 1}, "turns-only": {"turns": 1}}
d = ed.diagnostics(FULL, base + a + b, two)["weight_dominance"]
assert d["by_weights"]["speed"]["iq3-100k"]["top"] == "active_time_min" and d["by_weights"]["speed"]["iq3-100k"]["share"] == 1.0
assert d["ranking"]["speed"] == ["iq3-100k", "iq3-256k"], d["ranking"]
assert d["ranking"]["turns-only"][0] == "iq3-256k" and d["ranking"]["turns-only"] == ["iq3-256k", "iq3-100k"]'
check "judge overlap: the judge is one of the candidates" py '
assert ed.diagnostics(FAST, [], W, judge_model="qwen4-ista-iq3-100k")["judge_overlap"] == {"judge": "qwen4-ista-iq3-100k", "overlap": True}
assert ed.diagnostics(FAST, [], W, judge_model="claude-sonnet-5-5")["judge_overlap"]["overlap"] is False
assert ed.diagnostics(FAST, [], W)["judge_overlap"] == {"judge": None, "overlap": False}'
check "confounding: an arm that differs from the baseline in more than one layer" py '
d = ed.diagnostics(FAST, [], W)["confounding"]
assert d["iq3-100k"] == {"layers": ["weights"], "confounded": False}, d
assert d["iq3-256k"] == {"layers": ["engine", "weights"], "confounded": True}, d'
check "tooling health counts invalid, failed and reused cells and the reruns" py '
recs = [rec("baseline", 0, 0), rec("iq3-100k", 0, 1, "invalid"), rec("iq3-256k", 0, 2, "fail"), rec("baseline", 1, 3, reused="old")]
d = ed.diagnostics(FULL, recs, W, invalid_reruns=2)["tooling_health"]
assert d == {"invalid_cells": 1, "invalid_reruns": 2, "failed_cells": 1, "reused_cells": 1}, d'
check "the result is JSON and does not change between two calls" py '
import json
base = [rec("baseline", i, i, turns=50 + i, active_time_min=10.0 + i) for i in range(6)]
a = json.dumps(ed.diagnostics(FULL, base, W), sort_keys=True); b = json.dumps(ed.diagnostics(FULL, base, W), sort_keys=True)
assert a == b'
exit "$fail"
