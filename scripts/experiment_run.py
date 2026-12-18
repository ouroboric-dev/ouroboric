"""The cell loop of an experiment (loop experiments design §5.3, §5.8, §7 step 2).

    run_experiment(spec, spec_path, engine, out, reuse, reuse_from, ask)   run the cells that are not written yet
    load_cells(out)  -> [CellResult]                                       the cells for the scorer
    extend(out, n)                                                         add n repeats to every arm

The engine is an object with `env() -> dict`, `load(entry) -> (ok, reason, seconds)` and
`run_cell(spec, arm, cell, project) -> Outcome`; ExperimentEngine in experiment_engine.py is the real one, and the tests
use a fake. `out` is the experiment's folder: experiment.yaml (a copy of the spec), spec.sha256, extend.json, project/
(the one project folder every cell is a run in) and cells/<arm>-<repeat>.json, one immutable record per cell
(ygg.experiment-cell/v1). The loop reads the earlier experiments' cells only through `reuse_from`, a folder of finished
experiments, and only to copy baseline cells the operator said yes to. Standard library plus PyYAML (through the spec).
"""
from __future__ import annotations

import dataclasses
import hashlib
import json
import shutil
import signal
import threading
from dataclasses import dataclass, field
from pathlib import Path

import experiment_kpis as ek
import experiment_plan as ep
import experiment_spec as es
from experiment_score import CellResult

SCHEMA = "ygg.experiment-cell/v1"
INVALID_RERUNS = 1  # an invalid cell is run once more (§5.3)


class Interrupted(Exception):
    """SIGINT or SIGTERM reached the run (B-479): the cell in flight is written as invalid, and no other cell starts."""

    def __init__(self, signum: int):
        super().__init__(f"interrupted by {signal.Signals(signum).name}")
        self.signum = signum


def _raise_interrupted(signum, _frame):
    raise Interrupted(signum)


class SpecChanged(Exception):
    """The spec differs from the one the first cell was run under (§5.6: the spec comes first)."""


@dataclass
class Outcome:
    run_id: str
    failure: str | None  # "time cap", "out of memory", "server unreachable", "check-unavailable", or None
    metrics: dict
    ledger_sha256: str
    upstream_ms: int
    compactions: int | None
    ygg_build: str
    task_id: str
    upstream_repairs: int = 0  # the frozen run's own harness repairs (a setup that landed tasks for real); taken off
    harness_causes: list = field(default_factory=list)  # why the harness got in the way, from the cell's own ledger lines


def _sha(path) -> str:
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _write(path: Path, doc: dict) -> None:
    path.write_text(json.dumps(doc, indent=1, sort_keys=True) + "\n")


def effective_spec(spec: es.Spec, out: Path) -> es.Spec:
    """The spec with the repeats that `extend` added; with three or more cells an arm is judged as in full mode."""
    path = out / "extend.json"
    extra = json.loads(path.read_text())["extra"] if path.exists() else 0
    if not extra:
        return spec
    repeats = {arm: n + extra for arm, n in spec.repeats.items()}
    mode = "full" if min(repeats.values()) >= es.ARM_REPEATS else spec.mode
    return dataclasses.replace(spec, repeats=repeats, mode=mode)


def extend(out: Path, n: int) -> None:
    path = Path(out) / "extend.json"
    before = json.loads(path.read_text())["extra"] if path.exists() else 0
    _write(path, {"extra": before + n})


def _guard(spec_path, out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    (out / "cells").mkdir(exist_ok=True)
    mark, now = out / "spec.sha256", _sha(spec_path)
    if mark.exists():
        if mark.read_text().strip() != now:
            raise SpecChanged("the spec differs from the one the first cell was run under")
        return
    shutil.copyfile(spec_path, out / "experiment.yaml")
    mark.write_text(now + "\n")


def find_reusable(spec: es.Spec, env: dict, reuse_from: Path, exclude: Path):
    """The earlier experiment whose baseline cells carry the key of this baseline, or None."""
    base = next(a for a in spec.arms if a.name == spec.baseline)
    key = es.comparability_key(spec, base, env)
    for exp in sorted(p for p in Path(reuse_from).iterdir() if p.is_dir() and p.resolve() != exclude.resolve()):
        recs = []
        for path in sorted((exp / "cells").glob("*.json")) if (exp / "cells").is_dir() else []:
            if ".invalid-" in path.name:
                continue
            rec = json.loads(path.read_text())
            if rec.get("comparability_sha256") == key and rec.get("class") in ("pass", "fail") and not rec.get("reused_from"):
                recs.append(rec)
        if recs:
            return exp.name, recs
    return None


def _reuse(spec, env, out, reuse, reuse_from, ask) -> None:
    if reuse == "no" or not reuse_from:
        return
    found = find_reusable(spec, env, Path(reuse_from), out)
    if not found:
        return
    exp, recs = found
    if not (reuse == "yes" or (ask is not None and ask(exp, len(recs)))):
        return
    for rec in recs[: spec.repeats[spec.baseline]]:
        rec = dict(rec, arm=spec.baseline, reused_from=exp)
        path = out / "cells" / f"{spec.baseline}-{rec['repeat']}.json"
        if not path.exists():
            _write(path, rec)


def run_experiment(spec, spec_path, engine, out, reuse="ask", reuse_from=None, ask=None) -> None:
    """Runs the cells. A SIGINT or SIGTERM raises Interrupted: a shell that backgrounds the run starts it with SIGINT
    ignored, so the handlers are set here, and put back when the loop ends."""
    if threading.current_thread() is not threading.main_thread():
        return _run_experiment(spec, spec_path, engine, out, reuse, reuse_from, ask)
    old = {s: signal.signal(s, _raise_interrupted) for s in (signal.SIGINT, signal.SIGTERM)}
    try:
        return _run_experiment(spec, spec_path, engine, out, reuse, reuse_from, ask)
    finally:
        for s, h in old.items():
            signal.signal(s, h)


def _run_experiment(spec, spec_path, engine, out, reuse, reuse_from, ask) -> None:
    out = Path(out)
    _guard(spec_path, out)
    spec = effective_spec(spec, out)
    env = engine.env()
    _reuse(spec, env, out, reuse, reuse_from, ask)
    arms = {a.name: a for a in spec.arms}
    loaded = None
    for cell in ep.plan_cells(spec):
        path = out / "cells" / f"{cell.arm}-{cell.repeat}.json"
        if path.exists():
            continue
        arm = arms[cell.arm]
        rec = {"schema": SCHEMA, "experiment": spec.id, "arm": arm.name, "repeat": cell.repeat,
               "position": cell.position, "layer_hashes": es.layer_hashes(arm),
               "comparability_sha256": es.comparability_key(spec, arm, env), "spec_sha256": _sha(out / "experiment.yaml")}
        for attempt in range(1 + INVALID_RERUNS):
            try:
                done, loaded = _attempt(spec, arm, cell, engine, out, rec, loaded)
            except Interrupted:
                # not the cell's record: a rerun starts the cell again; the scorer skips ".invalid-" files
                _write(out / "cells" / f"{cell.arm}-{cell.repeat}.invalid-interrupted.json",
                       dict(rec, load_s=0.0, kpis={}, **{"class": "invalid", "reason": "interrupted"}))
                raise
            if done["class"] != "invalid" or attempt == INVALID_RERUNS:
                break
            _write(out / "cells" / f"{cell.arm}-{cell.repeat}.invalid-{attempt + 1}.json", done)
            loaded = None  # a broken session is not trusted to still hold the model
        _write(path, done)


def _attempt(spec, arm, cell, engine, out, rec, loaded):
    rec = dict(rec, load_s=0.0)
    if loaded != arm.entry:
        ok, why, seconds = engine.load(arm.entry)
        rec["load_s"] = seconds
        if not ok:
            return dict(rec, **{"class": "invalid", "reason": why, "kpis": {}}), None
    outcome = engine.run_cell(spec, arm, cell, out / "project")
    rec.update(run_id=outcome.run_id, ygg_build=outcome.ygg_build, ledger_sha256=outcome.ledger_sha256,
               upstream_ms=outcome.upstream_ms, upstream_repairs=outcome.upstream_repairs, task_id=outcome.task_id,
               harness_causes=outcome.harness_causes)
    cls, why = ek.classify(outcome.metrics, outcome.task_id, outcome.failure)
    try:
        kpis = ek.cell_kpis(outcome.metrics, outcome.task_id, outcome.compactions, outcome.upstream_ms,
                             outcome.upstream_repairs)
    except ek.NoTask:
        kpis = {}
    return dict(rec, **{"class": cls, "reason": why, "kpis": kpis}), arm.entry


def load_cells(out) -> list:
    cells = []
    for path in sorted(Path(out, "cells").glob("*.json")):
        if ".invalid-" in path.name:
            continue
        r = json.loads(path.read_text())
        cells.append(CellResult(r["arm"], r["repeat"], r["class"], r.get("reason", ""), r.get("kpis", {})))
    return sorted(cells, key=lambda c: (c.arm, c.repeat))
