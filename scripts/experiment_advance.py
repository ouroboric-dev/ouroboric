#!/usr/bin/env python3
"""Advance a frozen task: land the tasks before the cells' task, for real (loop experiments design §5.2, §7).

    python experiment_advance.py --frozen DIR --out DIR --ygg-config FILE --model NAME --until TASK
                                 [--serve WHERE] [--ygg CMD] [--time-cap SECONDS] [--continue]

The frozen task of `experiment-frozen-task.sh` pauses at the first task of the plan. A task later in the plan needs the
tasks before it in the project, so the setup lands them with a real implementer: the baseline's model, by the name that
the endpoints of --ygg-config give it, on the same `cell_config` a cell uses (the arm's model, `gates: {escalation:
stop}`). No effort is written, so ygg takes the highest that the endpoint's entry lists. WHERE goes to `ygg run resume
--serve`: a run file, or names of endpoints with commas between. Without it the `serve` of --ygg-config goes there, as
DIR/serve.yaml (so --continue takes --serve again when the first start had one); with neither, a frozen run that recorded a
place is refused, since the setup would run there and nothing says so. The setup stops the run with SIGINT as soon as the
ledger has task_done for TASK's predecessor (the last task before TASK in features.json). DIR (--out) is then a frozen folder
as the cells take it: project/, factory.yaml and frozen.txt (the original facts, then the next task, the landed tasks, the
attempts and the active time of the setup). The setup is part of the frozen task and is no cell: it is not scored, and
the cells subtract its active time and harness repairs (`upstream_ms`, `upstream_repairs` of experiment_engine).
--continue resumes in DIR/project itself (a setup that stopped, after the operator's decision) instead of thawing --frozen
again. Exit 0 the tasks before TASK are done, 1 the run stopped or ended before that (the last escalation or the exit code is
printed), 2 refused. The run's output goes to DIR/setup-N.txt. The landing is the model's work, so it is not repeatable:
what is repeatable is the frozen task it starts from (`experiment-frozen-task.sh --source-outputs`); frozen.txt holds the
hash of the leaf commits the setup left. Needs PyYAML.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from datetime import datetime
from pathlib import Path

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python -I does not put the script's folder on the path
import experiment_engine as ee  # noqa: E402
import experiment_thaw as thaw  # noqa: E402
from experiment_spec import Arm  # noqa: E402


def _tasks(project: Path) -> list:
    return json.loads((project / ".factory" / "features.json").read_text())["tasks"]


def _ledger(project: Path) -> list:
    path = next(iter(sorted((project / ".factory" / "runs").glob("*/ledger.jsonl"))), None)
    return [json.loads(ln) for ln in path.read_text().splitlines() if ln.strip()] if path else []


def _t(stamp: str) -> float:
    return datetime.fromisoformat(stamp.replace("Z", "+00:00")[:26] + "+00:00").timestamp()


def _leaf_heads(project: Path) -> str:
    """The commits of the project's leaves, for frozen.txt: the setup's code is not repeatable, its hashes name it."""
    out = []
    for git in sorted(project.glob("repos/*/.git")):
        r = subprocess.run(["git", "-C", str(git.parent), "rev-parse", "HEAD"], capture_output=True, text=True)
        if r.returncode == 0:
            out.append(f"{git.parent.name}={r.stdout.strip()}")
    return " ".join(out)


def advance(frozen, out, ygg_config, model, until, serve=None, ygg="ygg", time_cap_s=7200, cont=False) -> int:
    frozen, out = Path(frozen).resolve(), Path(out).resolve()
    try:
        base = ee.operator_config(ygg_config)
    except ee.ConfigRefused as e:
        print(f"experiment-advance: {e}", file=sys.stderr)
        return 2
    proj = out / "project"
    where = ["--serve", serve] if serve else None
    try:
        if where is None:
            state = ee.ExperimentEngine(frozen=out if cont else frozen)._frozen_state()
            chosen = ee.place({}, base, state, "the setup")
    except (thaw.NotFrozen, ee.ConfigRefused) as e:
        print(f"experiment-advance: {e}", file=sys.stderr)
        return 2
    if cont:
        if not proj.is_dir():
            print(f"experiment-advance: --continue, but {proj} is not there", file=sys.stderr)
            return 2
    else:
        if proj.exists():
            print(f"experiment-advance: {proj} is there already (--continue resumes in it)", file=sys.stderr)
            return 2
        try:
            thaw.thaw(frozen, out)
        except thaw.NotFrozen as e:
            print(f"experiment-advance: {e}", file=sys.stderr)
            return 2
        for name in ("frozen.txt", "replay.yaml"):
            if (frozen / name).exists():
                (out / name).write_bytes((frozen / name).read_bytes())
    tasks = [t["id"] for t in _tasks(proj)]
    if until not in tasks or tasks.index(until) == 0:
        print(f"experiment-advance: {until} is not a task after the first of {', '.join(tasks)}", file=sys.stderr)
        return 2
    last = tasks[tasks.index(until) - 1]
    cfg = ee.cell_config(base, Arm("setup", {}, model=model))
    ee.write_config(out / "factory.yaml", cfg)
    eng = ee.ExperimentEngine(frozen=out, ygg_config=ygg_config, ygg=ygg, time_cap_s=time_cap_s)
    run_id = eng._frozen_run()
    ledger = proj / ".factory" / "runs" / run_id / "ledger.jsonl"
    n = 1
    while (out / f"setup-{n}.txt").exists():
        n += 1
    rc, text, timed_out = eng._ygg("run", "resume", run_id, "--project", str(proj), *(where or ee.serve_args(out, chosen)),
                                   timeout=time_cap_s,
                                   stop_when=lambda: eng._task_done(ledger, last))
    (out / f"setup-{n}.txt").write_text(text)
    metrics = eng._metrics(run_id, proj)
    status = {t["id"]: t.get("status") for t in _tasks(proj)}
    landed = [t for t in tasks if status.get(t) == "done"]
    if status.get(last) != "done":
        stop = ""
        for ev in _ledger(proj):
            if ev.get("event") == "escalation":
                stop = f"{ev.get('ygg.node.id')}: {ev.get('ygg.note', '')}"
        print(f"experiment-advance: the setup ended with exit {rc}{' (time cap)' if timed_out else ''} before {last} was done; "
              f"done: {' '.join(landed) or 'none'}; last escalation: {stop or 'none'}", file=sys.stderr)
        return 1
    done_at = {}
    for ev in _ledger(proj):
        if ev.get("event") == "task_done":
            done_at[str(ev.get("ygg.task.id", "")).lower()] = ev.get("time")
    per_task = {t["id"]: t for t in metrics.get("tasks") or []}
    lines = [f"task: {until}", f"landed: {' '.join(t for t in tasks if status.get(t) == 'done')}",
             f"setup_active_ms: {(metrics.get('time') or {}).get('active_ms', 0)}"]
    prev = None
    for t in tasks:
        if status.get(t) != "done":
            continue
        at = done_at.get(t.lower())
        wall = "" if not (at and prev) else f" wall_min_since_previous={((_t(at) - _t(prev)) / 60):.1f}"
        lines.append(f"setup_task: {t} attempts={per_task.get(t, {}).get('attempts')} "
                     f"turns={(per_task.get(t, {}).get('usage') or {}).get('turns')}{wall}")
        prev = at or prev
    lines.append(f"leaf_heads: {_leaf_heads(proj)}")
    old = (out / "frozen.txt").read_text().splitlines() if (out / "frozen.txt").exists() else []
    keep = [ln for ln in old if ln.split(":")[0] not in ("task", "landed", "setup_active_ms", "setup_task", "leaf_heads")]
    (out / "frozen.txt").write_text("\n".join(keep + lines) + "\n")
    print(f"experiment-advance: landed {' '.join(t for t in tasks if status.get(t) == 'done')}; the frozen task is {until}: {out}")
    return 0


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="land the tasks before a task, for real, in a copy of a frozen task")
    ap.add_argument("--frozen", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--ygg-config", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--until", required=True)
    ap.add_argument("--serve")
    ap.add_argument("--ygg", default="ygg")
    ap.add_argument("--time-cap", type=int, default=7200)
    ap.add_argument("--continue", dest="cont", action="store_true")
    a = ap.parse_args(argv)
    return advance(a.frozen, a.out, a.ygg_config, a.model, a.until, a.serve, a.ygg, a.time_cap, a.cont)


if __name__ == "__main__":
    sys.exit(main())
