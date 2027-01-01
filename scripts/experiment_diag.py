"""The diagnostics of an experiment (loop experiments design §6), computed so that Retro B interprets numbers and does
not invent them.

    diagnostics(spec, records, weights_files, judge_model=None, invalid_reruns=0) -> dict

`records` are the cell records of the experiment (cells/*.json, as dicts); `weights_files` maps the name of each of the
operator's weights files to its mapping. Every value is JSON, and each diagnostic that needs more data than there is
says `available: false` and why, so a fast experiment's diagnostics are honest about what they cannot tell. The
noise floor is the baseline's own spread: the range of its passing cells and the difference of the medians of its first
and last half, each relative to the median. Standard library only.
"""
from __future__ import annotations

import statistics

from experiment_score import ROWS, CellResult, score_arm
from experiment_spec import differing_layers

MIN_FOR_NOISE = 4
DOMINATED = 0.6  # one KPI with more than this share of an arm's score decides it
ORDER_FLAG = 0.7  # |r| between a cell's position and its time above this is a trend


def _cells(records) -> list:
    return [CellResult(r["arm"], r["repeat"], r["class"], r.get("reason", ""), r.get("kpis", {})) for r in records]


def _values(records, arm, kpi) -> list:
    rs = sorted((r for r in records if r["arm"] == arm and r["class"] == "pass"), key=lambda r: r["repeat"])
    return [r["kpis"][kpi] for r in rs if r.get("kpis", {}).get(kpi) is not None]


def _pearson(xs, ys):
    if len(xs) < MIN_FOR_NOISE or len(set(xs)) < 2 or len(set(ys)) < 2:
        return None
    mx, my = statistics.fmean(xs), statistics.fmean(ys)
    cov = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    return cov / (sum((x - mx) ** 2 for x in xs) ** 0.5 * sum((y - my) ** 2 for y in ys) ** 0.5)


def _noise_floor(spec, records) -> dict:
    kpis = {}
    passing = [r for r in records if r["arm"] == spec.baseline and r["class"] == "pass"]
    for kpi in ROWS:
        vals = _values(records, spec.baseline, kpi)
        med = statistics.median(vals) if vals else 0
        if len(vals) < MIN_FOR_NOISE or med == 0:
            continue
        half = len(vals) // 2
        kpis[kpi] = {"range_rel": (max(vals) - min(vals)) / med,
                     "half_diff_rel": abs(statistics.median(vals[:half]) - statistics.median(vals[-half:])) / med}
    if len(passing) < MIN_FOR_NOISE:
        return {"available": False, "cells": len(passing),
                "why": f"needs {MIN_FOR_NOISE} or more passing baseline cells, it has {len(passing)}", "kpis": {}}
    return {"available": True, "cells": len(passing), "why": "", "kpis": kpis}


def _power(spec, records, noise) -> dict:
    n_arm = {a.name: sum(1 for r in records if r["arm"] == a.name and r["class"] == "pass")
             for a in spec.arms if a.name != spec.baseline}
    out = {"available": noise["available"], "why": noise["why"], "n_baseline": noise["cells"], "n_arm": n_arm,
           "min_detectable_relative": {k: v["range_rel"] for k, v in noise["kpis"].items()}}
    return out


def _gate(records) -> dict:
    valid = [r for r in records if r["class"] in ("pass", "fail")]
    passed = sum(r["class"] == "pass" for r in valid)
    state = ("no valid cells" if not valid else "all pass" if passed == len(valid)
             else "none pass" if passed == 0 else "mixed")
    return {"valid_cells": len(valid), "passed": passed, "state": state, "saturated": state in ("all pass", "none pass")}


def _per_arm(spec, records, weights):
    cells = _cells(records)
    base = [c for c in cells if c.arm == spec.baseline]
    return {a.name: score_arm(spec, base, [c for c in cells if c.arm == a.name], weights)
            for a in spec.arms if a.name != spec.baseline and any(c.arm == a.name for c in cells)}


def _clear_share(spec, records, weights) -> dict:
    out = {}
    for name, r in _per_arm(spec, records, weights).items():
        data = [row for row in r.rows.values() if row.label != "left out"]
        clear = sum(row.label.startswith("clear") or row.label in ("better", "worse") for row in data)
        out[name] = {"clear": clear, "with_data": len(data), "share": clear / len(data) if data else None}
    return out


def _order(records) -> dict:
    cells = [r for r in records if r["class"] == "pass" and r.get("kpis", {}).get("active_time_min") is not None]
    if len(cells) < MIN_FOR_NOISE:
        return {"available": False, "why": f"needs {MIN_FOR_NOISE} or more passing cells with a time", "position_r": {},
                "load_effect": None, "flagged": False}
    times = [r["kpis"]["active_time_min"] for r in cells]
    r = _pearson([c["position"] for c in cells], times)
    after = [t for c, t in zip(cells, times) if c.get("load_s", 0) > 0]
    other = [t for c, t in zip(cells, times) if not c.get("load_s", 0) > 0]
    load = {"after_load_mean": statistics.fmean(after), "no_load_mean": statistics.fmean(other)} if after and other else None
    return {"available": True, "why": "", "position_r": {"active_time_min": r}, "load_effect": load,
            "flagged": r is not None and abs(r) > ORDER_FLAG}


def _dominance(spec, records, weights_files) -> dict:
    by_weights, ranking = {}, {}
    for name, weights in weights_files.items():
        per_arm, scores = {}, {}
        for arm, r in _per_arm(spec, records, weights).items():
            clear = ("better", "worse") if spec.mode == "fast" else ("clear-better", "clear-worse")
            parts = {k: abs(weights[k] * row.d) for k, row in r.rows.items()
                     if k in weights and row.d is not None and row.label in clear}
            total = sum(parts.values())
            top = max(parts, key=parts.get) if parts and total else None
            share = parts[top] / total if top else None
            per_arm[arm] = {"top": top, "share": share, "dominated": share is not None and share > DOMINATED,
                            "score": r.score}
            scores[arm] = r.score if r.score is not None else float("-inf")
        by_weights[name] = per_arm
        ranking[name] = sorted(scores, key=lambda a: -scores[a])
    return {"by_weights": by_weights, "ranking": ranking}


def diagnostics(spec, records, weights_files, judge_model=None, invalid_reruns=0) -> dict:
    base = next(a for a in spec.arms if a.name == spec.baseline)
    noise = _noise_floor(spec, records)
    first = next(iter(weights_files.values()), {})
    return {
        "noise_floor": noise,
        "power": _power(spec, records, noise),
        "gate_saturation": _gate(records),
        "clear_share": _clear_share(spec, records, first),
        "order_effects": _order(records),
        "weight_dominance": _dominance(spec, records, weights_files),
        "judge_overlap": {"judge": judge_model, "overlap": bool(judge_model) and any(
            judge_model in (a.entry, a.model, a.layers["weights"].get("model")) for a in spec.arms)},
        "confounding": {a.name: {"layers": differing_layers(a, base), "confounded": len(differing_layers(a, base)) > 1}
                        for a in spec.arms if a.name != spec.baseline},
        "tooling_health": {"invalid_cells": sum(r["class"] == "invalid" for r in records),
                           "invalid_reruns": invalid_reruns, "failed_cells": sum(r["class"] == "fail" for r in records),
                           "reused_cells": sum(1 for r in records if r.get("reused_from"))},
    }
