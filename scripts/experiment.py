#!/usr/bin/env python3
# The loop experiments tool (design §7): plan, smoke, run, score, report and extend an experiment.
#   experiment.py plan   --spec FILE
#   experiment.py smoke  --spec FILE --ygg-config FILE --frozen DIR [--models FILE] [--ygg CMD] [--arm NAME] [--allow-not-fit]
#   experiment.py run    --spec FILE --out DIR --weights FILE [--models FILE] [--reuse ask|yes|no] [--reuse-from DIR]
#     run's real engine: --frozen DIR (project/ and factory.yaml of the free phase's pause) --ygg-config FILE (the cells'
#     base factory.yaml) [--ygg CMD (default $YGG_CMD or ygg)] [--time-cap SECONDS (1800)] [--lab DIR] [--state DIR] [--task ID]
#     The place of an arm is its `serve` in the spec, a run file that names endpoints of --ygg-config; else the `serve` of
#     --ygg-config; with neither, an arm is refused when the frozen run recorded a place. --models is the list
#     of ygg-models.sh, for an arm with an `entry` that it loads.
#   experiment.py score  --spec FILE --out DIR --weights FILE
#   experiment.py report --spec FILE --out DIR --weights FILE
#   experiment.py diagnose --spec FILE --out DIR --weights FILE [--judge-model NAME]   writes OUT/diagnostics.json
#   experiment.py extend --out DIR --repeats N
# SPEC is experiment.yaml (experiment_spec.py), OUT the experiment's folder (experiment_run.py). The weights file is the
# operator's, a mapping of a KPI name to a number; its sha256 must be the spec's `weights_sha256`, written before the
# first cell, so the weights cannot be chosen after the numbers are known. `run` runs the cells not yet written, asks
# before it reuses baseline cells of an earlier experiment in --reuse-from (--reuse yes|no answers for a script), and
# never reads or writes Mimir. `score` prints the verdicts; `report` also writes OUT/report.md. Exit 1: the baseline
# passes fewer than 2 of 3 of its cells, so nothing can be compared; exit 2: a usage error or a refused spec or weights.
# Needs PyYAML (uv run --no-project --with PyYAML==6.0.4 python -I experiment.py ...).
import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import experiment_diag as diag  # noqa: E402
import experiment_plan as ep  # noqa: E402
import experiment_report as er  # noqa: E402
import experiment_run as run  # noqa: E402
import experiment_score as sc  # noqa: E402
import experiment_spec as es  # noqa: E402
import yaml  # noqa: E402


def die(msg: str, code: int = 2) -> None:
    print(f"experiment: {msg}", file=sys.stderr)
    sys.exit(code)


def load(spec_path: str) -> es.Spec:
    try:
        return es.load_spec(spec_path)
    except es.SpecError as e:
        die(str(e))


def load_weights(path: str, spec: es.Spec) -> dict:
    data = Path(path).read_bytes()
    if hashlib.sha256(data).hexdigest() != spec.weights_sha256:
        die("the weights file is not the one the spec registered (its sha256 differs from weights_sha256)")
    weights = yaml.safe_load(data) or {}
    if not isinstance(weights, dict) or not all(isinstance(v, (int, float)) for v in weights.values()):
        die("the weights file must map a KPI name to a number")
    return weights


def results_for(spec: es.Spec, out: Path, weights: dict):
    spec = run.effective_spec(spec, out)
    cells = run.load_cells(out)
    base = [c for c in cells if c.arm == spec.baseline]
    if not sc.baseline_ok(base):
        return spec, cells, None, "the baseline passes fewer than 2 of 3 of its valid cells: nothing can be compared"
    results = {}
    for arm in spec.arms:
        if arm.name == spec.baseline:
            continue
        arm_cells = [c for c in cells if c.arm == arm.name]
        if arm_cells:
            results[arm.name] = sc.score_arm(spec, base, arm_cells, weights)
    return spec, cells, results, ""


def cmd_plan(a) -> int:
    for c in ep.plan_cells(load(a.spec)):
        print(f"{c.position} {c.arm} {c.repeat}")
    return 0


def cmd_smoke(a) -> int:
    args = [sys.executable, "-I", str(Path(__file__).with_name("experiment-smoke.py")), "--spec", a.spec,
            "--ygg-config", a.ygg_config, "--frozen", a.frozen]
    for flag, value in (("--models", a.models), ("--ygg", a.ygg)):
        if value:
            args += [flag, value]
    for arm in a.arm:
        args += ["--arm", arm]
    if a.allow_not_fit:
        args.append("--allow-not-fit")
    os.execv(sys.executable, args)


def cmd_run(a) -> int:
    spec = load(a.spec)
    load_weights(a.weights, spec)
    import experiment_engine  # noqa: PLC0415
    if not a.frozen or not a.ygg_config:
        die("the real engine needs --frozen DIR (the frozen project; see experiment-freeze-proof.sh) and --ygg-config FILE")
    if not a.models and any(arm.entry for arm in spec.arms):
        die("an arm has an entry that ygg-models.sh loads: --models names its list")
    try:
        experiment_engine.operator_config(a.ygg_config)
    except experiment_engine.ConfigRefused as e:
        die(str(e))
    engine = experiment_engine.ExperimentEngine(
        models=a.models, frozen=a.frozen, ygg_config=a.ygg_config, ygg=a.ygg or os.environ.get("YGG_CMD", "ygg"),
        time_cap_s=a.time_cap, lab=a.lab, state=a.state, task=a.task)
    try:
        for arm in spec.arms:
            engine.arm_place(arm)
    except (experiment_engine.ConfigRefused, experiment_engine.thaw.NotFrozen) as e:
        die(str(e))

    def ask(exp: str, n: int) -> bool:
        if not sys.stdin.isatty():
            return False
        return input(f"reuse {n} baseline cell(s) from {exp}? [y/N] ").strip().lower() in ("y", "yes")

    try:
        run.run_experiment(spec, a.spec, engine, Path(a.out), reuse=a.reuse,
                           reuse_from=Path(a.reuse_from) if a.reuse_from else None, ask=ask)
    except run.SpecChanged as e:
        die(str(e))
    except run.Interrupted as e:
        print(f"experiment: {e}; the cell in flight is written as invalid (interrupted), no other cell was started",
              file=sys.stderr)
        return 128 + e.signum
    return 0


def report_text(spec, cells, results, out: Path) -> str:
    """The text of OUT/report.md: derived from the cells alone, so a record can be checked against it."""
    notes = [f"{sum(c.cls == 'invalid' for c in cells)} invalid cell(s)"]
    first = next(iter(sorted((out / "cells").glob("*.json"))), None)
    build = json.loads(first.read_text()).get("ygg_build", "") if first else ""
    return er.render_report(spec, results, cells, notes, setup={"ygg_build": build})


def cmd_score(a, write: bool = False) -> int:
    spec = load(a.spec)
    weights = load_weights(a.weights, spec)
    out = Path(a.out)
    spec, cells, results, why = results_for(spec, out, weights)
    if results is None:
        print(f"experiment: {why}", file=sys.stderr)
        return 1
    for name, r in results.items():
        score = "-" if r.score is None else f"{r.score:.4g} ({r.score_kind})"
        print(f"{name}: pass rate {r.pass_rate if r.pass_rate is None else round(r.pass_rate, 2)}, "
              f"{r.closeness}, score {score}")
    if write:
        (out / "report.md").write_text(report_text(spec, cells, results, out))
        print(f"wrote {out / 'report.md'}")
    return 0


def cmd_diagnose(a) -> int:
    spec = load(a.spec)
    weights = load_weights(a.weights, spec)
    out = Path(a.out)
    spec = run.effective_spec(spec, out)
    records = [json.loads(p.read_text()) for p in sorted((out / "cells").glob("*.json")) if ".invalid-" not in p.name]
    reruns = len(list((out / "cells").glob("*.invalid-*.json")))
    d = diag.diagnostics(spec, records, {Path(a.weights).stem: weights}, judge_model=a.judge_model, invalid_reruns=reruns)
    (out / "diagnostics.json").write_text(json.dumps(d, indent=1, sort_keys=True) + "\n")
    print(f"wrote {out / 'diagnostics.json'}")
    return 0


def cmd_extend(a) -> int:
    run.extend(Path(a.out), a.repeats)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="the loop experiments tool")
    sub = ap.add_subparsers(dest="cmd", required=True)

    def add(name, **flags):
        p = sub.add_parser(name)
        for flag, kw in flags.items():
            p.add_argument("--" + flag.replace("_", "-"), **kw)
        return p

    add("plan", spec=dict(required=True))
    add("smoke", spec=dict(required=True), ygg_config=dict(required=True), frozen=dict(required=True),
        models=dict(default=None), ygg=dict(default=None), arm=dict(action="append", default=[]),
        allow_not_fit=dict(action="store_true"))
    add("run", spec=dict(required=True), out=dict(required=True), weights=dict(required=True),
        models=dict(default=None), reuse=dict(default="ask", choices=["ask", "yes", "no"]),
        reuse_from=dict(default=None), frozen=dict(default=None), ygg_config=dict(default=None),
        ygg=dict(default=None), time_cap=dict(default=1800, type=int), lab=dict(default=None), state=dict(default=None),
        task=dict(default=None))
    add("score", spec=dict(required=True), out=dict(required=True), weights=dict(required=True))
    add("report", spec=dict(required=True), out=dict(required=True), weights=dict(required=True))
    add("diagnose", spec=dict(required=True), out=dict(required=True), weights=dict(required=True),
        judge_model=dict(default=None))
    add("extend", out=dict(required=True), repeats=dict(required=True, type=int))
    a = ap.parse_args()
    return {"plan": cmd_plan, "smoke": cmd_smoke, "run": cmd_run, "score": cmd_score,
            "report": lambda x: cmd_score(x, write=True), "diagnose": cmd_diagnose, "extend": cmd_extend}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
