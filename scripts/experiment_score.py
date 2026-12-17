"""The score and the verdicts of an arm against the baseline (loop experiments design §5.3 to §5.5).

    score_arm(spec, baseline_cells, arm_cells, weights) -> ArmResult
    baseline_ok(baseline_cells) -> bool        at least 2 of 3 of its valid cells pass (§5.3)

Only valid cells count (an invalid one is the infrastructure's, §5.3) and the KPIs are read from passing cells. In full
mode a KPI is `clear-better` or `clear-worse` only when every cell of the arm is better, or worse, than every cell of
the baseline; `same` when every cell of both holds one value; else `inconclusive`. The score counts clear KPIs only and
says how many it left out. In fast mode (one cell per arm) nothing is clear: a KPI is `better`, `worse` or `same` by
its median, the score is `indicative`, and the verdict is a `screening:` one. The log-ratio of a count-like KPI (turns,
attempts, repairs, compactions, first pass) is of the medians plus one, so that a count that falls to zero scores a
finite amount; a continuous KPI's arm median is floored at 1% of the baseline's, and a zero baseline gives no ratio, so
the KPI is shown and not scored. Standard library only.
"""
from __future__ import annotations

import math
import statistics
from dataclasses import dataclass, field

# Which way each row improves, in the order the report prints them (§5.4). first_pass is the one higher-is-better KPI.
ROWS = ("active_time_min", "turns", "tokens_in", "tokens_out", "cost_usd", "attempts", "first_pass",
        "findings_per_attempt", "harness_repairs", "compactions")
HIGHER = {"first_pass"}
# The quality KPIs of the close-enough rule (§5.5), beside the pass rate; the speed and context KPIs of a win.
QUALITY = ("attempts", "harness_repairs")
SPEED = ("active_time_min", "turns", "compactions")
FLOOR = 0.01
# Counts that can be zero: their ratio is of the medians plus one (see the module's note).
COUNTS = {"turns", "attempts", "first_pass", "harness_repairs", "compactions"}


@dataclass(frozen=True)
class CellResult:
    arm: str
    repeat: int
    cls: str  # pass | fail | invalid
    reason: str
    kpis: dict


@dataclass
class Row:
    base_values: list
    arm_values: list
    base_median: float | None = None
    arm_median: float | None = None
    label: str = "left out"
    why: str = ""
    d: float | None = None  # ln(arm median / baseline median), when a ratio exists


@dataclass
class ArmResult:
    arm: str
    n_valid: int
    n_invalid: int
    pass_rate: float | None
    pass_label: str = ""  # better | worse | same, against the baseline's rate
    unreliable: bool = False
    rows: dict = field(default_factory=dict)
    score: float | None = None
    score_kind: str | None = None  # score | indicative
    inconclusive_count: int = 0
    closeness: str = ""
    wins: list = field(default_factory=list)


def _valid(cells) -> list:
    return [c for c in cells if c.cls in ("pass", "fail")]


def _rate(cells):
    v = _valid(cells)
    return None if not v else sum(c.cls == "pass" for c in v) / len(v)


def baseline_ok(cells) -> bool:
    v = _valid(cells)
    return bool(v) and sum(c.cls == "pass" for c in v) * 3 >= len(v) * 2


def _values(cells, kpi) -> list:
    return [c.kpis.get(kpi) for c in cells if c.cls == "pass" and c.kpis.get(kpi) is not None]


def _row(kpi: str, base_vals: list, arm_vals: list, fast: bool) -> Row:
    row = Row(base_vals, arm_vals)
    if not base_vals or not arm_vals:
        row.why = "no value in the baseline or in the arm"
        return row
    row.base_median, row.arm_median = statistics.median(base_vals), statistics.median(arm_vals)
    higher = kpi in HIGHER
    better = (lambda a, b: a > b) if higher else (lambda a, b: a < b)
    if len(set(base_vals) | set(arm_vals)) == 1:
        row.label, row.why = "same", "equal in every cell"
    elif fast:
        row.label = ("better" if better(row.arm_median, row.base_median)
                     else "worse" if better(row.base_median, row.arm_median) else "same")
    elif all(better(a, b) for a in arm_vals for b in base_vals):
        row.label = "clear-better"
    elif all(better(b, a) for a in arm_vals for b in base_vals):
        row.label = "clear-worse"
    else:
        row.label = "inconclusive"
    if kpi in COUNTS:
        row.d = math.log((row.arm_median + 1) / (row.base_median + 1))
    elif row.base_median == 0:
        row.why = (row.why + "; " if row.why else "") + "zero in the baseline, so no ratio and not scored"
    else:
        row.d = math.log(max(row.arm_median, FLOOR * row.base_median) / row.base_median)
    return row


def score_arm(spec, baseline_cells, arm_cells, weights) -> ArmResult:
    fast = spec.mode == "fast"
    arm_name = arm_cells[0].arm if arm_cells else "?"
    res = ArmResult(arm_name, len(_valid(arm_cells)), sum(c.cls == "invalid" for c in arm_cells), _rate(arm_cells))
    if not res.n_valid:
        res.closeness = "not scored: no valid cell"
        return res
    base_rate = _rate(baseline_cells)
    res.pass_label = ("better" if res.pass_rate > base_rate else "worse" if res.pass_rate < base_rate else "same")
    res.unreliable = res.pass_rate < base_rate
    for kpi in ROWS:
        res.rows[kpi] = _row(kpi, _values(baseline_cells, kpi), _values(arm_cells, kpi), fast)
    clear = ("better", "worse") if fast else ("clear-better", "clear-worse")
    total = 0.0
    for kpi, row in res.rows.items():
        if row.label == "inconclusive":
            res.inconclusive_count += 1
        weight = weights.get(kpi)
        if weight is None or row.d is None or row.label not in clear:
            continue
        total += -weight * (-1 if kpi in HIGHER else 1) * row.d
    res.score, res.score_kind = total, "indicative" if fast else "score"
    good = "better" if fast else "clear-better"
    res.wins = sorted(k for k in SPEED if res.rows[k].label == good)
    res.closeness = _screening(res) if fast else _closeness(res)
    return res


def _closeness(res: ArmResult) -> str:
    """§5.5: close enough only with evidence on every quality KPI, never from noise."""
    labels = [res.rows[k].label for k in QUALITY]
    if res.pass_label == "worse" or "clear-worse" in labels:
        return "not close enough"
    if res.pass_label in ("better", "same") and all(label in ("clear-better", "same") for label in labels):
        return "close enough"
    return "inconclusive"


def _screening(res: ArmResult) -> str:
    labels = [res.rows[k].label for k in QUALITY]
    if res.pass_label == "worse" or "worse" in labels:
        return "screening: worse"
    others = [r.label for r in res.rows.values()]
    if "better" in others or res.pass_label == "better":
        return "screening: promising"
    return "screening: unclear"
