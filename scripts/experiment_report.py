"""The report of an experiment (loop experiments design §5.6, §7): derived, never written by hand.

    render_report(spec, results, cells, notes, setup=None) -> str

The text is a pure function of its arguments: no time stamp, no absolute path, no name of the operator, so that
`experiment-record.py --check` can render it again from the cells and compare (STALE REPORT). The setup, if given, is a
mapping of names to values (the Ygg build, the lab graph's hash and so on), printed sorted. Standard library only.
"""
from __future__ import annotations

from experiment_score import ROWS, ArmResult
from experiment_spec import Spec, differing_layers, layer_hashes


def _num(x) -> str:
    return "-" if x is None else f"{x:.4g}"


def _table(head: list, rows: list) -> list:
    out = ["| " + " | ".join(head) + " |", "|" + "|".join(" --- " for _ in head) + "|"]
    out += ["| " + " | ".join(str(c) for c in r) + " |" for r in rows]
    return out


def _percent(x) -> str:
    return "-" if x is None else f"{x * 100:.0f}%"


def render_report(spec: Spec, results: dict, cells: list, notes: list, setup=None) -> str:
    arms = {a.name: a for a in spec.arms}
    base = arms[spec.baseline]
    out = [f"# Experiment {spec.id}", ""]
    out += [f"- mode: {spec.mode}; method version {spec.method_version}; seed {spec.seed}",
            f"- task: {spec.task} (version {spec.task_version}); baseline: {spec.baseline}",
            f"- weights: sha256 {spec.weights_sha256[:12]}"]
    out += [f"- {k}: {v}" for k, v in sorted((setup or {}).items())]
    out += ["", "## Arms", ""]
    out += _table(["arm", "differs from the baseline in", "weights", "context", "cells"],
                  [[a.name,
                    "-" if a.name == spec.baseline else (", ".join(differing_layers(a, base)) or "nothing"),
                    f"{a.layers['weights'].get('quant', '?')} ({layer_hashes(a)['weights'][:8]})",
                    a.layers["engine"].get("context", "?"),
                    spec.repeats[a.name]] for a in spec.arms])
    out += ["", "## Results", ""]
    base_cells = [c for c in cells if c.arm == spec.baseline]
    base_valid = [c for c in base_cells if c.cls in ("pass", "fail")]
    rate = (sum(c.cls == "pass" for c in base_valid) / len(base_valid)) if base_valid else None
    rows = [[spec.baseline + " (baseline)", len(base_valid), len(base_cells) - len(base_valid), _percent(rate), "-", "-", "-", "-"]]
    for a in spec.arms:
        if a.name == spec.baseline:
            continue
        r: ArmResult | None = results.get(a.name)
        if r is None:
            rows.append([a.name, 0, 0, "-", "-", "does not fit or not run", "-", "-"])
            continue
        score = "-" if r.score is None else f"{_num(r.score)} ({r.score_kind})"
        rows.append([a.name, r.n_valid, r.n_invalid, _percent(r.pass_rate), "yes" if r.unreliable else "no",
                     r.closeness, score, ", ".join(r.wins) or "-"])
    out += _table(["arm", "valid cells", "invalid", "pass rate", "unreliable", "verdict", "score", "wins"], rows)
    out += ["", "## KPIs", "", "Median, then each passing cell's value, then the label against the baseline.", ""]
    head = ["KPI", spec.baseline + " (baseline)"] + [a.name for a in spec.arms if a.name != spec.baseline]
    body = []
    for kpi in ROWS:
        line = [kpi]
        shown = False
        for name in [spec.baseline] + [a.name for a in spec.arms if a.name != spec.baseline]:
            vals = [c.kpis.get(kpi) for c in cells if c.arm == name and c.cls == "pass" and c.kpis.get(kpi) is not None]
            if not vals:
                line.append("-")
                continue
            shown = True
            vals_text = ", ".join(_num(v) for v in vals)
            if name == spec.baseline or name not in results:
                line.append(f"{_num(sorted(vals)[len(vals) // 2])} ({vals_text})")
            else:
                row = results[name].rows.get(kpi)
                line.append(f"{_num(row.arm_median)} ({vals_text}) {row.label}" if row else f"({vals_text})")
        if shown:
            body.append(line)
    out += _table(head, body)
    out += ["", "## Cells", ""]
    out += _table(["arm", "repeat", "class", "reason"],
                  [[c.arm, c.repeat, c.cls, c.reason or "-"] for c in sorted(cells, key=lambda c: (c.arm, c.repeat))])
    if notes:
        out += ["", "## Notes", ""] + [f"- {n}" for n in notes]
    return "\n".join(out) + "\n"
