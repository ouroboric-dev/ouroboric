#!/usr/bin/env python3
# Retro A and Retro B of a finished loop experiment, run through `ygg run` on the blind copy (B-481; design §6).
#   experiment-retro.py --experiment DIR --config FACTORY.yaml --out DIR [--retro a|b|both] [--ygg CMD] [--wall 45m]
#                       [--serves REALM] [--dry-run]
# DIR is the folder `experiment.py run` made. OUT must not exist. It gets:
#   copy/                 the blind copy (experiment-retro-copy.py), made once
#   retrolab/             a library of one-node graphs, a git repo with one commit: retro-a runs the step
#                         jormungandr/experiment-retro-factory, retro-b runs jormungandr/experiment-retro-method
#   config.yaml           FACTORY.yaml plus `libraries.retrolab`, with its endpoints, so mode 600; FACTORY.yaml itself is
#                         never changed, and is refused where ygg would refuse it, such as in a repository
#   a/ and b/             proj/ (a copy of copy/ with an umbrella.yaml and a git commit, the step's `project`), brief.md (its `brief`: for A the report, for B the
#                         report and the diagnostics), run.txt (what ygg printed) and retro-a.json or retro-b.json (the output)
# FACTORY.yaml is the operator's, and stays out of every repo: it needs `roles.retrospective`, the libraries `jormungandr`
# and `havamal`, and the sandbox and budget the run needs. A retro costs what the retrospective role costs; --dry-run builds
# everything and prints the commands. `--wall` stops `ygg run` with SIGINT after that time (default 45m).
# Prints `retro-a: OUT/a/retro-a.json` for each output it collected. Exit 0 all collected (or --dry-run); 1 a run failed,
# or was done and kept no output (ygg's own exit code when it was not 0); 2 usage, a refused config, or OUT exists.
# Needs PyYAML (uv run --no-project --with PyYAML==6.0.4).
import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import experiment_engine as ee  # noqa: E402

STEPS = {"a": "experiment-retro-factory", "b": "experiment-retro-method"}
GIT = ["git", "-c", "user.name=experiment-retro", "-c", "user.email=experiment-retro@example.invalid"]


def refuse(msg: str) -> int:
    print(f"experiment-retro: {msg}", file=sys.stderr)
    return 2


def check_config(cfg) -> str:
    if not isinstance(cfg, dict):
        return "the config is not a mapping"
    if not (cfg.get("roles") or {}).get("retrospective"):
        return "the config has no roles.retrospective: the retros are run by that role"
    libs = cfg.get("libraries") or {}
    for need in ("jormungandr", "havamal"):
        if need not in libs:
            return f"the config has no libraries.{need}: the retro steps and their skills come from it"
    return ""


def make_library(lib: Path, kinds: list, serves: str) -> None:
    (lib / "graphs").mkdir(parents=True)
    (lib / "library.yaml").write_text("name: retrolab\nlevels: [graphs]\n")
    for k in kinds:
        d = lib / "graphs" / f"retro-{k}"
        d.mkdir()
        (d / "graph.yaml").write_text(
            f"name: retro-{k}\nversion: 0.1.0\nschema: 3\nserves: [{serves}]\nnodes:\n"
            f"  - id: retro-{k}\n    step: jormungandr/{STEPS[k]}\n")
    subprocess.run(["git", "init", "-q", str(lib)], check=True)
    subprocess.run(GIT + ["-C", str(lib), "add", "-A"], check=True)
    subprocess.run(GIT + ["-C", str(lib), "commit", "-q", "-m", "the retro graphs"], check=True)


def make_project(proj: Path) -> None:
    """`ygg run` wants the project inside an instance tree (an umbrella.yaml with root: true, which Odin then completes with
    its library pins) and a git repository with a commit."""
    (proj / "umbrella.yaml").write_text("root: true\nowner: experiment-retro\nvisibility: private\n")
    subprocess.run(["git", "init", "-q", str(proj)], check=True)
    subprocess.run(GIT + ["-C", str(proj), "add", "-A"], check=True)
    subprocess.run(GIT + ["-C", str(proj), "commit", "-q", "-m", "the blind copy"], check=True)


def brief(kind: str, copy: Path) -> str:
    text = (copy / "report.md").read_text()
    if kind == "a":
        return text
    diag = copy / "diagnostics.json"
    return text.rstrip("\n") + "\n\n## Diagnostics\n\n```json\n" + (diag.read_text().rstrip("\n") if diag.is_file()
                                                                    else '{"available": false}') + "\n```\n"


def collect(proj: Path, kind: str):
    found = sorted(proj.glob(f".factory/runs/*/outputs/retro-{kind}.json"))
    return found[-1] if found else None


def main() -> int:
    ap = argparse.ArgumentParser(description="run Retro A and Retro B of an experiment on its blind copy")
    ap.add_argument("--experiment", required=True)
    ap.add_argument("--config", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--retro", choices=("a", "b", "both"), default="both")
    ap.add_argument("--ygg", default=os.environ.get("YGG_CMD", "ygg"))
    ap.add_argument("--wall", default="45m")
    ap.add_argument("--serves", default="helheim-go", help="the realm the one-node graphs serve")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    exp, out = Path(a.experiment), Path(a.out)
    try:
        cfg = ee.operator_config(a.config)
    except ee.ConfigRefused as e:
        return refuse(str(e))
    except (OSError, yaml.YAMLError) as e:
        return refuse(f"cannot read {a.config}: {e}")
    why = check_config(cfg)
    if why:
        return refuse(why)
    if out.exists():
        return refuse(f"{out} exists; a retro is never written over a folder")
    kinds = ["a", "b"] if a.retro == "both" else [a.retro]
    out.parent.mkdir(parents=True, exist_ok=True)
    made = subprocess.run([sys.executable, "-I", os.path.join(HERE, "experiment-retro-copy.py"), str(exp), str(out / "copy")],
                          capture_output=True, text=True)
    if made.returncode != 0:
        shutil.rmtree(out, ignore_errors=True)
        sys.stderr.write(made.stderr)
        return made.returncode
    make_library(out / "retrolab", kinds, a.serves)
    cfg.setdefault("libraries", {})["retrolab"] = {"dir": str((out / "retrolab").resolve())}
    ee.write_config(out / "config.yaml", cfg)
    rc_all = 0
    for k in kinds:
        d = out / k
        d.mkdir()
        shutil.copytree(out / "copy", d / "proj")
        make_project(d / "proj")
        (d / "brief.md").write_text(brief(k, out / "copy"))
        cmd = ["timeout", "--signal=INT", a.wall, a.ygg, "run", "--graph", f"retrolab/retro-{k}", "--project",
               str(d / "proj"), "--config", str(out / "config.yaml"), "--brief", str(d / "brief.md"),
               "--disposable-clone"]
        if a.dry_run:
            print(" ".join(cmd))
            continue
        with open(d / "run.txt", "w") as log:
            # no terminal on standard input: ygg with one leaves a process that waits for an answer
            rc = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, cwd=d).returncode
        if rc != 0:
            print(f"experiment-retro: retro-{k}: ygg run exit {rc}; see {d / 'run.txt'}", file=sys.stderr)
            rc_all = rc_all or rc
            continue
        got = collect(d / "proj", k)
        if got is None:
            print(f"experiment-retro: retro-{k}: the run is done and kept no output; see {d / 'run.txt'}", file=sys.stderr)
            rc_all = rc_all or 1
            continue
        shutil.copyfile(got, d / f"retro-{k}.json")
        print(f"retro-{k}: {d / f'retro-{k}.json'}")
    return rc_all


if __name__ == "__main__":
    sys.exit(main())
