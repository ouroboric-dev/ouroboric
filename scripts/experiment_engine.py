"""The real engine of the loop experiments (design §5.2 freeze and thaw, §5.3 failures, LX-T07 and LX-T09).

    ExperimentEngine(models, frozen, ygg_config, ...)    what experiment_run.run_experiment takes as its engine
      env()          the Ygg build, the lab and the reference reviewer, for the comparability key
      load(entry)    `ygg-models.sh load ENTRY`, timed; returns (ok, reason, seconds)
      run_cell(...)  thaw the frozen project into a folder of its own, write the cell's factory.yaml, `ygg run resume`,
                     read `ygg view metrics --json`, and return an experiment_run.Outcome

FROZEN is a folder with `project/` (the project the free phase paused in, at the first session of every task: see
experiment-freeze.py) and `factory.yaml` (the config that run used). YGG_CONFIG is the cell's base config (sandbox, realms,
graphs, budget, the roles that do not change, such as the reference reviewer and the models file). A cell sets on it:
the implementer role from the arm (`layers.harness.roles.implementer` if the arm names one, else an opencode role on the
local model of the arm's entry (the effort is the model list's), any other role the arm's
`layers.harness.roles` names, `gates: {escalation: stop}` so a loop that gave up stops the run, and no other change.
Each cell is a project folder of its own, `<project>/<arm>-<repeat>/project`, because `ygg run resume` takes only the project
a run names as its root (experiment_thaw.py rewrites that). The active time of a cell excludes the free phase: `upstream_ms`
is the active time of the frozen run, read once with `ygg view metrics`.

Failures (Outcome.failure, experiment_kpis.INFRASTRUCTURE and TIME_CAP): the wall time cap (`timeout`) is "time cap"; a
run that stops (exit 3) at an escalation whose reason starts with `check-unavailable` is "check-unavailable"; an
`attempts-exhausted` escalation is the model's: the task is shown blocked in the metrics of the cell. A resume that ygg refuses (exit 2) raises ResumeRefused. A resume that fails
(exit 1) with "out of memory" in its output is "out of memory", and with "unreachable", "connection refused" or "timed
out" in it "server unreachable". Exit 4 is fine when the cell's task is done (the freeze pauses at the next task too). The cell stops the run itself, with SIGINT, as soon as the ledger has task_done for its task (the real implementer does not pause at the next task).
The task of a cell is TASK, else the first task of the frozen project's features.json that is not done. Standard
library plus PyYAML.
"""
from __future__ import annotations

import copy
import hashlib
import json
import os
import re
import shlex
import signal
import subprocess
import threading
import time
from pathlib import Path

import yaml

import experiment_kpis as ek
import experiment_thaw as thaw
from experiment_run import Outcome

HERE = Path(__file__).resolve().parent
OOM = re.compile(r"out of memory|cudamalloc|failed to allocate", re.I)
UNREACHABLE = re.compile(r"unreachable|connection refused|connection reset|timed out|no route to host", re.I)
DEFAULT_CAP_S = 1800  # a cell of the fast kind is 5 to 10 minutes; 30 is the most the baseline may take (§5.2)


def _sha(path) -> str:
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def cell_config(base: dict, arm, models: str | None) -> dict:
    """The config of one cell: the base, with the arm's roles and the stop at an escalation."""
    cfg = copy.deepcopy(base)
    roles = cfg.setdefault("roles", {})
    harness = arm.layers.get("harness") or {}
    given = dict(harness.get("roles") or {})
    if "implementer" not in given and arm.entry:
        role = {"agent": "opencode", "model": f"local/{arm.entry}"}
        # No `reasoning` here: ygg refuses one on a local model (exit 2); the effort is the model list's `reasoning-effort`.
        given["implementer"] = role
    for name, role in given.items():
        roles[name] = dict(role)
    if models and any(str(r.get("model", "")).startswith("local/") for r in roles.values()):
        cfg["models"] = {"file": str(models)}
    cfg.setdefault("gates", {})["escalation"] = "stop"
    return cfg


class ResumeRefused(Exception):
    """`ygg run resume` refused the cell's config or arguments (exit 2): a fault of the setup, not a result, so no cell is written."""


class ExperimentEngine:
    def __init__(self, models=None, frozen=None, ygg_config=None, ygg="ygg", time_cap_s=DEFAULT_CAP_S, lab=None,
                 models_sh=None, state=None, task=None):
        self.models, self.frozen, self.ygg_config = models, frozen, ygg_config
        self.ygg, self.time_cap_s, self.lab = shlex.split(ygg) if isinstance(ygg, str) else list(ygg), time_cap_s, lab
        self.models_sh = models_sh or os.environ.get("YGG_MODELS_SH") or str(HERE / "ygg-models.sh")
        self.state, self.task = state, task
        self._upstream = None
        self._upstream_repairs = 0
        self._env_cache = None

    # -- processes ---------------------------------------------------------------------------------------------
    def _env(self) -> dict:
        env = dict(os.environ)
        if self.state:
            env["XDG_STATE_HOME"] = str(self.state)
        return env

    def _ygg(self, *args, timeout=None, stop_when=None):
        """Runs ygg; on a timeout it is sent SIGINT (it stops its sandboxes), then killed. Returns (rc, output, timed_out).
        stop_when, polled every 2 seconds, says the run has what it was for: ygg is sent SIGINT then, and it is no timeout."""
        # no terminal on standard input: ygg with one leaves a process that waits for an answer
        proc = subprocess.Popen([*self.ygg, *args], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                env=self._env(), start_new_session=True)
        # the output is read on a thread, so that a full pipe cannot stop ygg while this loop polls
        chunks = []
        reader = threading.Thread(target=lambda: chunks.append(proc.stdout.read()), daemon=True)
        reader.start()
        deadline = None if timeout is None else time.monotonic() + timeout
        timed_out = stopped = False
        try:
            while proc.poll() is None:
                if deadline is not None and time.monotonic() > deadline:
                    timed_out = True
                    break
                if stop_when is not None and stop_when():
                    stopped = True
                    break
                time.sleep(0.5 if timeout is not None and timeout < 10 else 2)
        except BaseException:  # an interrupt (B-479): ygg is sent SIGINT as on a timeout, so it stops its sandboxes
            self._stop(proc)
            raise
        if timed_out or stopped:
            self._stop(proc)
        reader.join()
        return proc.returncode, "".join(chunks), timed_out

    @staticmethod
    def _stop(proc) -> None:
        """SIGINT to ygg's group (it stops its sandboxes), then SIGKILL after two minutes."""
        try:
            os.killpg(proc.pid, signal.SIGINT)
            proc.wait(timeout=120)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
        except ProcessLookupError:
            proc.wait()

    def _metrics(self, run_id: str, project) -> dict:
        rc, out, _ = self._ygg("view", "metrics", run_id, "--json", "--project", str(project), timeout=300)
        try:
            return json.loads(out)
        except ValueError:
            return {}

    # -- the engine --------------------------------------------------------------------------------------------
    def _frozen_run(self) -> str:
        runs = sorted(p.name for p in (Path(self.frozen) / "project" / ".factory" / "runs").iterdir() if p.is_dir())
        return runs[-1]

    def task_id(self) -> str:
        if self.task:
            return self.task
        feats = json.loads((Path(self.frozen) / "project" / ".factory" / "features.json").read_text())
        return next(t["id"] for t in feats["tasks"] if t.get("status") != "done")

    def upstream_ms(self) -> int:
        if self._upstream is None:
            m = self._metrics(self._frozen_run(), Path(self.frozen) / "project")
            self._upstream = int((m.get("time") or {}).get("active_ms") or 0)
            # The record's harness section is the run's, so the repairs of a setup that landed tasks for real are the
            # frozen run's own, and a cell's are what it adds.
            self._upstream_repairs = ek.harness_repairs(m)
        return self._upstream

    def upstream_repairs(self) -> int:
        self.upstream_ms()
        return self._upstream_repairs

    def env(self) -> dict:
        if self._env_cache is not None:
            return self._env_cache
        binary = None
        exe = subprocess.run(["bash", "-c", f"command -v {shlex.quote(self.ygg[0])}"], capture_output=True, text=True).stdout.strip()
        if exe:
            binary = Path(os.path.realpath(exe))
        facts = binary.with_name(binary.name + ".build.txt") if binary else None
        if facts and facts.exists():
            build = _sha(facts)[:16]
        elif binary and binary.is_file():
            build = _sha(binary)[:16]
        else:
            build = ""
        reviewer = ""
        if self.ygg_config:
            role = (yaml.safe_load(Path(self.ygg_config).read_text()).get("roles") or {}).get("reviewer") or {}
            reviewer = f"{role.get('agent', '')}:{role.get('model', '')}"
        lab = ""
        if self.lab:
            h = hashlib.sha256()
            for p in sorted(Path(self.lab).rglob("*")):
                if p.is_file() and ".git" not in p.parts:
                    h.update(str(p.relative_to(self.lab)).encode() + b"\0" + p.read_bytes())
            lab = h.hexdigest()
        self._env_cache = {"ygg_build": build, "lab_sha256": lab, "reviewer": reviewer}
        return self._env_cache

    def load(self, entry: str):
        if not entry:  # an arm with scripted roles has no model to load
            return True, "", 0.0
        started = time.monotonic()
        try:
            r = subprocess.run([self.models_sh, "--models", str(self.models), "load", entry], capture_output=True,
                               text=True, timeout=1800)
        except subprocess.TimeoutExpired:
            return False, "the load took more than 1800 seconds", time.monotonic() - started
        seconds = time.monotonic() - started
        if r.returncode == 0:
            return True, "", seconds
        text = (r.stdout or "") + (r.stderr or "")
        lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
        why = "out of memory" if OOM.search(text) else (lines[-1] if lines else "the load failed")
        return False, why, seconds

    def run_cell(self, spec, arm, cell, project) -> Outcome:
        cell_dir = Path(project) / f"{arm.name}-{cell.repeat}"
        if cell_dir.exists():  # an earlier try of this cell (an invalid one run again): keep it, take a new folder
            n = 2
            while (Path(project) / f"{arm.name}-{cell.repeat}.try{n}").exists():
                n += 1
            cell_dir = Path(project) / f"{arm.name}-{cell.repeat}.try{n}"
        run_id = self._frozen_run()
        proj = thaw.thaw(self.frozen, cell_dir)
        base = yaml.safe_load(Path(self.ygg_config).read_text())
        cfg = cell_config(base, arm, self.models)
        (cell_dir / "factory.yaml").write_text(yaml.safe_dump(cfg, sort_keys=False))
        ledger = proj / ".factory" / "runs" / run_id / "ledger.jsonl"
        task_id = self.task_id()
        frozen_seq = self._last_seq(ledger)  # the lines up to here are the frozen run's: not the cell's causes
        rc, out, timed_out = self._ygg("run", "resume", run_id, "--project", str(proj), timeout=self.time_cap_s,
                                       stop_when=lambda: self._task_done(ledger, task_id))
        (cell_dir / "resume.txt").write_text(out)
        metrics = self._metrics(run_id, proj)
        failure = None
        if timed_out:
            failure = ek.TIME_CAP
        elif rc == 3:
            failure = self._escalation(ledger, task_id, metrics)
        elif rc == 1:
            failure = "out of memory" if OOM.search(out) else ("server unreachable" if UNREACHABLE.search(out) else None)
        if rc == 2 and not timed_out:
            lines = [ln.strip() for ln in out.splitlines() if ln.strip()]
            raise ResumeRefused(f"ygg run resume refused the cell {arm.name}-{cell.repeat}: {lines[-1] if lines else 'no message'}")
        active = (metrics.get("time") or {}).get("active_ms")
        upstream = self.upstream_ms()
        return Outcome(run_id=run_id, failure=failure, metrics=metrics,
                       ledger_sha256=_sha(ledger) if ledger.exists() else "", upstream_ms=upstream,
                       compactions=self._compactions(metrics, task_id), ygg_build=self.env()["ygg_build"],
                       task_id=task_id, upstream_repairs=self.upstream_repairs(),
                       harness_causes=ek.harness_causes(ledger.read_text() if ledger.exists() else "", frozen_seq))

    @staticmethod
    def _last_seq(ledger: Path) -> int:
        last = 0
        for line in ledger.read_text().splitlines() if ledger.exists() else []:
            try:
                seq = json.loads(line).get("seq")
            except ValueError:
                continue
            last = seq if isinstance(seq, int) else last
        return last

    @staticmethod
    def _compactions(metrics: dict, task_id: str):
        """The task's compactions: Odin's count in the task's usage (CP-T03; the key is left out when it is zero).
        None only when the task is not in the record."""
        for t in metrics.get("tasks") or []:
            if t.get("id") == task_id:
                return int((t.get("usage") or {}).get("compactions") or 0)
        return None

    @staticmethod
    def _task_done(ledger: Path, task_id: str) -> bool:
        """The ledger has the cell's task done. A real implementer does not pause at the next task as the frozen one does,
        so the run would go on through the plan: the cell stops it here, and its active time is the task's."""
        try:
            for line in ledger.read_text().splitlines():
                if '"task_done"' in line:
                    ev = json.loads(line)
                    if ev.get("event") == "task_done" and str(ev.get("ygg.task.id", "")).lower() == task_id.lower():
                        return True
        except (OSError, ValueError):
            pass
        return False

    @staticmethod
    def _escalation(ledger: Path, task_id: str, metrics: dict):
        """A stop at an approval point (exit 3): the reason of the last escalation of the task."""
        node = task_id.lower() + "-implement"
        reason = ""
        for line in ledger.read_text().splitlines() if ledger.exists() else []:
            ev = json.loads(line)
            if ev.get("event") == "escalation" and ev.get("ygg.node.id") == node:
                reason = ev.get("ygg.note", "")
        if reason.startswith("check-unavailable"):
            return "check-unavailable"
        if reason.startswith("attempts-exhausted"):
            for t in metrics.get("tasks") or []:
                if t.get("id") == task_id:
                    t["status"] = "blocked"  # given up, as an unattended run without the stop would have: the model's
        return None
