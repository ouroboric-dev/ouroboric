#!/usr/bin/env bash
# Tests for experiment_engine.py: the real engine of the cells, on a fake `ygg` and a fake `ygg-models.sh`.
#   scripts/tests/experiment-engine.test.sh
# No engine, no model, no network. The fake ygg answers `resume` and `metrics` as the FAKE_* variables say.
# shellcheck disable=SC2329,SC2016
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
M="$SCRIPTS/testdata/experiment/metrics"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
# shellcheck source-path=SCRIPTDIR source=stdin-tty.sh
. "$HERE/stdin-tty.sh"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
# The frozen folder: a project with one run.
F="$T/frozen"; P="$F/project"; R="$P/.factory/runs/run-1"
mkdir -p "$P/.git" "$R"
printf '[core]\n' > "$P/.git/config"
printf '{"root": "%s", "config_path": "%s/factory.yaml"}\n' "$P" "$F" > "$R/run.json"
printf '{"event":"run_started"}\n' > "$R/ledger.jsonl"
printf 'roles: {}\n' > "$F/factory.yaml"
printf '{"tasks": [{"id": "leaf-T000", "status": "done"}, {"id": "leaf-T001", "status": "todo"}]}\n' > "$P/.factory/features.json"
cat > "$T/base.yaml" <<'YAML'
mode: unattended
roles:
  planner: { agent: scripted, model: none }
  implementer: { agent: scripted, model: none }
  reviewer: { agent: opencode, model: ref-reviewer }
endpoints: { home: { url: "http://127.0.0.1:8088/v1", paid: false, models: { qwen4-35b-a3b: { context: 8192, output: 1024 } } } }
gates: { design: auto }
sandbox: { engine: "unix:///x.sock" }
YAML
# The fake ygg. resume: appends FAKE_EVENT (a ledger line) to the ledger, prints FAKE_OUT, sleeps FAKE_SLEEP, exits FAKE_RC.
# metrics: the frozen project's run has FAKE_FROZEN_ACTIVE ms of active time; a cell's is the file FAKE_METRICS.
cat > "$T/ygg" <<'EOF2'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
case "$1" in
  resume)
    echo "$*" > "$FAKE_LOG.args"
    project=""; while [ $# -gt 0 ]; do [ "$1" = --project ] && project="$2"; shift; done
    cp "$project/../factory.yaml" "$FAKE_LOG.config"; echo $$ > "$FAKE_LOG.pid"
    [ -z "${FAKE_EVENT:-}" ] || echo "$FAKE_EVENT" >> "$project/.factory/runs/run-1/ledger.jsonl"
    echo "${FAKE_OUT:-resumed}"; [ -z "${FAKE_SLEEP:-}" ] || sleep "$FAKE_SLEEP"; exit "${FAKE_RC:-0}" ;;
  metrics)
    project=""; while [ $# -gt 0 ]; do [ "$1" = --project ] && project="$2"; shift; done
    case "$project" in */frozen/project) echo "{\"time\": {\"active_ms\": ${FAKE_FROZEN_ACTIVE:-1000}}, \"harness\": {\"repaired\": {\"implementer opencode local/q\": ${FAKE_FROZEN_REPAIRS:-0}}, \"blocked\": []}}" ;; *) cat "$FAKE_METRICS" ;; esac ;;
esac
EOF2
cat > "$T/models.sh" <<'EOF2'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_LOG.models"
[ -z "${FAKE_LOAD_OUT:-}" ] || { echo "$FAKE_LOAD_OUT"; exit 1; }
exit 0
EOF2
chmod +x "$T/ygg" "$T/models.sh"
export FAKE_LOG="$T/log"
export YGG_MODELS_SH="$T/models.sh"
# py CODE: python with an engine, a spec, and the first arm/cell. FAKE_* variables are set by the caller.
py() {
  with_tty uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "
import sys, json, pathlib; sys.path.insert(0, sys.argv[1])
import experiment_spec as es, experiment_plan as ep, experiment_engine as ee, experiment_run as er
T = pathlib.Path(sys.argv[2]); M = sys.argv[3]
spec = es.load_spec(sys.argv[4]); arm = spec.arms[0]; cell = ep.plan_cells(spec)[0]
def engine(**kw):
    return ee.ExperimentEngine(models=str(T / 'models.yaml'), frozen=str(T / 'frozen'), ygg_config=str(T / 'base.yaml'),
                               ygg=str(T / 'ygg'), **kw)
$1" "$SCRIPTS" "$T" "$M" "$FIX"
}
cellroot() { rm -rf "$T/cells"; mkdir -p "$T/cells"; }

cellroot
export FAKE_METRICS="$M/pass.json" FAKE_FROZEN_ACTIVE=1000 FAKE_RC=0
check "a cell resumes the thawed project in a folder of its own and returns the run's record" py '
e = engine(); o = e.run_cell(spec, arm, cell, T / "cells")
assert o.run_id == "run-1" and o.failure is None and o.metrics["tasks"], o
assert o.task_id == "leaf-T001" and len(o.ledger_sha256) == 64 and o.compactions == 0, o  # the record has no compactions key: none were seen
d = T / "cells" / f"{arm.name}-{cell.repeat}"
assert (d / "project" / ".factory" / "runs" / "run-1" / "run.json").read_text().count(str(d / "project")) == 1
assert (d / "resume.txt").read_text().strip() == "resumed"'
check "upstream_ms is the frozen run's active time, so the cell's active time excludes it" py '
e = engine(); o = e.run_cell(spec, arm, cell, T / "cells")
assert o.upstream_ms == 1000, o.upstream_ms
import experiment_kpis as ek
k = ek.cell_kpis(o.metrics, o.task_id, None, o.upstream_ms)
assert abs(k["active_time_min"] - (o.metrics["time"]["active_ms"] - 1000) / 60000) < 1e-9'
FAKE_METRICS="$M/pass-compacted.json"
check "the cell's compactions are the task's usage in the record (Odin counts them, CP-T03)" py '
o = engine().run_cell(spec, arm, cell, T / "cells"); assert o.compactions == 3, o.compactions
import experiment_kpis as ek
assert ek.cell_kpis(o.metrics, o.task_id, o.compactions, o.upstream_ms)["compactions"] == 3'
FAKE_METRICS="$M/pass.json"; export FAKE_FROZEN_REPAIRS=1; cellroot
check "the harness repairs of the frozen run (the setup's) are taken off the cell's" py '
o = engine().run_cell(spec, arm, cell, T / "cells"); assert o.upstream_repairs == 1, o.upstream_repairs'
unset FAKE_FROZEN_REPAIRS; cellroot
# The frozen run's ledger holds a refused output of its own (seq 1); the cell's run adds one of its own (seq 2).
cp "$R/ledger.jsonl" "$T/ledger.orig"
printf '{"seq":1,"event":"output_refused","ygg.node.id":"design","gen_ai.agent.name":"planner"}\n' >> "$R/ledger.jsonl"
export FAKE_EVENT='{"seq":2,"event":"output_refused","ygg.node.id":"leaf-t001-implement","gen_ai.agent.name":"implementer","ygg.attempt":1,"gen_ai.request.model":"local/m","ygg.note":"turn-limit"}'
check "the cell's harness causes are the refused and repaired lines its own run wrote, not the frozen run's" py '
o = engine().run_cell(spec, arm, cell, T / "cells")
assert [c["node"] for c in o.harness_causes] == ["leaf-t001-implement"], o.harness_causes
assert o.harness_causes[0]["note"] == "turn-limit" and "local/m" not in str(o.harness_causes), o.harness_causes'
unset FAKE_EVENT; cp "$T/ledger.orig" "$R/ledger.jsonl"; cellroot
check "the cell's config: the arm's model and effort for the implementer, the stop at an escalation, the base's other roles and endpoints" py '
import yaml
e = engine(); e.run_cell(spec, arm, cell, T / "cells")
c = yaml.safe_load((T / "cells" / f"{arm.name}-{cell.repeat}" / "factory.yaml").read_text())
assert c["roles"]["implementer"] == {"agent": "opencode", "model": arm.entry, "reasoning": "low"}, c["roles"]
assert c["roles"]["reviewer"]["model"] == "ref-reviewer" and c["roles"]["planner"]["agent"] == "scripted", c["roles"]
assert c["gates"] == {"design": "auto", "escalation": "stop"} and "models" not in c and "serve" not in c, c
assert c["endpoints"] == yaml.safe_load((T / "base.yaml").read_text())["endpoints"], c
assert c["sandbox"] == {"engine": "unix:///x.sock"}'
check "the place of a cell is the run file of its arm, which ygg run resume takes" py '
import yaml
d = T / "cells" / f"{arm.name}-{cell.repeat}"
assert yaml.safe_load((d / "serve.yaml").read_text()) == {"default": ["home", "claude"]}
assert (d / "factory.yaml").stat().st_mode & 0o777 == 0o600, "the copy of the config is for the operator alone"
args = (T / "log.args").read_text().split()
assert args[args.index("--serve") + 1] == str(d / "serve.yaml"), args'
check "with no serve in the arm, the config or the frozen run, no run file is written" py '
import dataclasses
e = engine(); e.run_cell(spec, dataclasses.replace(arm, name="plain", serve={}), cell, T / "cells")
assert not (T / "cells" / f"plain-{cell.repeat}" / "serve.yaml").exists() and "--serve" not in (T / "log.args").read_text()'
check "an arm with no serve gets the run file of the config, whatever the frozen run recorded" py '
import dataclasses, yaml
(T / "served.yaml").write_text((T / "base.yaml").read_text() + "serve: { default: [home] }\n")
plain = dataclasses.replace(arm, name="served", serve={})
e = engine(); e.ygg_config = str(T / "served.yaml"); e.run_cell(spec, plain, cell, T / "cells")
file = T / "cells" / f"served-{cell.repeat}" / "serve.yaml"
assert yaml.safe_load(file.read_text()) == {"default": ["home"]} and f"--serve {file}" in (T / "log.args").read_text()
assert e.env()["serve"] == {"default": ["home"]}, e.env()'
cp "$R/run.json" "$T/run.orig"
printf '{"root": "%s", "config_path": "%s/factory.yaml", "graph": "g", "steps": {"design": {"endpoint": "rack"}}}\n' "$P" "$F" > "$R/run.json"
check "with no serve anywhere and a place in the frozen run, the arm is refused before it has a folder, by the smoke too" py '
import dataclasses
plain = dataclasses.replace(arm, name="lost", serve={}); e = engine()
try:
    e.run_cell(spec, plain, cell, T / "cells")
except ee.ConfigRefused as err:
    assert "arm lost" in str(err) and "serve: {default: [NAME]}" in str(err), err
else:
    raise AssertionError("it ran")
assert not (T / "cells" / f"lost-{cell.repeat}").exists() and "the arm lost" in e.refused_place(plain)'
cp "$T/run.orig" "$R/run.json"
check "an arm names its model apart from its entry; one that names no effort gets none written" py '
import dataclasses
c = ee.cell_config({}, dataclasses.replace(arm, model="qwen4-35b", layers=dict(arm.layers, reasoning={})))
assert c["roles"]["implementer"] == {"agent": "opencode", "model": "qwen4-35b"}, c'
check "a role the arm names in layers.harness.roles wins (a scripted implementer)" py '
import dataclasses, yaml
arm2 = dataclasses.replace(arm, layers=dict(arm.layers, harness={"roles": {"implementer": {"agent": "scripted", "model": "none", "options": {"script": "/s.yaml"}}}}))
base = yaml.safe_load((T / "base.yaml").read_text())
c = ee.cell_config(base, arm2)
assert c["roles"]["implementer"]["options"]["script"] == "/s.yaml", c'
check "the base config is not changed" py '
import yaml
before = (T / "base.yaml").read_text(); engine().run_cell(spec, arm, cell, T / "cells")
assert (T / "base.yaml").read_text() == before'
cellroot
export FAKE_SLEEP=30
check "a run over the time cap is stopped and is the time cap" py '
import time; t = time.time()
o = engine(time_cap_s=1).run_cell(spec, arm, cell, T / "cells")
assert o.failure == "time cap" and time.time() - t < 25, (o.failure, time.time() - t)'
cellroot
check "an interrupt during a cell stops its ygg run (B-479) and leaves no process behind" py '
import os, signal, threading, time
signal.signal(signal.SIGINT, er._raise_interrupted)
threading.Timer(1.5, os.kill, (os.getpid(), signal.SIGINT)).start()
t = time.time()
try:
    engine(time_cap_s=60).run_cell(spec, arm, cell, T / "cells"); raise AssertionError("not interrupted")
except er.Interrupted:
    pass
assert time.time() - t < 25, time.time() - t
pid = int((T / "log.pid").read_text())
try:
    os.kill(pid, 0); raise AssertionError("ygg still runs")
except ProcessLookupError:
    pass'
cellroot
export FAKE_EVENT='{"event":"task_done","ygg.task.id":"leaf-t001"}'
check "a cell stops its run when its task is done (the real implementer does not pause at the next task)" py '
import time; t = time.time()
o = engine(time_cap_s=60).run_cell(spec, arm, cell, T / "cells")
assert o.failure is None and time.time() - t < 25, (o.failure, time.time() - t)'
unset FAKE_SLEEP; cellroot
export FAKE_RC=3 FAKE_EVENT='{"event":"escalation","ygg.node.id":"leaf-t001-implement","ygg.note":"check-unavailable: the database is down"}'
check "a stop at an escalation of check-unavailable is that failure" py '
o = engine().run_cell(spec, arm, cell, T / "cells"); assert o.failure == "check-unavailable", o.failure'
cellroot
export FAKE_EVENT='{"event":"escalation","ygg.node.id":"leaf-t001-implement","ygg.note":"attempts-exhausted: 3 attempts ended"}' FAKE_METRICS="$M/invalid-doing.json"
check "a stop at attempts-exhausted is the model's: the task is blocked in the record, so the cell is a fail" py '
import experiment_kpis as ek
o = engine().run_cell(spec, arm, cell, T / "cells")
assert o.failure is None and ek.classify(o.metrics, o.task_id, o.failure) == ("fail", "task blocked"), (o.failure, ek.classify(o.metrics, o.task_id, o.failure))'
cellroot
export FAKE_RC=1 FAKE_EVENT="" FAKE_OUT="cudaMalloc failed: out of memory" FAKE_METRICS="$M/pass.json"
check "a failed run that says out of memory is that failure" py '
o = engine().run_cell(spec, arm, cell, T / "cells"); assert o.failure == "out of memory", o.failure'
cellroot
export FAKE_OUT="the model server: connection refused"
check "a failed run that cannot reach the server is that failure" py '
o = engine().run_cell(spec, arm, cell, T / "cells"); assert o.failure == "server unreachable", o.failure'
cellroot
export FAKE_RC=2 FAKE_OUT="ygg: factory.yaml: role implementer: refused"
check "a resume that ygg refuses (exit 2) stops the experiment with its message, not an invalid cell" py '
try:
    engine().run_cell(spec, arm, cell, T / "cells")
except ee.ResumeRefused as e:
    assert "role implementer: refused" in str(e), str(e)
else:
    raise AssertionError("no ResumeRefused")'
cellroot
export FAKE_RC=4 FAKE_OUT="paused at status-T002"
check "exit 4 with the task done is no failure (the freeze pauses at the next task too)" py '
o = engine().run_cell(spec, arm, cell, T / "cells"); assert o.failure is None'
cellroot
export FAKE_RC=0 FAKE_OUT=resumed
check "a second run of the same cell takes a folder of its own" py '
e = engine(); e.run_cell(spec, arm, cell, T / "cells"); e.run_cell(spec, arm, cell, T / "cells")
names = sorted(p.name for p in (T / "cells").iterdir()); assert len(names) == 2 and names[1].endswith(".try2"), names'
check "load goes through ygg-models.sh load ENTRY and is timed" py '
ok, why, s = engine().load("qwen4-35b-a3b"); assert ok and why == "" and s >= 0
assert (T / "log.models").read_text().strip().endswith("load qwen4-35b-a3b")'
export FAKE_LOAD_OUT="llama: cudaMalloc failed: out of memory"
check "a load that runs out of memory is reported as out of memory" py '
ok, why, s = engine().load("x"); assert not ok and why == "out of memory"'
export FAKE_LOAD_OUT="the model file is not there"
check "any other failed load gives the last line" py '
ok, why, s = engine().load("x"); assert not ok and why == "the model file is not there"'
check "env: the reviewer and the lab hash come from the config and the folder" py '
(T / "lab").mkdir(exist_ok=True); (T / "lab" / "a").write_text("1")
e = engine(lab=str(T / "lab")); env = e.env()
assert env["reviewer"] == "opencode:ref-reviewer" and len(env["lab_sha256"]) == 64 and "ygg_build" in env, env'
check "the module never names Mimir" bash -c "! grep -qi mimir '$SCRIPTS/experiment_engine.py'"
check "no run is started or answered with a terminal on standard input" stdin_none
[ -n "${SHARD:-}" ] || check "and the runs this test is about were made: resume" stdin_none resume
# The operator's config must stand where ygg takes it, though a cell gets a copy: yggdrasil's scripts/lib/ygg-endpoints.sh says so.
check "a config in a repository, or behind a link in one, is refused before a cell has a folder" py '
import subprocess
repo = T / "repo"; repo.mkdir(); subprocess.run(["git", "init", "-q", str(repo)], check=True)
(repo / "base.yaml").write_text((T / "base.yaml").read_text()); (T / "link.yaml").symlink_to(repo / "base.yaml"); (repo / "back.yaml").symlink_to(T / "base.yaml")
for bad in (repo / "base.yaml", T / "link.yaml", repo / "back.yaml"):
    e = ee.ExperimentEngine(models=str(T / "models.yaml"), frozen=str(T / "frozen"), ygg_config=str(bad), ygg=str(T / "ygg"), models_sh=str(T / "models.sh"))
    for call in (lambda: e.run_cell(spec, arm, cell, T / "placed"), lambda: e.refused_place(arm), lambda: ee.operator_config(bad)):
        try:
            call()
        except ee.ConfigRefused as err:
            assert str(bad) in str(err), err
        else:
            raise AssertionError(bad)
assert not (T / "placed").exists()'
check "with a yggdrasil that has no such helper it stops and says which file is missing" py '
import os
(T / "old" / "lib").mkdir(parents=True); os.environ["YGG_SCRIPTS"] = str(T / "old")
try:
    ee.operator_config(T / "base.yaml")
except ee.ConfigRefused as err:
    assert "ygg-endpoints.sh" in str(err) and "yggdrasil" in str(err), err
else:
    raise AssertionError("it was read")'
exit "$fail"
