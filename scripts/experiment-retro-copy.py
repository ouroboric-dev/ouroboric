#!/usr/bin/env python3
# The blind copy of an experiment that Retro A reads (B-481; loop experiments design §6).
#   experiment-retro-copy.py EXPERIMENT_DIR OUT_DIR
# EXPERIMENT_DIR is the folder `experiment.py run` made: experiment.yaml, weights.yaml, cells/, report.md, diagnostics.json,
# run.log (the tool's own log), and project/
# (each cell's own folder, <arm>-<n>/, with its factory.yaml, its serve.yaml and project/.factory/runs/<run id>/). OUT_DIR must not exist. It gets:
#   README.md                what the folder holds (the step is told to read it first)
#   report.md, diagnostics.json, run.log, experiment.yaml (blind arms, no entries), weights.yaml (as it is)
#   cells/<label>-<n>.json   the cell's record
#   cells/<label>-<n>/ledger.jsonl, transcripts/<task>-implement-<k>.jsonl   the run the record names, the implementer of the cell's own task
# The arms have blind labels: the baseline stays `baseline`, the other arms are A, B, C in the spec's order. A model, an
# entry, a provider, an arm name, the operator and the home folder are taken out of every file; the ledger also loses its
# model, provider and endpoint fields, and the login name of a person who approved, who need not be the operator. So are the
# names of the endpoints, their addresses, marks and credentials' variables, and the names that they use for their models: those of the
# config, run file, run.json and ledger of each try of a cell. If such a name is still in a file after that, or a cell
# has no config to take the names from, nothing is written and the exit code is 1. The words of a server whose model did not
# load go too, since such a cell has no config: only "out of memory" stays.
# Its limits: a copy is searched for the names as they are written there, in any letters, and with - or _ in place of / and :.
# A value of our own that equals one of the names is replaced too, except in the outer keys of JSON.
# What is left, and nobody is told: a name of up to 7 letters inside a longer word (`den` in `denhost`), a port alone, a
# model's name written in another way (`Zorblax 9b`), and a name that stands in none of those files. The outer keys of a line
# of JSON stay as they are, so that an endpoint named `node` leaves `ygg.node.id` readable. Read a copy before you share it.
# Exit 2: usage, EXPERIMENT_DIR is not an experiment, or OUT_DIR exists. Needs PyYAML.
import importlib.util
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path
from urllib.parse import quote, urlsplit

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import experiment_spec as es  # noqa: E402

_spec = importlib.util.spec_from_file_location("experiment_record", os.path.join(HERE, "experiment-record.py"))
rec = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rec)

DROP = ("gen_ai.request.model", "gen_ai.response.model", "gen_ai.provider.name", "ygg.agent.cli_version",
        "ygg.person.login", "ygg.endpoint.name", "ygg.endpoint.model", "ygg.endpoint.paid", "ygg.effort")
MODEL = re.compile(r"\b(?:local|openrouter|anthropic|openai)/[\w.:/-]+")
FILE_END = re.compile(r"(?:-\d{5}-of-\d{5})?\.gguf$")  # a model's file, which may be one of several parts

README = """# What this folder holds

A blind copy of one loop experiment, for the factory retro. The arms are labelled `baseline`, `A`, `B`, `C`; you do not
know the model, quant or context size behind a label, and you do not need to.

- `report.md`: the score and the verdicts. `diagnostics.json`: the noise floor, power and the other numbers.
- `experiment.yaml`: the spec, with the blind labels and no model entry, model or endpoint (its cells' `spec_sha256` is the original's, so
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


class NoNames(Exception):
    """Nobody can tell which names a cell's texts may hold."""


class Names:
    """What the copy must not say of the places: {text: what stands in its place}."""

    # words that this copy writes itself, and the model of a scripted role
    OURS = {"baseline", "model", "endpoint", "operator", "none", "scripted"}
    NOT_LOADED = "the model did not load"

    def __init__(self):
        self.found = {}

    def add(self, name, instead: str) -> None:
        name = str(name or "").strip()
        if not name or name.lower() in self.OURS:
            return
        name = name.lstrip("~")  # `~maker/model-latest`: the ~ is no part of the names
        forms = {name, FILE_END.sub("", name), quote(name, safe="")}
        if "/" in name:  # as a file or an address holds it, and each of its parts
            forms |= {name.replace("/", s) for s in ("-", "--", "_")}
            forms |= {FILE_END.sub("", p) for p in name.split("/") if len(p) > 2}
        forms |= {f.replace(":", s) for f in forms for s in ("-", "_")}
        for form in forms:
            for text in (form, json.dumps(form)[1:-1], json.dumps(form, ensure_ascii=False)[1:-1]):
                self.found.setdefault(text, instead)

    def endpoints(self, given) -> None:
        for name, e in (given or {}).items():
            self.add(name, "endpoint")
            e = e or {}
            url = str(e.get("url") or "")
            if url:
                at = urlsplit(url)
                for text in (url, at.netloc, "" if at.hostname in ("localhost", "127.0.0.1") else at.hostname):
                    self.found.setdefault(text, "endpoint")
                first, _, domain = (at.hostname or "").partition(".")
                if domain and not first.isdigit() and first not in ("api", "www"):
                    self.add(first, "endpoint")
            c = e.get("credential") or {}
            self.add(c.get("env"), "credential")
            for word in c.get("command") or []:
                if len(str(word)) > 4:
                    self.add(word, "credential")
            for model, facts in (e.get("models") or {}).items():
                self.add(model, "model")
                self.add((facts or {}).get("as"), "model")

    def serve(self, given) -> None:
        given = given or {}
        for name in [*(given.get("default") or []), *(given.get("steps") or {}).values()]:
            self.add(name, "endpoint")

    def spec(self, file: Path) -> None:
        for arm in yaml.safe_load(file.read_text())["arms"].values():
            self.add(arm.get("entry"), "model")
            self.add(arm.get("model"), "model")
            self.serve(arm.get("serve"))

    def not_loaded(self, record: dict, root: str) -> None:
        """The reason of a cell that has no run is the last line of a server: a path, a model, a host. It is in the report too."""
        reason = str(record.get("reason") or "")
        if record.get("run_id") or not reason or reason in ("out of memory", "interrupted"):
            return
        for text in (reason, at_home(reason, root)):
            self.found.setdefault(text, self.NOT_LOADED)

    def cell(self, folder: Path) -> None:
        """The names of one try of a cell. One that ended before it had a config ran nothing."""
        file = folder / "factory.yaml"
        config = (yaml.safe_load(file.read_text()) if file.is_file() else None) or {}
        self.endpoints(config.get("endpoints"))
        self.serve(config.get("serve"))
        for role in (config.get("roles") or {}).values():
            self.add((role or {}).get("model"), "model")
        if (folder / "serve.yaml").is_file():
            self.serve(yaml.safe_load((folder / "serve.yaml").read_text()))
        for run in sorted(folder.glob("project/.factory/runs/*")):
            self.run(run)

    def run(self, run: Path) -> None:
        state = json.loads((run / "run.json").read_text()) if (run / "run.json").is_file() else {}
        self.serve(state.get("serve"))
        for step in [*(state.get("steps") or {}).values(), *(state.get("roles") or {}).values()]:
            self.step(step.get("endpoint"), step.get("endpoint_model"), step.get("model"))
        for name, e in (state.get("endpoints") or {}).items():
            self.add(name, "endpoint")
            self.add(e.get("address_mark"), "endpoint")
            self.add(e.get("credential_mark"), "credential")
        for line in (run / "ledger.jsonl").read_text().splitlines() if (run / "ledger.jsonl").is_file() else []:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            self.step(d.get("ygg.endpoint.name"), d.get("ygg.endpoint.model"), d.get("gen_ai.request.model"))

    def step(self, endpoint, own, common) -> None:
        self.add(endpoint, "endpoint")
        self.add(own, "model")
        self.add(common, "model")


def pattern(text: str) -> str:
    """Finds text in any letters. A short plain word must stand alone, so that an endpoint `den` leaves a garden as it is."""
    p = re.escape(text)
    return rf"(?<![A-Za-z0-9]){p}(?![A-Za-z0-9])" if re.fullmatch(r"[A-Za-z0-9]{1,7}", text) else p


def at_home(s: str, root: str) -> str:
    s, home = s.replace(root, "/experiment"), os.path.expanduser("~")
    return s if home in ("/", "") else s.replace(home, "~")


def walk(value, text, key, depth=0):
    """A value of JSON with TEXT on each string, and KEY(name, depth) on each key."""
    if isinstance(value, str):
        return text(value)
    if isinstance(value, list):
        return [walk(v, text, key, depth + 1) for v in value]
    if not isinstance(value, dict):
        return value
    out = {}
    for k, v in value.items():
        k = key(k, depth)
        while k in out:  # two names that have the same word now
            k += "+"
        out[k] = walk(v, text, key, depth + 1)
    return out


def dump(value, **how) -> str:
    s = json.dumps(value, ensure_ascii=False, **how)
    try:
        s.encode()
    except UnicodeEncodeError:  # half of a pair, as a program cut it
        s = json.dumps(value, **how)
    return s


class Scrub:
    def __init__(self, labs: dict, names: Names, cell_root: str):
        self.labs, self.instead = labs, {k.lower(): v for k, v in names.found.items() if k}
        # one pattern, the longest first: an arm may be named after its endpoint, and a server after its model
        arms = {n: rf"(?<![A-Za-z0-9_]){re.escape(n)}(?![A-Za-z0-9_])" for n in labs if n.lower() not in self.instead}
        every = sorted([*((n, p) for n, p in arms.items()), *((n, f"(?i:{pattern(n)})") for n in self.instead)], key=lambda x: -len(x[0]))
        self.names = re.compile("|".join(p for _, p in every))
        self.cell_root = cell_root

    def name(self, found) -> str:
        return self.labs.get(found[0]) or self.instead[found[0].lower()]

    def text(self, s: str) -> str:
        s = MODEL.sub("model", self.names.sub(self.name, at_home(s, self.cell_root)))
        for w in rec.operator_words():
            s = re.sub(rf"(?<![A-Za-z0-9_]){re.escape(w)}(?![A-Za-z0-9_])", "operator", s, flags=re.I)
        return s

    def lines(self, s: str) -> str:
        """A ledger or a transcript: one JSON value a line. Its outer keys are the program's; a deeper one can be a name."""
        lines = []
        for line in s.split("\n"):
            try:
                d = json.loads(line)
            except ValueError:
                lines.append(self.text(line))
                continue
            for k in DROP if isinstance(d, dict) else ():
                d.pop(k, None)
            lines.append(dump(walk(d, self.text, lambda k, depth: self.text(k) if depth else k), separators=(",", ":")))
        return "\n".join(lines)

    def ours(self, value: dict, **known) -> str:
        """A record or the diagnostics, which this repo's scripts write: a key of theirs is a word of ours or an arm."""
        return dump({**walk(value, self.text, lambda k, _: self.labs.get(k, k)), **known}, indent=2, sort_keys=True) + "\n"


def run_dir(src: Path, arm: str, repeat: int, run_id: str):
    """The folder of the run a record names: a cell run again has `.tryN` folders, so the run id decides. A cell whose model
    did not load has none, though a try before it can have a folder."""
    if not run_id:
        return None
    for d in sorted(src.glob(f"project/{arm}-{repeat}*/project/.factory/runs/{run_id}")):
        if d.is_dir():
            return d
    return None


def build(src: Path, dest: Path, names: Names) -> int:
    spec, why = rec.load_spec_text(src / "experiment.yaml")
    if spec is None:
        print(f"experiment-retro-copy: {src / 'experiment.yaml'}: {why}", file=sys.stderr)
        return 2
    labs = labels(spec)
    names.spec(src / "experiment.yaml")
    records = [(p, json.loads(p.read_text())) for p in sorted((src / "cells").glob("*.json")) if ".invalid-" not in p.name]
    for _, r in records:
        d = run_dir(src, r.get("arm"), r.get("repeat"), r.get("run_id", ""))
        if d is not None and not (d.parents[3] / "factory.yaml").is_file():
            raise NoNames(f"{d.parents[3] / 'factory.yaml'} is not there, so nobody can tell which names the cell's texts hold")
    # every try of every cell, before the first text: a name of one may stand in the log or in the report
    for folder in sorted(p for p in src.glob("project/*") if p.is_dir()):
        names.cell(folder)
    for p in sorted((src / "cells").glob("*.json")):
        names.not_loaded(json.loads(p.read_text()), str(src))
    scrub = Scrub(labs, names, str(src))
    for name in ("report.md", "experiment.yaml", "run.log"):
        if (src / name).is_file():
            (dest / name).write_text(scrub.text((src / name).read_text(errors="replace")))
    if (src / "diagnostics.json").is_file():
        (dest / "diagnostics.json").write_text(scrub.ours(json.loads((src / "diagnostics.json").read_text())))
    if (src / "weights.yaml").is_file():  # as it is: its sha256 is the spec's weights_sha256
        (dest / "weights.yaml").write_bytes((src / "weights.yaml").read_bytes())
    (dest / "cells").mkdir()
    for _, r in records:
        label = labs.get(r.get("arm"), "unknown")
        stem = f"{label}-{r.get('repeat')}"
        d = run_dir(src, r.get("arm"), r.get("repeat"), r.get("run_id", ""))
        if d is None:  # a cell reused from another experiment: nobody can tell which names a note of its ledger holds
            r = dict(r, harness_causes=[{k: v for k, v in c.items() if k != "note"} for c in r.get("harness_causes") or []])
        (dest / "cells" / f"{stem}.json").write_text(scrub.ours(r, arm=label))
        if d is None:
            continue
        cell = dest / "cells" / stem
        (cell / "transcripts").mkdir(parents=True)
        if (d / "ledger.jsonl").is_file():
            (cell / "ledger.jsonl").write_text(scrub.lines((d / "ledger.jsonl").read_text()))
        mine = re.compile(rf"^{re.escape(str(r.get('task_id', '')).lower())}-implement-\d+\.jsonl?$")
        for t in sorted((d / "transcripts").glob("*")) if (d / "transcripts").is_dir() else []:
            if t.is_file() and mine.match(t.name):
                (cell / "transcripts" / t.name).write_text(scrub.lines(t.read_text(errors="replace")))
    (dest / "README.md").write_text(README)
    return 0


def said(t: str) -> str:
    """What a name is searched in: the lines, and of a line of JSON all but its outer keys."""
    words = []
    for line in t.split("\n"):
        try:
            walk(json.loads(line), lambda s: words.append(s) or s, lambda k, depth: (words.append(k) if depth else None) or k)
        except ValueError:
            words.append(line)
    return "\n".join(words)


def residue(dest: Path, spec, names: Names) -> list:
    """The files that still name the operator, an endpoint, a model or an arm of the spec."""
    banned = [a.name for a in spec.arms if a.name != spec.baseline]
    places = re.compile("|".join(f"(?i:{pattern(n)})" for n in names.found if n) or "(?!)")
    found, ours = [], set(labels(spec).values())
    for f in sorted(p for p in dest.rglob("*") if p.is_file()):
        t = f.read_text(errors="replace")
        operator = rec.names_operator(t)
        if f.suffix == ".jsonl":
            t = said(t)
        hit = operator or next((b for b in banned if re.search(
            rf"(?<![A-Za-z0-9_]){re.escape(b)}(?![A-Za-z0-9_])", t) and b not in ("A", "B", "C")), "")
        if f.suffix == ".json":  # its keys are ours
            words = []
            walk(json.loads(t), lambda s: words.append(s) or s, lambda k, _: k)
            t = "\n".join(words)
        if not hit and f.name != "README.md":  # its words are this script's own, and so is the label of an arm
            hit = next((m[0] for m in places.finditer(t) if m[0] not in ours), "")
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
        names = Names()
        try:
            rc = build(src, tmp, names)
        except NoNames as e:
            print(f"experiment-retro-copy: {e}", file=sys.stderr)
            rc = 1
        if rc == 0:
            spec, _ = rec.load_spec_text(src / "experiment.yaml")
            left = residue(tmp, spec, names)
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
