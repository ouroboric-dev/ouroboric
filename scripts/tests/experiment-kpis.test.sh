#!/usr/bin/env bash
# Tests for experiment_kpis.py.   scripts/tests/experiment-kpis.test.sh
# The fixtures in testdata/experiment/metrics are the shape of `ygg view metrics --json` (internal/metrics/types.go), cut down.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
M="$SCRIPTS/testdata/experiment/metrics"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
# py <code> [args]: python with experiment_kpis as ek and json loaded; the arguments are the fixtures to read.
py() {
  local code="$1"; shift
  python3 -I -c "import sys, json; sys.path.insert(0, sys.argv.pop(1)); import experiment_kpis as ek
load = lambda n: json.load(open(sys.argv[1] + '/' + n + '.json'))
$code" "$SCRIPTS" "$M"
}

check "a passing cell: the KPIs come from the task, and the upstream time is taken off" py '
k = ek.cell_kpis(load("pass"), "leaf-T001", compactions=3, upstream_ms=60000)
assert k["active_time_min"] == 13.0, k
assert (k["turns"], k["tokens_in"], k["tokens_out"], k["cost_usd"]) == (48, 4000, 900, 0.0), k
assert (k["attempts"], k["first_pass"]) == (2, 0.0), k
assert k["findings_per_attempt"] == 2.0, k
assert k["harness_repairs"] == 1, k
assert k["compactions"] == 3, k
assert k["findings_open_at_landing"] == 1, k'
check "the repairs of the frozen run's own setup are taken off, never below zero" py '
assert ek.cell_kpis(load("pass"), "leaf-T001", None, 0, upstream_repairs=1)["harness_repairs"] == 0
assert ek.cell_kpis(load("pass"), "leaf-T001", None, 0, upstream_repairs=5)["harness_repairs"] == 0
assert ek.cell_kpis(load("pass"), "leaf-T001", None, 0)["harness_repairs"] == 1'
check "a task done on the first attempt has first_pass 1" py '
d = load("pass"); d["tasks"][0]["attempts"] = 1
assert ek.cell_kpis(d, "leaf-T001", compactions=None)["first_pass"] == 1.0'
check "a KPI the record does not hold is None, never 0" py '
k = ek.cell_kpis(load("missing"), "leaf-T001", compactions=None)
assert k["attempts"] is None and k["first_pass"] is None and k["findings_per_attempt"] is None, k
assert k["compactions"] is None, k
assert k["turns"] == 48'
check "blocked answers count with the repairs" py '
k = ek.cell_kpis(load("invalid-doing"), "leaf-T001", compactions=None)
assert k["harness_repairs"] == 2, k'
check "a task that is not in the record raises" py '
try:
    ek.cell_kpis(load("pass"), "nope", compactions=None); print("no error"); sys.exit(1)
except ek.NoTask:
    pass'
check "a done task passes" py 'assert ek.classify(load("pass"), "leaf-T001", None) == ("pass", "")'
check "a blocked task fails, with the reason" py '
assert ek.classify(load("fail-blocked"), "leaf-T001", None) == ("fail", "task blocked"), ek.classify(load("fail-blocked"), "leaf-T001", None)'
check "the time cap is a failure" py '
assert ek.classify(load("invalid-doing"), "leaf-T001", "time cap") == ("fail", "time cap")'
check "infrastructure failures are invalid" py '
for why in ("out of memory", "server unreachable", "check-unavailable"):
    assert ek.classify(load("invalid-doing"), "leaf-T001", why) == ("invalid", why), why'
check "a task still doing with no failure given is invalid, not a pass" py '
assert ek.classify(load("invalid-doing"), "leaf-T001", None)[0] == "invalid"'
check "a task missing from the record is invalid" py '
assert ek.classify(load("pass"), "nope", None) == ("invalid", "task not in the record")'
check "harness_causes: why each output was refused or repaired, after the cell's start, with no model or provider name" py '
import json
L = lambda **kw: json.dumps(dict({"schema": "ygg.ledger/v1"}, **kw))
lines = [
    L(seq=1, event="output_refused", **{"ygg.node.id": "design", "gen_ai.agent.name": "planner", "ygg.note": "upstream"}),
    L(seq=2, event="node_started", **{"ygg.node.id": "t1-implement"}),
    L(seq=3, event="output_refused", **{"ygg.node.id": "t1-implement", "gen_ai.agent.name": "implementer", "ygg.attempt": 2,
       "gen_ai.request.model": "local/secret-model", "ygg.agent.adapter": "opencode", "ygg.result": "the output is not a valid ygg.x/v1",
       "ygg.note": "turn-limit"}),
    L(seq=4, event="output_repaired", **{"ygg.node.id": "t1-implement", "gen_ai.agent.name": "implementer", "ygg.attempt": 3,
       "gen_ai.request.model": "local/secret-model", "ygg.result": "the output is a valid ygg.x/v1", "ygg.note": "ygg.x/v1"}),
]
got = ek.harness_causes("\n".join(lines) + "\n", after_seq=1)
assert got == [
    {"seq": 3, "event": "output_refused", "node": "t1-implement", "role": "implementer", "attempt": 2,
     "result": "the output is not a valid ygg.x/v1", "note": "turn-limit"},
    {"seq": 4, "event": "output_repaired", "node": "t1-implement", "role": "implementer", "attempt": 3,
     "result": "the output is a valid ygg.x/v1", "note": "ygg.x/v1"}], got
assert "secret-model" not in json.dumps(got)
assert ek.harness_causes("", 0) == []'
# Two runs of the same made-up task, written by Odin before and after the endpoints (testdata/experiment/ledgers/README.md).
L="$SCRIPTS/testdata/experiment/ledgers"
for when in before-endpoints endpoints; do
  M="$L/$when"
  check "$when: the KPIs of a real record are the same, whatever the key of a role's sessions" py '
d = load("metrics"); k = ek.cell_kpis(d, "leaf-T001", None)
assert (k["attempts"], k["first_pass"], k["turns"], k["tokens_in"], k["harness_repairs"]) == (2, 0.0, 120, 10000, 1), k
assert ek.classify(d, "leaf-T001", None) == ("pass", "")
at = " at " in next(iter(d["harness"]["repaired"]))
assert at == sys.argv[1].endswith("/endpoints") and d["usage"]["local_sessions"] == 3, d["harness"]
small = d.get("small_requests", {"in_tokens": 0, "cost_usd": 0})  # of the run, and never of the cell'"'"'s task
assert ("small_requests" in d) == at and k["tokens_in"] + small["in_tokens"] == d["usage"]["in_tokens"], small
assert abs(k["cost_usd"] + small["cost_usd"] - d["usage"]["cost_usd"]) < 1e-9, k'
  check "$when: the causes of a real ledger name no model and no endpoint" py '
got = ek.harness_causes(open(sys.argv[1] + "/ledger.jsonl").read())
assert [(c["event"], c["role"], c["attempt"]) for c in got] == [("output_refused", "implementer", 1), ("output_repaired", "implementer", 2)], got
assert not any(w in json.dumps(got) for w in ("home", "rack", "maker", "local/")), got'
done
exit "$fail"
