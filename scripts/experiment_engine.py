"""The real engine of the loop experiments (design §5.2 freeze and thaw, §5.3 failures, LX-T07 and LX-T09).

    ExperimentEngine(models, frozen, ygg_config, ...)    what experiment_run.run_experiment takes as its engine
      env()          the Ygg build, the lab, the reference reviewer and the config's `serve`, for the comparability key
      load(entry)    `ygg-models.sh load ENTRY`, timed; returns (ok, reason, seconds)
      run_cell(...)  thaw the frozen project into a folder of its own, write the cell's factory.yaml, `ygg run resume`,
                     read `ygg view metrics --json`, and return an experiment_run.Outcome

MODELS is the model list of ygg-models.sh, which load() alone uses. FROZEN is a folder with `project/` (the project the free phase paused in, at the first session of every task: see
experiment-freeze.py) and `factory.yaml` (the config that run used). YGG_CONFIG is the cell's base config (sandbox, realms,
graphs, budget, the endpoints, and the roles that do not change, such as the reference reviewer). A cell sets on it:
the implementer role from the arm (`layers.harness.roles.implementer` if the arm names one, else an opencode role on the
arm's model, or its entry's name, with `layers.reasoning.effort` as its effort), any other role the arm's
`layers.harness.roles` names, `gates: {escalation: stop}` so a loop that gave up stops the run, and no other change.
The place of a cell is always said, by a run file: the arm's `serve`, else that of YGG_CONFIG, is written to CELL/serve.yaml
and given to `ygg run resume --serve`. Without --serve a run that goes on keeps the places that the frozen run recorded,
whatever the config says. So an arm is refused (ConfigRefused) when neither has a `serve` and the frozen run recorded a place.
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
import tempfile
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


def cell_config(base: dict, arm) -> dict:
    """The config of one cell: the base, with the arm's roles and the stop at an escalation."""
    cfg = copy.deepcopy(base)
    roles = cfg.setdefault("roles", {})
    harness = arm.layers.get("harness") or {}
    given = dict(harness.get("roles") or {})
    if "implementer" not in given and (arm.model or arm.entry):
        given["implementer"] = {"agent": "opencode", "model": arm.model or arm.entry}
        effort = (arm.layers.get("reasoning") or {}).get("effort")
        if effort:  # without one, ygg takes the highest of low, medium and high that the endpoint's entry lists
            given["implementer"]["reasoning"] = effort
    for name, role in given.items():
        roles[name] = dict(role)
    cfg.setdefault("gates", {})["escalation"] = "stop"
    return cfg


class ConfigRefused(Exception):
    """ygg would not take the operator's config where it stands, or nothing says where an arm runs."""


# HERE is this scripts folder: yggdrasil-scripts.sh finds the helpers of yggdrasil from it
_PLACE = """. "$HERE/yggdrasil-scripts.sh" || exit 2
lib="$YGG_SCRIPTS/lib/ygg-endpoints.sh"
[ -f "$lib" ] || { echo "$lib is not there: update the checkout of yggdrasil" >&2; exit 2; }
. "$lib"; ygg_config_place "$1\""""


def operator_config(path) -> dict:
    """The operator's config, read. A cell gets a copy that stands in no repository, so ygg's refusal of one that an agent
    could edit is asked here, of the file itself."""
    said = subprocess.run(["bash", "-c", _PLACE, "place", str(path)], capture_output=True, text=True, env={**os.environ, "HERE": str(HERE)})
    if said.returncode != 0:
        raise ConfigRefused(f"{path}: {said.stderr.strip() or 'its place could not be checked'}")
    return yaml.safe_load(Path(path).read_text())


def write_config(folder: Path, cfg: dict) -> Path:
    """FOLDER/factory.yaml, for the operator alone: it holds what their config does, such as addresses and commands."""
    config = folder / "factory.yaml"
    config.touch(mode=0o600)
    config.chmod(0o600)  # one that was there
    config.write_text(yaml.safe_dump(cfg, sort_keys=False))
    return config


def place(own: dict, cfg: dict, state: dict, who: str) -> dict:
    """The run file of WHO: its OWN, else the `serve` of the config. {} when there is none and the frozen run, whose run.json
    is STATE, recorded no place either, so that ygg takes the one endpoint that serves a model, or refuses."""
    serve = own or cfg.get("serve") or {}
    if not serve and any((s or {}).get("endpoint") for s in (state.get("steps") or {}).values()):
        raise ConfigRefused(f"nothing says where {who} runs, and the frozen run recorded places that it would keep: write "
                            "`serve: {default: [NAME]}`, with names of its endpoints, in the config of --ygg-config")
    return serve


def serve_args(folder: Path, serve: dict) -> list:
    """The run file, written to FOLDER/serve.yaml, as arguments of ygg."""
    if not serve:
        return []
    file = folder.resolve() / "serve.yaml"
    file.write_text(yaml.safe_dump(serve, sort_keys=False))
    return ["--serve", str(file)]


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
                time.sleep(0.5 if stop_when is None or (timeout is not None and timeout < 10) else 2)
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
        runs = sorted((Path(self.frozen) / "project" / ".factory" / "runs").glob("*/run.json"))
        if not runs:
            raise thaw.NotFrozen(f"{self.frozen} holds no project with a run")
        return runs[-1].parent.name

    def _frozen_state(self) -> dict:
        return json.loads((Path(self.frozen) / "project" / ".factory" / "runs" / self._frozen_run() / "run.json").read_text())

    def arm_place(self, arm) -> dict:
        return place(arm.serve, operator_config(self.ygg_config), self._frozen_state(), f"the arm {arm.name}")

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
        reviewer, serve = "", {}
        if self.ygg_config:
            cfg = yaml.safe_load(Path(self.ygg_config).read_text())
            role, serve = (cfg.get("roles") or {}).get("reviewer") or {}, cfg.get("serve") or {}
            reviewer = f"{role.get('agent', '')}:{role.get('model', '')}"
        lab = ""
        if self.lab:
            h = hashlib.sha256()
            for p in sorted(Path(self.lab).rglob("*")):
                if p.is_file() and ".git" not in p.parts:
                    h.update(str(p.relative_to(self.lab)).encode() + b"\0" + p.read_bytes())
            lab = h.hexdigest()
        self._env_cache = {"ygg_build": build, "lab_sha256": lab, "reviewer": reviewer, "serve": serve}
        return self._env_cache

    def load(self, entry: str):
        if not entry:  # an arm with scripted roles, or whose server loads by itself, has nothing to load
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

    def refused_place(self, arm) -> str:
        """Why ygg would refuse the arm's config or its run file for the graph of the frozen run, "" when it would not.
        `ygg run --dry-run` starts nothing and asks no endpoint."""
        cfg = cell_config(operator_config(self.ygg_config), arm)
        project = Path(self.frozen).resolve() / "project"
        state = self._frozen_state()
        try:
            serve = self.arm_place(arm)
        except ConfigRefused as e:
            return str(e)
        graph = state.get("graph_dir") or state["graph"]
        made = Path(graph) / "process.json"  # a library graph: the run's pack was made from it
        if made.exists():
            graph = json.loads(made.read_text())["graph"]
        of_graph = [w for s in state.get("set") or [] for w in ("--set", s)]
        of_graph += [w for name, folder in (state.get("local_libraries") or {}).items() for w in ("--library", f"{name}={folder}")]
        with tempfile.TemporaryDirectory() as tmp:
            config = write_config(Path(tmp), cfg)
            rc, out, _ = self._ygg("run", "--dry-run", "--json", "--disposable-clone", "--project", str(project), "--config", str(config),
                                   "--graph", graph, *of_graph, *serve_args(Path(tmp), serve), timeout=120)
        lines = [ln.strip() for ln in out.splitlines() if ln.strip()]
        if rc != 0:
            return lines[-1] if lines else f"`ygg run --dry-run` ended with exit {rc}"
        try:
            return json.JSONDecoder().raw_decode(out[out.index("{"):])[0].get("refused", "")
        except ValueError:
            return "`ygg run --dry-run` printed no table: " + (lines[-1] if lines else "no output")

    def run_cell(self, spec, arm, cell, project) -> Outcome:
        cell_dir = Path(project) / f"{arm.name}-{cell.repeat}"
        if cell_dir.exists():  # an earlier try of this cell (an invalid one run again): keep it, take a new folder
            n = 2
            while (Path(project) / f"{arm.name}-{cell.repeat}.try{n}").exists():
                n += 1
            cell_dir = Path(project) / f"{arm.name}-{cell.repeat}.try{n}"
        base, serve = operator_config(self.ygg_config), self.arm_place(arm)  # before the cell has a folder
        run_id = self._frozen_run()
        proj = thaw.thaw(self.frozen, cell_dir)
        write_config(cell_dir, cell_config(base, arm))
        ledger = proj / ".factory" / "runs" / run_id / "ledger.jsonl"
        task_id = self.task_id()
        frozen_seq = self._last_seq(ledger)  # the lines up to here are the frozen run's: not the cell's causes
        rc, out, timed_out = self._ygg("run", "resume", run_id, "--project", str(proj), *serve_args(cell_dir, serve), timeout=self.time_cap_s,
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
