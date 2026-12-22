#!/usr/bin/env python3
"""The thaw of a frozen project (loop experiments design §5.2): a copy of it that `ygg run resume` takes for its own.

    thaw(frozen, cell)      copy FROZEN/project to CELL/project and point it at CELL
    python experiment_thaw.py --frozen DIR --cell DIR

A frozen folder holds project/ (the project the free phase paused in) and factory.yaml (its config). `ygg run resume` refuses
a project that is not the one the run's run.json names (`root`), and reads the config at its `config_path`; the project's
own .git/config names the leaves' folders by absolute path. So the copy has those three texts rewritten, and nothing
else, but the run's sandbox folders are deleted (their files name the frozen folder; the sandboxes are made again). The caller writes CELL/factory.yaml
(the arm's roles) before it resumes. Standard library only.
"""
from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path


class NotFrozen(Exception):
    """The frozen folder holds no project with a paused run."""


def _swap(path: Path, pairs) -> None:
    text = path.read_text()
    for old, new in pairs:
        text = text.replace(old, new)
    path.write_text(text)


def thaw(frozen, cell) -> Path:
    frozen, cell = Path(frozen).resolve(), Path(cell).resolve()
    runs = sorted((frozen / "project" / ".factory" / "runs").glob("*/run.json"))
    if not runs:
        raise NotFrozen(f"{frozen} holds no project with a run")
    if (cell / "project").exists():
        raise NotFrozen(f"{cell}/project is there already")
    cell.mkdir(parents=True, exist_ok=True)
    shutil.copytree(frozen / "project", cell / "project", symlinks=True)
    pairs = [(str(frozen / "project"), str(cell / "project")), (str(frozen / "factory.yaml"), str(cell / "factory.yaml"))]
    for run in (cell / "project" / ".factory" / "runs").glob("*/run.json"):
        _swap(run, pairs)
    for stale in (cell / "project" / ".factory" / "runs").glob("*/sandbox/ygg*"):
        shutil.rmtree(stale, ignore_errors=True)  # the sandboxes' own files name the frozen folder; ygg makes them again
    git = cell / "project" / ".git" / "config"
    if git.exists():
        _swap(git, pairs)
    return cell / "project"


def main() -> int:
    ap = argparse.ArgumentParser(description="copy a frozen project for one cell")
    ap.add_argument("--frozen", required=True)
    ap.add_argument("--cell", required=True)
    a = ap.parse_args()
    try:
        print(thaw(a.frozen, a.cell))
    except NotFrozen as e:
        print(f"experiment-thaw: {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
