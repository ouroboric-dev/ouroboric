#!/usr/bin/env bash
# Tests for experiment_run.py: the cell loop, on a fake engine.   scripts/tests/experiment-run.test.sh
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
sed -E 's/^mode: fast/mode: full/' "$FIX" > "$T/full.yaml"
# py <code>: python with the modules and a FakeEngine. FAKE.load_fail[entry] is a list of failures for successive loads
# (None = fine); FAKE.failure[arm] is what run_cell reports for that arm; FAKE.metrics is the record every run returns.
py() {
  local code="$1"; shift
  uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "
import sys, json, os, pathlib; sys.path.insert(0, sys.argv.pop(1))
import experiment_spec as es, experiment_plan as ep, experiment_run as er
M = sys.argv[1]; FIX = sys.argv[2]; FULL = sys.argv[3]; T = sys.argv[4]
class FakeEngine:
    def __init__(self):
        self.loads = []; self.runs = []; self.load_fail = {}; self.failure = {}
        self.metrics = json.load(open(M + '/pass.json'))
    def env(self): return {'ygg_build': 'b1', 'lab_sha256': 'l', 'reviewer': 'r'}
    def load(self, entry):
        self.loads.append(entry)
        q = self.load_fail.get(entry, [])
        why = q.pop(0) if q else None
        return (why is None, why or '', 1.5)
    def run_cell(self, spec, arm, cell, project):
        self.runs.append((arm.name, cell.repeat))
        return er.Outcome(run_id=f'run-{len(self.runs)}', failure=self.failure.get(arm.name), metrics=self.metrics,
                          ledger_sha256='f' * 64, upstream_ms=1000, compactions=2, ygg_build='b1', task_id='leaf-T001')
out = pathlib.Path(T) / 'out'
$code" "$SCRIPTS" "$M" "$FIX" "$T/full.yaml" "$T"
}
fresh() { rm -rf "$T/out"; mkdir -p "$T/out"; }

fresh
check "the cells run in the seeded order, and each writes a record" py '
spec = es.load_spec(FIX); eng = FakeEngine()
er.run_experiment(spec, FIX, eng, out, reuse="no")
assert [a for a, _ in eng.runs] == [c.arm for c in ep.plan_cells(spec)], eng.runs
recs = sorted(p.name for p in (out / "cells").glob("*.json"))
assert recs == ["baseline-0.json", "iq3-100k-0.json", "iq3-256k-0.json", "iq3-512k-0.json"], recs
r = json.load(open(out / "cells" / "baseline-0.json"))
assert r["class"] == "pass" and r["run_id"].startswith("run-") and r["ygg_build"] == "b1" and r["load_s"] == 1.5, r
assert r["kpis"]["compactions"] == 2 and abs(r["kpis"]["active_time_min"] - 839000 / 60000) < 1e-9, r["kpis"]
assert set(r["layer_hashes"]) == {"weights", "engine", "harness", "reasoning"} and len(r["comparability_sha256"]) == 64'
fresh
check "the cell record holds the causes of the harness repairs, not only their count" py '
spec = es.load_spec(FIX); eng = FakeEngine()
cause = {"seq": 3, "event": "output_refused", "node": "leaf-t001-implement", "role": "implementer", "attempt": 1, "result": "x", "note": "turn-limit"}
orig = eng.run_cell
def run_cell(spec, arm, cell, project):
    o = orig(spec, arm, cell, project); o.harness_causes = [cause]; return o
eng.run_cell = run_cell
er.run_experiment(spec, FIX, eng, out, reuse="no")
assert json.load(open(out / "cells" / "baseline-0.json"))["harness_causes"] == [cause]'
fresh
check "a cell that is already written is not run again" py '
spec = es.load_spec(FIX); eng = FakeEngine(); er.run_experiment(spec, FIX, eng, out, reuse="no")
eng2 = FakeEngine(); er.run_experiment(spec, FIX, eng2, out, reuse="no")
assert eng2.runs == [] and eng2.loads == [], (eng2.runs, eng2.loads)'
fresh
check "an out-of-memory load is invalid, is tried once more, and is then reported" py '
spec = es.load_spec(FIX); eng = FakeEngine(); eng.load_fail["qwen4-ista-iq3-512k"] = ["out of memory", "out of memory"]
er.run_experiment(spec, FIX, eng, out, reuse="no")
assert eng.loads.count("qwen4-ista-iq3-512k") == 2, eng.loads
r = json.load(open(out / "cells" / "iq3-512k-0.json"))
assert (r["class"], r["reason"]) == ("invalid", "out of memory"), r
assert ("iq3-512k", 0) not in eng.runs'
fresh
check "an out-of-memory load that works the second time gives a pass" py '
spec = es.load_spec(FIX); eng = FakeEngine(); eng.load_fail["qwen4-ista-iq3-512k"] = ["out of memory"]
er.run_experiment(spec, FIX, eng, out, reuse="no")
assert json.load(open(out / "cells" / "iq3-512k-0.json"))["class"] == "pass"'
fresh
check "an invalid run is rerun once; the first is kept beside the record" py '
spec = es.load_spec(FIX); eng = FakeEngine(); eng.failure["iq3-100k"] = "server unreachable"
er.run_experiment(spec, FIX, eng, out, reuse="no")
assert [a for a, _ in eng.runs].count("iq3-100k") == 2
assert json.load(open(out / "cells" / "iq3-100k-0.json"))["class"] == "invalid"
assert (out / "cells" / "iq3-100k-0.invalid-1.json").exists()'
fresh
check "the time cap is a failure, and is not rerun" py '
spec = es.load_spec(FIX); eng = FakeEngine(); eng.failure["iq3-100k"] = "time cap"
er.run_experiment(spec, FIX, eng, out, reuse="no")
assert [a for a, _ in eng.runs].count("iq3-100k") == 1
r = json.load(open(out / "cells" / "iq3-100k-0.json")); assert (r["class"], r["reason"]) == ("fail", "time cap"), r'
fresh
check "a spec edited after the first cell is refused" py '
import shutil
spec = es.load_spec(FIX); shutil.copy(FIX, T + "/edit.yaml")
er.run_experiment(spec, T + "/edit.yaml", FakeEngine(), out, reuse="no")
open(T + "/edit.yaml", "a").write("# edited\n")
try:
    er.run_experiment(spec, T + "/edit.yaml", FakeEngine(), out, reuse="no"); sys.exit("no refusal")
except er.SpecChanged:
    pass'
fresh
check "the model is loaded once for each switch of arm, not once for each cell" py '
spec = es.load_spec(FULL); eng = FakeEngine(); er.run_experiment(spec, FULL, eng, out, reuse="no")
switches = sum(1 for i, a in enumerate(eng.runs) if i == 0 or eng.runs[i - 1][0] != a[0])
assert len(eng.loads) == switches, (len(eng.loads), switches)'
fresh
check "reuse asks; a no runs the baseline" py '
spec = es.load_spec(FIX); eng = FakeEngine(); er.run_experiment(spec, FIX, eng, T + "/prev", reuse="no")
asked = []
eng2 = FakeEngine()
er.run_experiment(spec, FIX, eng2, out, reuse="ask", reuse_from=pathlib.Path(T), ask=lambda exp, n: asked.append((exp, n)) or False)
assert asked == [("prev", 1)], asked
assert ("baseline", 0) in eng2.runs'
fresh
check "reuse: a yes copies the cells, marks their origin, and does not run the baseline" py '
spec = es.load_spec(FIX); er.run_experiment(spec, FIX, FakeEngine(), T + "/prev", reuse="no")
eng2 = FakeEngine()
er.run_experiment(spec, FIX, eng2, out, reuse="ask", reuse_from=pathlib.Path(T), ask=lambda exp, n: True)
assert all(a != "baseline" for a, _ in eng2.runs), eng2.runs
r = json.load(open(out / "cells" / "baseline-0.json")); assert r["reused_from"] == "prev", r'
fresh
check "reuse is refused when the build differs" py '
spec = es.load_spec(FIX); er.run_experiment(spec, FIX, FakeEngine(), T + "/prev", reuse="no")
eng2 = FakeEngine(); eng2.env = lambda: {"ygg_build": "b2", "lab_sha256": "l", "reviewer": "r"}
asked = []
er.run_experiment(spec, FIX, eng2, out, reuse="ask", reuse_from=pathlib.Path(T), ask=lambda e, n: asked.append(e) or True)
assert asked == [] and ("baseline", 0) in eng2.runs'
fresh
check "extend adds blocks and keeps the old cells" py '
spec = es.load_spec(FIX); eng = FakeEngine(); er.run_experiment(spec, FIX, eng, out, reuse="no")
er.extend(out, 2)
eng2 = FakeEngine(); er.run_experiment(spec, FIX, eng2, out, reuse="no")
assert len(eng2.runs) == 8 and all(r >= 1 for _, r in eng2.runs), eng2.runs
assert sorted(p.name for p in (out / "cells").glob("baseline-*.json")) == ["baseline-0.json", "baseline-1.json", "baseline-2.json"]'
fresh
# B-479: a shell that backgrounds the run starts python with SIGINT ignored, so the test ignores it too.
check "SIGINT or SIGTERM during a cell stops the loop: the cell is invalid (interrupted), no second cell starts" py '
import signal
spec = es.load_spec(FIX)
for sig in (signal.SIGINT, signal.SIGTERM):
    signal.signal(signal.SIGINT, signal.SIG_IGN); signal.signal(signal.SIGTERM, signal.SIG_DFL)
    sub = out / sig.name; eng = FakeEngine()
    inner = eng.run_cell
    def run_cell(spec, arm, cell, project, inner=inner, sig=sig):
        eng.runs.append((arm.name, cell.repeat)); os.kill(os.getpid(), sig); import time; time.sleep(2)
        raise AssertionError("the signal did not stop the cell")
    eng.run_cell = run_cell
    try:
        er.run_experiment(spec, FIX, eng, sub, reuse="no")
        raise AssertionError("no Interrupted")
    except er.Interrupted:
        pass
    assert len(eng.runs) == 1 and len(eng.loads) == 1, (eng.runs, eng.loads)
    recs = sorted(p.name for p in (sub / "cells").glob("*.json"))
    assert len(recs) == 1 and ".invalid-" in recs[0], recs
    r = json.load(open(sub / "cells" / recs[0])); assert (r["class"], r["reason"]) == ("invalid", "interrupted"), r
    assert er.load_cells(sub) == []
    eng2 = FakeEngine(); er.run_experiment(spec, FIX, eng2, sub, reuse="no")
    assert len(eng2.runs) == 4, eng2.runs  # a rerun starts the interrupted cell again'
fresh
check "run_experiment puts the signal handlers back when it ends" py '
import signal
signal.signal(signal.SIGINT, signal.SIG_IGN)
er.run_experiment(es.load_spec(FIX), FIX, FakeEngine(), out, reuse="no")
assert signal.getsignal(signal.SIGINT) == signal.SIG_IGN'
fresh
check "a run reads no results folder of Mimir and the module never names it" bash -c "! grep -qi mimir '$SCRIPTS/experiment_run.py'"
check "load_cells gives CellResults for the scorer" py '
spec = es.load_spec(FIX); er.run_experiment(spec, FIX, FakeEngine(), out, reuse="no")
cells = er.load_cells(out)
assert len(cells) == 4 and cells[0].cls == "pass" and cells[0].kpis["turns"] == 48'
exit "$fail"
