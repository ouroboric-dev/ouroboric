"""The KPIs and the class of one cell (loop experiments design §5.3, §5.4), read from `ygg view metrics --json`.

    cell_kpis(metrics, task_id, compactions, upstream_ms=0)   the rows of §5.4 for the cell's task
    classify(metrics, task_id, run_failure)                   ("pass" | "fail" | "invalid", reason)

The record holds usage per task but the clock only per run, so the active time is the run's less `upstream_ms`, the
time the runner measured for the thawed upstream nodes. A KPI the record does not hold is None, never 0: a missing
value must not look like a good one. The cell's `compactions` come from the runner (Odin's count in the task's usage) and are None when the task is not in the record. Standard library only.
"""
from __future__ import annotations

import json

# What the runner reports when it, and not the model, broke the cell (§5.3). The time cap is the model's.
INFRASTRUCTURE = ("out of memory", "server unreachable", "check-unavailable")
TIME_CAP = "time cap"


class NoTask(Exception):
    """The record has no task with that id."""


def _task(metrics: dict, task_id: str) -> dict:
    for t in metrics.get("tasks") or []:
        if t.get("id") == task_id:
            return t
    raise NoTask(task_id)


def harness_repairs(metrics: dict) -> int:
    """The record's harness health of the whole run: repaired answers and blocked ones."""
    harness = metrics.get("harness") or {}
    return sum((harness.get("repaired") or {}).values()) + len(harness.get("blocked") or [])


def harness_causes(ledger_text: str, after_seq: int = 0) -> list:
    """Why the harness got in the way, one entry for each refused or repaired output of the lines after `after_seq`
    (the frozen run's own lines come before it): the node, the role, the attempt, Odin's result and its note. No model,
    provider or agent name: the entry goes into a record a blind reader sees. Unreadable lines are skipped."""
    out = []
    for line in ledger_text.splitlines():
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("event") not in ("output_refused", "output_repaired") or not isinstance(e.get("seq"), int) \
                or e["seq"] <= after_seq:
            continue
        out.append({"seq": e["seq"], "event": e["event"], "node": e.get("ygg.node.id", ""),
                    "role": e.get("gen_ai.agent.name", ""), "attempt": e.get("ygg.attempt"),
                    "result": e.get("ygg.result", ""), "note": e.get("ygg.note", "")})
    return out


def cell_kpis(metrics: dict, task_id: str, compactions, upstream_ms: int = 0, upstream_repairs: int = 0) -> dict:
    task = _task(metrics, task_id)
    usage = task.get("usage") or {}
    attempts = task.get("attempts")
    findings = task.get("findings")
    raised = sum(f.get("raised", 0) for f in findings) if findings is not None else None
    closed = sum(f.get("closed", 0) for f in findings) if findings is not None else None
    active = (metrics.get("time") or {}).get("active_ms")
    return {
        "active_time_min": None if active is None else (active - upstream_ms) / 60000,
        "turns": usage.get("turns"),
        "tokens_in": usage.get("in_tokens"),
        "tokens_out": usage.get("out_tokens"),
        "cost_usd": usage.get("cost_usd"),
        "attempts": attempts,
        "first_pass": None if attempts is None else (1.0 if attempts == 1 else 0.0),
        "findings_per_attempt": None if (raised is None or not attempts) else raised / attempts,
        "harness_repairs": max(0, harness_repairs(metrics) - upstream_repairs),
        "compactions": compactions,
        # Shown, not scored (§5.3). Raised less closed can run below zero when a finding is reopened.
        "findings_open_at_landing": None if raised is None else max(0, raised - closed),
    }


def classify(metrics: dict, task_id: str, run_failure) -> tuple:
    if run_failure in INFRASTRUCTURE:
        return "invalid", run_failure
    if run_failure == TIME_CAP:
        return "fail", TIME_CAP
    try:
        task = _task(metrics, task_id)
    except NoTask:
        return "invalid", "task not in the record"
    status = task.get("status")
    if status == "done":
        return "pass", ""
    if status == "blocked":
        return "fail", "task blocked"
    return "invalid", f"task {status or 'unknown'}, not finished"
