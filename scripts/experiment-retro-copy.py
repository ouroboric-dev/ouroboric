#!/usr/bin/env python3
# The blind copy of an experiment that Retro A reads (B-481; loop experiments design §6).
#   experiment-retro-copy.py EXPERIMENT_DIR OUT_DIR
# EXPERIMENT_DIR is the folder `experiment.py run` made: experiment.yaml, weights.yaml, cells/, report.md, diagnostics.json,
# run.log (the tool's own log), and project/
# (each cell's own project folder, <arm>-<n>/project/.factory/runs/<run id>/). OUT_DIR must not exist. It gets:
#   README.md                what the folder holds (the step is told to read it first)
#   report.md, diagnostics.json, run.log, experiment.yaml (blind arms, no entries), weights.yaml (as it is)
#   cells/<label>-<n>.json   the cell's record
#   cells/<label>-<n>/ledger.jsonl, transcripts/<task>-implement-<k>.jsonl   the run the record names, the implementer of the cell's own task
# The arms have blind labels: the baseline stays `baseline`, the other arms are A, B, C in the spec's order. A model, an
# entry, a provider, an arm name, the operator and the home folder are taken out of every file; the ledger also loses its
# model and provider fields, and the login name of a person who approved, who need not be the operator. If a name is still in a file after that, nothing is written and the exit code is 1.
# Exit 2: usage, EXPERIMENT_DIR is not an experiment, or OUT_DIR exists. Needs PyYAML.
import importlib.util
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import experiment_spec as es  # noqa: E402

_spec = importlib.util.spec_from_file_location("experiment_record", os.path.join(HERE, "experiment-record.py"))
rec = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rec)

DROP = ("gen_ai.request.model", "gen_ai.response.model", "gen_ai.provider.name", "ygg.agent.cli_version",
        "ygg.person.login")
MODEL = re.compile(r"\b(?:local|openrouter|anthropic|openai)/[\w.:/-]+")

README = """# What this folder holds

A blind copy of one loop experiment, for the factory retro. The arms are labelled `baseline`, `A`, `B`, `C`; you do not
know the model, quant or context size behind a label, and you do not need to.

- `report.md`: the score and the verdicts. `diagnostics.json`: the noise floor, power and the other numbers.
- `experiment.yaml`: the spec, with the blind labels and no model entries (its cells' `spec_sha256` is the original's, so
  it differs from this file's). `weights.yaml`: the weights, as they were. `run.log`: the tool's own log, if there was one.
- `cells/<label>-<n>.json`: the record of each cell: its class, KPIs, and `harness_causes`, one entry for each output the
  harness refused or repaired (node, role, attempt, Odin's result and note).
- `cells/<label>-<n>/ledger.jsonl`: the ledger of the cell's run, whole, so the lines of the frozen setup come first.
- `cells/<label>-<n>/transcripts/`: the implementer's sessions on the cell's task, one file for each attempt (not the frozen setup's earlier tasks, not the reviewers').

Start with the cells that stand out, then read their ledgers and transcripts to find why: a turn cap, a compaction, a
slow decode, a refused output. Cite what you read as `ledger:SEQ`, `transcript:NAME` or `record:PATH`.
"""


def labels(spec) -> dict:
    out, letters = {spec.baseline: "baseline"}, iter("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    for a in spec.arms:
        if a.name != spec.baseline:
            out[a.name] = next(letters)
    return out


class Scrub:
    def __init__(self, spec, labs: dict, cell_root: str):
        self.labs = labs
        self.names = sorted(labs, key=len, reverse=True)
        self.entries = sorted({a.entry for a in spec.arms if a.entry}, key=len, reverse=True)
        self.cell_root = cell_root
        self.home = os.path.expanduser("~")

    def text(self, s: str) -> str:
        s = s.replace(self.cell_root, "/experiment")
        if self.home not in ("/", ""):
            s = s.replace(self.home, "~")
        s = MODEL.sub("model", s)
        for e in self.entries:
            s = s.replace(e, "model")
        for n in self.names:
            s = re.sub(rf"(?<![A-Za-z0-9_]){re.escape(n)}(?![A-Za-z0-9_])", self.labs[n], s)
        for w in rec.operator_words():
            s = re.sub(rf"(?<![A-Za-z0-9_]){re.escape(w)}(?![A-Za-z0-9_])", "operator", s, flags=re.I)
        return s

    def ledger(self, s: str) -> str:
        lines = []
        for line in s.splitlines():
            try:
                d = json.loads(line)
            except ValueError:
                lines.append(self.text(line))
                continue
            for k in DROP:
                d.pop(k, None)
            lines.append(self.text(json.dumps(d, separators=(",", ":"))))
        return "\n".join(lines) + ("\n" if lines else "")


def run_dir(src: Path, arm: str, repeat: int, run_id: str):
    """The folder of the run a record names: a cell run again has `.tryN` folders, so the run id decides."""
    for d in sorted(src.glob(f"project/{arm}-{repeat}*/project/.factory/runs/{run_id}")):
        if d.is_dir():
            return d
    return None


def build(src: Path, dest: Path) -> int:
    spec, why = rec.load_spec_text(src / "experiment.yaml")
    if spec is None:
        print(f"experiment-retro-copy: {src / 'experiment.yaml'}: {why}", file=sys.stderr)
        return 2
    labs = labels(spec)
    scrub = Scrub(spec, labs, str(src))
    for name in ("report.md", "diagnostics.json", "experiment.yaml", "run.log"):
        if (src / name).is_file():
            (dest / name).write_text(scrub.text((src / name).read_text(errors="replace")))
    if (src / "weights.yaml").is_file():  # as it is: its sha256 is the spec's weights_sha256
        (dest / "weights.yaml").write_bytes((src / "weights.yaml").read_bytes())
    (dest / "cells").mkdir()
    for path in sorted((src / "cells").glob("*.json")):
        if ".invalid-" in path.name:
            continue
        r = json.loads(path.read_text())
        label = labs.get(r.get("arm"), "unknown")
        stem = f"{label}-{r.get('repeat')}"
        (dest / "cells" / f"{stem}.json").write_text(scrub.text(json.dumps(dict(r, arm=label), indent=2, sort_keys=True)) + "\n")
        d = run_dir(src, r.get("arm"), r.get("repeat"), r.get("run_id", ""))
        if d is None:
            continue
        cell = dest / "cells" / stem
        (cell / "transcripts").mkdir(parents=True)
        if (d / "ledger.jsonl").is_file():
            (cell / "ledger.jsonl").write_text(scrub.ledger((d / "ledger.jsonl").read_text()))
        mine = re.compile(rf"^{re.escape(str(r.get('task_id', '')).lower())}-implement-\d+\.jsonl?$")
        for t in sorted((d / "transcripts").glob("*")) if (d / "transcripts").is_dir() else []:
            if t.is_file() and mine.match(t.name):
                (cell / "transcripts" / t.name).write_text(scrub.text(t.read_text(errors="replace")))
    (dest / "README.md").write_text(README)
    return 0


def residue(dest: Path, spec) -> list:
    """The files that still name the operator, a model entry or an arm of the spec."""
    banned = [a.entry for a in spec.arms if a.entry] + [a.name for a in spec.arms if a.name != spec.baseline]
    found = []
    for f in sorted(p for p in dest.rglob("*") if p.is_file()):
        t = f.read_text(errors="replace")
        hit = rec.names_operator(t) or next((b for b in banned if re.search(
            rf"(?<![A-Za-z0-9_]){re.escape(b)}(?![A-Za-z0-9_])", t) and b not in ("A", "B", "C")), "")
        if hit:
            found.append(f"{f.relative_to(dest)} still names {hit}")
    return found


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: experiment-retro-copy.py EXPERIMENT_DIR OUT_DIR", file=sys.stderr)
        return 2
    src, dest = Path(sys.argv[1]), Path(sys.argv[2])
    if not (src / "experiment.yaml").is_file() or not (src / "cells").is_dir():
        print(f"experiment-retro-copy: {src} is not an experiment folder (no experiment.yaml and cells/)", file=sys.stderr)
        return 2
    if dest.exists():
        print(f"experiment-retro-copy: {dest} exists; a copy is never written over a folder", file=sys.stderr)
        return 2
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = Path(tempfile.mkdtemp(prefix=".retro-copy-", dir=dest.parent))
    try:
        rc = build(src, tmp)
        if rc == 0:
            spec, _ = rec.load_spec_text(src / "experiment.yaml")
            left = residue(tmp, spec)
            if left:
                for m in left:
                    print(f"experiment-retro-copy: {m}", file=sys.stderr)
                rc = 1
        if rc == 0:
            os.rename(tmp, dest)
            print(f"experiment-retro-copy: wrote {dest}")
        return rc
    finally:
        if tmp.exists():
            shutil.rmtree(tmp)


if __name__ == "__main__":
    sys.exit(main())
