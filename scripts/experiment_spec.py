"""The spec of an experiment (loop experiments design §5.1, §5.8): its arms, their four layers, the mode, the seed.

    load_spec(path)                 reads experiment.yaml; raises SpecError with a one-line reason on any fault
    layer_hashes(arm)               the sha256 of each layer's canonical JSON
    differing_layers(a, b)          the sorted names of the layers whose hashes differ
    comparability_key(spec, arm, env)  what two baseline cells must share to be reused (§5.8)

Run it with PyYAML (uv run --no-project --with PyYAML==6.0.4 python -I ...), as the repo's other scripts do.
"""
from __future__ import annotations

import hashlib
import json
import re
from dataclasses import dataclass, field
from pathlib import Path

import yaml

SCHEMA = "ygg.experiment/v1"
LAYERS = ("weights", "engine", "harness", "reasoning")
MODES = ("fast", "full")
BASELINE_REPEATS = 6  # full mode: the baseline's cells double as the A/A calibration (§5.1)
ARM_REPEATS = 3


class SpecError(Exception):
    """A spec that cannot be run; the message is one line and names the field."""


@dataclass(frozen=True)
class Arm:
    name: str
    layers: dict
    entry: str = ""  # what ygg-models.sh loads for this arm; not a layer, so it is not hashed
    model: str = ""  # the name that the endpoints of the config give the arm's model; "" is the entry's
    serve: dict = field(default_factory=dict)  # the arm's run file (`ygg run --serve`): default and steps


@dataclass(frozen=True)
class Spec:
    id: str
    mode: str
    method_version: int
    task: str
    task_version: str
    baseline: str
    arms: tuple
    repeats: dict
    seed: int
    weights_sha256: str


def _canonical(layer: dict) -> str:
    return json.dumps(layer, sort_keys=True, separators=(",", ":"))


def layer_hashes(arm: Arm) -> dict:
    return {name: hashlib.sha256(_canonical(arm.layers[name]).encode()).hexdigest() for name in sorted(arm.layers)}


def differing_layers(a: Arm, b: Arm) -> list:
    ha, hb = layer_hashes(a), layer_hashes(b)
    return sorted(name for name in set(ha) | set(hb) if ha.get(name) != hb.get(name))


def comparability_key(spec: Spec, arm: Arm, env: dict) -> str:
    """The key of §5.8: the task and its version, each layer's hash, the Ygg build, the lab graph's and prompts'
    hash, the reference reviewer and the method version, the arm's model where it names one, and the place that its cells
    get: its run file, else the config's `serve`. The arm's own name is not part of it."""
    parts = {
        "task": [spec.task, spec.task_version],
        "layers": layer_hashes(arm),
        "ygg_build": env.get("ygg_build", ""),
        "lab_sha256": env.get("lab_sha256", ""),
        "reviewer": env.get("reviewer", ""),
        "method_version": spec.method_version,
    }
    serve = arm.serve or env.get("serve") or {}
    if arm.model or serve:  # without them the key is the one that it was before there were any
        parts["place"] = [arm.model, serve]
    return hashlib.sha256(_canonical(parts).encode()).hexdigest()


def _other_model(a: Arm, b: Arm) -> bool:
    """Whether the two name different models. An arm with no name says nothing of it. Where one has only its entry, and the
    entries differ, nobody can tell: the `model:` of the other can be the same weights under their name at its endpoint."""
    one, two = a.model or a.entry, b.model or b.entry
    return bool(one and two) and one != two and (bool(a.model and b.model) or a.entry == b.entry)


def _need(cond: bool, reason: str) -> None:
    if not cond:
        raise SpecError(reason)


def load_spec(path) -> Spec:
    try:
        doc = yaml.safe_load(Path(path).read_text())
    except (OSError, yaml.YAMLError) as e:
        raise SpecError(f"cannot read the spec: {e}") from e
    _need(isinstance(doc, dict), "the spec is not a mapping")
    _need(doc.get("schema") == SCHEMA, f"schema must be {SCHEMA}")
    for field in ("id", "task", "baseline", "arms"):
        _need(field in doc, f"{field} is missing")
    mode = doc.get("mode")
    _need(mode in MODES, f"mode must be one of {', '.join(MODES)}, not {mode!r}")
    seed = doc.get("seed")
    _need(isinstance(seed, int) and not isinstance(seed, bool), f"seed must be an integer, not {seed!r}")
    weights = doc.get("weights_sha256")
    _need(isinstance(weights, str) and re.fullmatch(r"[0-9a-f]{64}", weights) is not None,
          "weights_sha256 must be a 64-digit hex hash, in quotes")
    method = doc.get("method_version")
    _need(isinstance(method, int) and not isinstance(method, bool), "method_version must be an integer")
    task = doc["task"]
    _need(isinstance(task, dict) and "id" in task and "version" in task, "task needs an id and a version")
    raw_arms = doc["arms"]
    _need(isinstance(raw_arms, dict) and raw_arms, "arms must be a mapping with at least one arm")
    arms = []
    for name, layers in raw_arms.items():
        _need(isinstance(layers, dict), f"arm {name} is not a mapping")
        for layer in LAYERS:
            _need(isinstance(layers.get(layer), dict), f"arm {name} has no layer {layer}")
        serve = layers.get("serve") or {}
        _need(isinstance(serve, dict) and set(serve) <= {"default", "steps"},
              f"arm {name}: serve is the arm's run file, a mapping with default, steps or both")
        arms.append(Arm(str(name), {layer: layers[layer] for layer in LAYERS}, str(layers.get("entry", "")),
                        str(layers.get("model", "")), serve))
    names = [a.name for a in arms]
    _need(doc["baseline"] in names, f"baseline {doc['baseline']!r} is not one of the arms")
    for i, a in enumerate(arms):
        for b in arms[:i]:
            pair = f"arms {b.name} and {a.name} differ in"
            _need(a.serve == b.serve or a.layers["engine"] != b.layers["engine"],
                  f"{pair} serve, which is where they run, and not in the layer engine: add a line to the engine of one that "
                  "says the difference and names no endpoint, such as `place: other-server`, or give both the same serve")
            _need(not _other_model(a, b) or a.layers["weights"] != b.layers["weights"],
                  f"{pair} model, and not in the layer weights: write in the weights of each what it is, such as "
                  "`source:`, `quant:` or `file_sha256:`, or give both the same model")
            _need(layer_hashes(a) != layer_hashes(b), f"arms {b.name} and {a.name} have equal layers")
    given = doc.get("repeats") or {}
    _need(isinstance(given, dict), "repeats must be a mapping")
    repeats = {}
    for a in arms:
        is_base = a.name == doc["baseline"]
        want = BASELINE_REPEATS if is_base else ARM_REPEATS
        n = given.get(a.name, given.get("baseline" if is_base else "default", want))
        _need(isinstance(n, int) and not isinstance(n, bool), f"repeats for {a.name} must be an integer")
        if mode == "full":
            kind = "baseline" if is_base else "arm"
            _need(n >= want, f"repeats for the {kind} {a.name} is {n}, below {want}")
            repeats[a.name] = n
        else:
            repeats[a.name] = 1  # fast mode: one cell per arm, whatever repeats says (§5.8)
    return Spec(str(doc["id"]), mode, method, str(task["id"]), str(task["version"]), doc["baseline"],
                tuple(arms), repeats, seed, weights)
