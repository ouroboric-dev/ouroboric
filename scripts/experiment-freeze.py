#!/usr/bin/env python3
# The freeze of the loop experiments (design §5.2, LX-T07): a finished run's outputs/ folder becomes a replay script
# for the scripted adapter, so a new run repeats everything before the tasks at no cost, and pauses at the first
# session of every task (kind quota, exit 4 of `ygg run`). A cell then swaps the scripted roles for the candidate's
# and resumes (`ygg resume`): the recipe of the B-260 replay.
#   experiment-freeze.py --outputs DIR --out replay.yaml [--images]
# DIR is <project>/.factory/runs/<run>/outputs. Each DIR/<step>.json becomes one answer of that step, the same JSON
# with the white space between tokens removed; a document over 262,144 bytes is a submitted document (`submits: true`).
# The files of the tasks (<task id lower-cased>-implement*.json, one for each node) and retro.json are not replayed:
# each task's implement node pauses instead. The tasks are those of plan.json. --images says the script reads images
# (a UI graph). Exit 2: DIR is missing, holds no plan.json with tasks, or a file is not JSON. Needs PyYAML.
import argparse
import json
import os
import sys

LIMIT = 262144  # the most a scripted answer may hold
PAUSE = {"error": "pause here: the freeze ends at the tasks", "kind": "quota"}


def die(msg):
    print(f"experiment-freeze: {msg}", file=sys.stderr)
    sys.exit(2)


def main() -> int:
    ap = argparse.ArgumentParser(description="a finished run's outputs as a replay script")
    ap.add_argument("--outputs", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--images", action="store_true")
    a = ap.parse_args()
    if not os.path.isdir(a.outputs):
        die(f"{a.outputs} is not a folder")
    try:
        with open(os.path.join(a.outputs, "plan.json")) as f:
            tasks = [t["id"] for t in json.load(f)["tasks"]]
    except (OSError, ValueError, KeyError, TypeError):
        die("the outputs hold no plan.json with tasks: there is nothing to pause at")
    if not tasks:
        die("plan.json has no tasks: there is nothing to pause at")
    nodes = [t.lower() + "-implement" for t in tasks]
    steps, submits = {}, False
    for name in sorted(os.listdir(a.outputs)):
        stem, ext = os.path.splitext(name)
        if ext != ".json" or stem == "retro" or any(stem == n or stem.startswith(n + "-") for n in nodes):
            continue
        try:
            with open(os.path.join(a.outputs, name)) as f:
                text = json.dumps(json.load(f), separators=(",", ":"), ensure_ascii=False)
        except ValueError:
            die(f"{name} is not JSON")
        result = {"status": "ok", "summary": f"replayed {stem}", "usage": {"in": 0, "out": 0, "turns": 1}}
        if len(text.encode()) > LIMIT:
            result["submitted"], submits = text, True
        else:
            result["output"] = text
        steps[stem] = [{"result": result}]
    for n in nodes:
        steps[n] = [dict(PAUSE)]
    doc = {"steps": steps}
    if submits:
        doc["submits"] = True
    if a.images:
        doc["images"] = True
    with open(a.out, "w") as f:
        f.write("# A frozen run: its outputs replayed up to the tasks, which pause. Made by experiment-freeze.py.\n")
        json.dump(doc, f, indent=1, ensure_ascii=False)  # JSON is YAML
        f.write("\n")
    print(f"froze {len(steps) - len(nodes)} steps, paused at {len(nodes)} tasks: {a.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
