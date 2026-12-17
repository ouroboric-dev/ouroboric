#!/usr/bin/env python3
# The record script of the loop experiments (design §5.6, LX-T11): the one writer of Mimir's results/ and loop-tasks/.
#   experiment-record.py [--mimir DIR] EXPERIMENT_DIR      record an experiment
#   experiment-record.py --check [--mimir DIR]             check every record; writes nothing
# EXPERIMENT_DIR is the folder `experiment.py run` made: experiment.yaml, cells/, weights.yaml, report.md, and optionally
# extend.json, diagnostics.json, retro-*.md and task/ (the frozen task: its files go to loop-tasks/<task id>/<version>/).
# They are copied to DIR/results/<experiment id>/ and DIR/loop-tasks/..., and DIR/results/INDEX.md (derived) is rewritten.
# A record is never rewritten: a file already there with the same bytes is "kept", one that differs is REFUSED, and then
# nothing at all is written. Also REFUSED, before any write: a cell run under another spec (its spec_sha256 differs from
# experiment.yaml's, unless it was reused from an earlier experiment), a cell of an arm not in the spec, a file that is
# not valid, and any text that names the operator (whole word: $USER and the name of $HOME's folder, or the words of
# CHECK_REPOS_OPERATOR; or the home folder path), as check-repos.sh --check operator finds them.
# --check prints one line per fault, `KIND record: message`, and exits 1 when there is one:
#   MISSING          a file a record needs is not there (experiment.yaml, weights.yaml, report.md, cells/)
#   BAD CONTEXT      the spec does not load, a cell is not of this spec or its arm, the weights are not the spec's, or a
#                    file names the operator
#   STALE REPORT     report.md is not what the cells give (a report edited by hand, or cells that changed)
#   NOT COMPARABLE   two experiments of one task and version have different method_version
#   STALE INDEX      results/INDEX.md is not what the records give
# Exit 2: usage, or EXPERIMENT_DIR is not an experiment. Needs PyYAML (uv run --no-project --with PyYAML==6.0.4).
import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import experiment as ex  # noqa: E402
import experiment_run as run  # noqa: E402
import experiment_spec as es  # noqa: E402

REQUIRED = ("experiment.yaml", "weights.yaml", "report.md")
OPTIONAL = ("extend.json", "diagnostics.json")


def operator_words() -> list:
    given = os.environ.get("CHECK_REPOS_OPERATOR")
    if given is not None:
        return given.split()
    return [w for w in {os.environ.get("USER") or "", os.path.basename(os.path.expanduser("~"))} if w]


def names_operator(text: str) -> str:
    for w in operator_words():
        if re.search(rf"(?<![A-Za-z0-9_]){re.escape(w)}(?![A-Za-z0-9_])", text, re.I):
            return w
    home = os.path.expanduser("~")
    return home if home not in ("/", "") and home in text else ""


def sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def load_spec_text(path: Path):
    try:
        return es.load_spec(str(path)), ""
    except es.SpecError as e:
        return None, str(e)


def cell_faults(spec, spec_sha: str, cells_dir: Path) -> list:
    faults, arms = [], {a.name for a in spec.arms}
    for path in sorted(cells_dir.glob("*.json")):
        try:
            rec = json.loads(path.read_text())
        except ValueError:
            faults.append(f"{path.name} is not JSON")
            continue
        if rec.get("arm") not in arms:
            faults.append(f"{path.name}: the arm {rec.get('arm')!r} is not in the spec")
        elif rec.get("spec_sha256") != spec_sha and not rec.get("reused_from"):
            faults.append(f"{path.name}: run under another spec (spec_sha256 differs from experiment.yaml's)")
    return faults


def collect(src: Path) -> dict:
    """The files of an experiment folder: {relative path under the record: bytes}; refuses a folder that is no experiment."""
    if not (src / "experiment.yaml").is_file() or not (src / "cells").is_dir():
        print(f"experiment-record: {src} is not an experiment folder (no experiment.yaml and cells/)", file=sys.stderr)
        sys.exit(2)
    files = {}
    for name in REQUIRED + OPTIONAL:
        if (src / name).is_file():
            files[name] = (src / name).read_bytes()
    for p in sorted(src.glob("retro-*.md")):
        files[p.name] = p.read_bytes()
    for p in sorted((src / "cells").glob("*.json")):
        files["cells/" + p.name] = p.read_bytes()
    return files


def index_text(mimir: Path) -> str:
    lines = ["# Results", "", "Derived by `experiment-record.py`; never edited by hand.", "",
             "| experiment | task | method | mode | arms | cells |", "| --- | --- | --- | --- | --- | --- |"]
    for d in sorted((mimir / "results").glob("*/")):
        spec, _ = load_spec_text(d / "experiment.yaml") if (d / "experiment.yaml").is_file() else (None, "")
        if spec is None:
            continue
        n = len([p for p in (d / "cells").glob("*.json") if ".invalid-" not in p.name]) if (d / "cells").is_dir() else 0
        lines.append(f"| {spec.id} | {spec.task} v{spec.task_version} | {spec.method_version} | {spec.mode} "
                     f"| {len(spec.arms)} | {n} |")
    return "\n".join(lines) + "\n"


def record(src: Path, mimir: Path) -> int:
    files = collect(src)
    spec, why = load_spec_text(src / "experiment.yaml")
    problems = []
    if spec is None:
        problems.append(f"experiment.yaml: {why}")
    else:
        problems += cell_faults(spec, sha(files["experiment.yaml"]), src / "cells")
    for rel, data in files.items():
        hit = names_operator(data.decode("utf-8", "replace"))
        if hit:
            problems.append(f"{rel} names the operator ({hit})")
    if problems:
        for p in problems:
            print(f"REFUSED {src.name}: {p}")
        return 1
    dests = {mimir / "results" / spec.id / rel: data for rel, data in files.items()}
    task = src / "task"
    if task.is_dir():
        for p in sorted(task.rglob("*")):
            if p.is_file():
                data = p.read_bytes()
                if names_operator(data.decode("utf-8", "replace")):
                    print(f"REFUSED task/{p.relative_to(task)}: names the operator")
                    return 1
                dests[mimir / "loop-tasks" / spec.task / str(spec.task_version) / p.relative_to(task)] = data
    refused = [d for d, data in dests.items() if d.exists() and d.read_bytes() != data]
    if refused:
        for d in refused:
            print(f"REFUSED {d.relative_to(mimir)}: it exists and differs; a record is never rewritten")
        return 1
    for d, data in dests.items():
        if d.exists():
            print(f"kept {d.relative_to(mimir)}")
        else:
            d.parent.mkdir(parents=True, exist_ok=True)
            d.write_bytes(data)
            print(f"recorded {d.relative_to(mimir)}")
    (mimir / "results" / "INDEX.md").write_text(index_text(mimir))
    return 0


def check(mimir: Path) -> int:
    faults, specs = [], {}
    results = mimir / "results"
    for d in sorted(p for p in results.glob("*/") if p.is_dir()) if results.is_dir() else []:
        rec = d.name
        for name in REQUIRED:
            if not (d / name).is_file():
                faults.append(f"MISSING {rec}: {name}")
        if not (d / "cells").is_dir():
            faults.append(f"MISSING {rec}: cells/")
        if not (d / "experiment.yaml").is_file():
            continue
        for f in sorted(p for p in d.rglob("*") if p.is_file()):
            hit = names_operator(f.read_text(errors="replace"))
            if hit:
                faults.append(f"BAD CONTEXT {rec}: {f.relative_to(d)} names the operator")
        spec, why = load_spec_text(d / "experiment.yaml")
        if spec is None:
            faults.append(f"BAD CONTEXT {rec}: {why}")
            continue
        specs[rec] = spec
        if (d / "cells").is_dir():
            faults += [f"BAD CONTEXT {rec}: {m}" for m in
                       cell_faults(spec, sha((d / "experiment.yaml").read_bytes()), d / "cells")]
        if (d / "weights.yaml").is_file() and (d / "report.md").is_file() and (d / "cells").is_dir():
            try:
                weights = ex.load_weights(str(d / "weights.yaml"), spec)
                eff, cells, scored, _ = ex.results_for(spec, d, weights)
                if scored is None or ex.report_text(eff, cells, scored, d) != (d / "report.md").read_text():
                    faults.append(f"STALE REPORT {rec}: report.md is not what the cells give")
            except SystemExit:
                faults.append(f"BAD CONTEXT {rec}: weights.yaml is not the weights the spec registered")
    groups = {}
    for rec, spec in specs.items():
        groups.setdefault((spec.task, spec.task_version), {}).setdefault(spec.method_version, []).append(rec)
    for (task, version), by_method in sorted(groups.items()):
        if len(by_method) > 1:
            seen = ", ".join(f"{', '.join(r)} (method {m})" for m, r in sorted(by_method.items()))
            faults.append(f"NOT COMPARABLE {task} v{version}: {seen}")
    if results.is_dir() and specs or (results / "INDEX.md").exists():
        have = (results / "INDEX.md").read_text() if (results / "INDEX.md").is_file() else None
        if have != index_text(mimir):
            faults.append("STALE INDEX results/INDEX.md: not what the records give")
    for f in faults:
        print(f)
    return 1 if faults else 0


def main() -> int:
    ap = argparse.ArgumentParser(description="record loop experiments in Mimir")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--mimir", default=".")
    ap.add_argument("experiment", nargs="?")
    a = ap.parse_args()
    if a.check:
        if a.experiment:
            ap.error("--check takes no experiment")
        return check(Path(a.mimir))
    if not a.experiment:
        ap.error("an experiment folder is needed")
    return record(Path(a.experiment), Path(a.mimir))


if __name__ == "__main__":
    sys.exit(main())
