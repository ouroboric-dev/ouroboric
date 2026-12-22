#!/usr/bin/env python3
# The freeze of the loop experiments (design §5.2, LX-T07): a finished run's outputs/ folder becomes a replay script
# for the scripted adapter, so a new run repeats everything before the tasks at no cost, and pauses at the first
# session of every task (kind quota, exit 4 of `ygg run`). A cell then swaps the scripted roles for the candidate's
# and resumes (`ygg run resume`): the recipe of the B-260 replay.
#   experiment-freeze.py --outputs DIR --out replay.yaml [--images] [--realms DIR] [--describe-contracts]
# DIR is <project>/.factory/runs/<run>/outputs. Each DIR/<step>.json becomes one answer of that step, the same JSON
# with the white space between tokens removed; a document over 262,144 bytes is a submitted document (`submits: true`).
# The files of the tasks (<task id lower-cased>-implement*.json, one for each node) and retro.json are not replayed:
# each task's implement node pauses instead. The tasks are those of plan.json. --images says the script reads images
# (a UI graph). --realms DIR sets the `realm_version` of each leaf in spec.json to the `version` of that realm's pack.yaml in DIR: the
# realms move on, and `ygg run` refuses a spec that pins an older version than the store holds. --describe-contracts makes the contracts of plan.json fit the realms of today: it adds `description:` to the `info` of each task's
# contract when it has none (the realms' contract check fails one without) and keeps the template's `/api/healthz` route (the
# pointer-contract gate blocks a task that removes it), so that such a task can land. Exit 2: DIR is missing, holds no plan.json with tasks, or a file is not JSON. Needs PyYAML.
import argparse
import json
import os
import re
import sys

LIMIT = 262144  # the most a scripted answer may hold
PAUSE = {"error": "pause here: the freeze ends at the tasks", "kind": "quota"}


def die(msg):
    print(f"experiment-freeze: {msg}", file=sys.stderr)
    sys.exit(2)


def _repin(spec, versions):
    """The leaves of spec.json (the runtime and each of `leaves`) pin a realm and its version."""
    leaves = spec.get("leaves") if isinstance(spec, dict) else None
    if not isinstance(leaves, dict):
        return
    pins = [leaves.get("runtime")] + list((leaves.get("leaves") or {}).values())
    for pin in pins:
        if isinstance(pin, dict) and pin.get("realm") in versions and "realm_version" in pin:
            pin["realm_version"] = versions[pin["realm"]]


# The route the realm's API template ships in its openapi.yaml: a plan that replaces the file without it removes a route the
# web leaf reads, and the pointer-contract gate blocks the task.
HEALTHZ = """  /api/healthz:
    get:
      operationId: getHealth
      summary: Is the server up
      responses:
        "200":
          description: The server is up.
          content:
            application/json:
              schema:
                type: object
                required: [status]
                properties:
                  status:
                    type: string
                    enum: [ok]
        "503":
          description: The server is up but its database does not answer.
          content:
            application/json:
              schema:
                type: object
                required: [status]
                properties:
                  status:
                    type: string
                    enum: [database unavailable]
"""


def _describe(plan):
    for task in plan.get("tasks") or []:
        text = task.get("contract")
        if not isinstance(text, str):
            continue
        m = re.search(r"^info:\n((?:[ \t]+.*\n)+)", text, re.M)
        if m and not re.search(r"^[ \t]+description:", m.group(1), re.M):
            title = re.search(r"^[ \t]+title:[ \t]*(.+)$", m.group(1), re.M)
            name = title.group(1).strip().strip("\"'") if title else "the API"
            text = text[:m.end(1)] + f"  description: The {name} API.\n" + text[m.end(1):]
        if "/api/healthz:" not in text:
            text = re.sub(r"^paths:\n", lambda mm: mm.group(0) + HEALTHZ, text, count=1, flags=re.M)
        task["contract"] = text


def main() -> int:
    ap = argparse.ArgumentParser(description="a finished run's outputs as a replay script")
    ap.add_argument("--outputs", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--images", action="store_true")
    ap.add_argument("--realms")
    ap.add_argument("--describe-contracts", action="store_true")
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
    versions = {}
    if a.realms:
        if not os.path.isdir(a.realms):
            die(f"{a.realms} is not a folder (--realms)")
        for name in os.listdir(a.realms):
            pack = os.path.join(a.realms, name, "pack.yaml")
            if os.path.isfile(pack):
                for line in open(pack):
                    if line.startswith("version:"):
                        versions[name] = line.split(":", 1)[1].strip().strip("\"'")
    nodes = [t.lower() + "-implement" for t in tasks]
    steps, submits = {}, False
    for name in sorted(os.listdir(a.outputs)):
        stem, ext = os.path.splitext(name)
        if ext != ".json" or stem == "retro" or any(stem == n or stem.startswith(n + "-") for n in nodes):
            continue
        try:
            with open(os.path.join(a.outputs, name)) as f:
                doc = json.load(f)
            if stem == "plan" and a.describe_contracts:
                _describe(doc)
            if stem == "spec" and versions:
                _repin(doc, versions)
            text = json.dumps(doc, separators=(",", ":"), ensure_ascii=False)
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
