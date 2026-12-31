#!/usr/bin/env python3
# The candidate smoke of the loop experiments (design §7, step 0): before any cell runs, ygg says whether each arm has a
# place, and each arm's candidate loads through ygg-models.sh at its own context and answers one request.
#   experiment-smoke.py --spec FILE --ygg-config FILE --frozen DIR [--models FILE] [--ygg CMD] [--arm NAME] [--allow-not-fit]
# --ygg-config and --frozen are those of `experiment.py run`: `ygg run --dry-run` reads the graph of the frozen run with the
# config and the run file that a cell of the arm would have. It starts nothing and asks no endpoint.
# Prints one line per arm, in the spec's order:
#   PASS <arm> <load seconds>s <tokens per second> tok/s, or: PASS <arm> its place is in order, and it has nothing to load
#   FAIL <arm>: <reason>            ygg would refuse the arm's config or its run file
#   FAIL <arm>: <reason>            the load failed (the last line of its output; "the server does not know --ple" when
#                                   the build is too old for the ISTA n-gram table), or the server did not answer
#   DOES NOT FIT <arm>: <reason>    the load ran out of memory (design §5.3: reported, not scored)
# Exit 1 when an arm is FAIL, or DOES NOT FIT without --allow-not-fit; else 0. The arm's candidate is the model-list entry
# its `entry:` names; --models is needed when an arm has one. The models file is passed to ygg-models.sh and never read or printed here. YGG_MODELS_SH
# replaces the ygg-models.sh beside this script (the test does). Needs PyYAML (uv run --no-project --with PyYAML==6.0.4).
import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import experiment_engine as ee  # noqa: E402
import experiment_spec as es  # noqa: E402

LOAD_TIMEOUT = 1800  # a first load of a big model reads tens of gigabytes
ASK_TIMEOUT = 300
OUT_OF_MEMORY = re.compile(r"out of memory|cudamalloc|failed to allocate|\boom\b")


def models_sh() -> str:
    return os.environ.get("YGG_MODELS_SH") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "ygg-models.sh")


def run(models: str, *args: str, timeout: int) -> subprocess.CompletedProcess:
    return subprocess.run([models_sh(), "--models", models, *args], capture_output=True, text=True, timeout=timeout)


def last_line(text: str) -> str:
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    return lines[-1] if lines else "no output"


def smoke_arm(arm: es.Arm, models: str, engine: ee.ExperimentEngine):
    """Returns (kind, text): kind is PASS, FAIL or DOES NOT FIT."""
    refused = engine.refused_place(arm)
    if refused:
        return "FAIL", refused
    if not arm.entry:
        return "PASS", "its place is in order, and it has nothing to load"
    started = time.monotonic()
    try:
        load = run(models, "load", arm.entry, timeout=LOAD_TIMEOUT)
    except subprocess.TimeoutExpired:
        return "FAIL", f"the load of {arm.entry} took more than {LOAD_TIMEOUT} seconds"
    load_s = time.monotonic() - started
    output = (load.stdout or "") + (load.stderr or "")
    if load.returncode != 0:
        low = output.lower()
        if OUT_OF_MEMORY.search(low):
            return "DOES NOT FIT", last_line(output)
        if "--ple" in low:
            return "FAIL", "the server does not know --ple: " + last_line(output)
        return "FAIL", last_line(output)
    status = run(models, "status", timeout=60)
    url = next((w.strip(",") for w in status.stdout.split() if w.startswith("http")), "")
    if not url:
        return "FAIL", "the server's status names no URL: " + last_line(status.stdout + status.stderr)
    body = json.dumps({"model": arm.entry, "max_tokens": 64,
                       "messages": [{"role": "user", "content": "Reply with the single word: ok"}]}).encode()
    request = urllib.request.Request(url + "/v1/chat/completions", body, {"Content-Type": "application/json"})
    asked = time.monotonic()
    try:
        with urllib.request.urlopen(request, timeout=ASK_TIMEOUT) as r:
            answer = json.load(r)
    except (urllib.error.URLError, OSError, ValueError) as e:
        return "FAIL", f"the server did not answer: {e}"
    seconds = max(time.monotonic() - asked, 1e-6)
    tokens = (answer.get("usage") or {}).get("completion_tokens", 0)
    return "PASS", f"{load_s:.0f}s {tokens / seconds:.1f} tok/s"


def main() -> int:
    ap = argparse.ArgumentParser(description="the candidate smoke of the loop experiments")
    ap.add_argument("--spec", required=True)
    ap.add_argument("--models")
    ap.add_argument("--ygg-config", required=True)
    ap.add_argument("--frozen", required=True)
    ap.add_argument("--ygg", default=os.environ.get("YGG_CMD", "ygg"))
    ap.add_argument("--arm", action="append", default=[])
    ap.add_argument("--allow-not-fit", action="store_true")
    a = ap.parse_args()
    try:
        spec = es.load_spec(a.spec)
    except es.SpecError as e:
        print(f"experiment-smoke: {e}", file=sys.stderr)
        return 2
    names = {arm.name for arm in spec.arms}
    unknown = [n for n in a.arm if n not in names]
    if unknown:
        print(f"experiment-smoke: no arm {unknown[0]} in the spec", file=sys.stderr)
        return 2
    arms = [arm for arm in spec.arms if not a.arm or arm.name in a.arm]
    if not a.models and any(arm.entry for arm in arms):
        print("experiment-smoke: an arm has an entry that ygg-models.sh loads: --models names its list", file=sys.stderr)
        return 2
    engine = ee.ExperimentEngine(frozen=a.frozen, ygg_config=a.ygg_config, ygg=a.ygg)
    try:
        ee.operator_config(a.ygg_config)
    except ee.ConfigRefused as e:
        print(f"experiment-smoke: {e}", file=sys.stderr)
        return 2
    status = 0
    for arm in arms:
        kind, text = smoke_arm(arm, a.models, engine)
        print(f"PASS {arm.name} {text}" if kind == "PASS" else f"{kind} {arm.name}: {text}", flush=True)
        if kind == "FAIL" or (kind == "DOES NOT FIT" and not a.allow_not_fit):
            status = 1
    return status


if __name__ == "__main__":
    sys.exit(main())
