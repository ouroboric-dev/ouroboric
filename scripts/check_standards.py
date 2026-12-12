#!/usr/bin/env python3
# Check that a repo obeys the standards of its chain (design §9: docs/1-company/design/2026-12-11-tree-and-standards-design.md).
# This part reads the rule headings of each level of the chain, root first, and checks them:
#   - a rule heading is exactly "## <ID> (MUST|SHOULD|MAY) <title>", in standards/**/*.md, outside code fences;
#   - an ID is unique across the chain, and a prefix belongs to the highest level that uses it;
#   - a "Tightens:" line, the first non-blank line under a heading, is "none" or IDs of rules a level above defines,
#     and the rule's word is no weaker than the word of each rule it tightens.
# check_data reads the data files (standards/**/*.yaml) and checks that they merge one way (design §9.2): a list holds
# every entry of the list above, a mapping merges key by key, a number moves only in its known stricter direction
# (STRICTER), and any other scalar is equal. urd/exceptions.yaml is never merged.
# check_exceptions reads each level's urd/exceptions.yaml (OU-UR-01) and checks the records, and their expiry.
# A folder of standards/ that holds a .git entry is a submodule, not a rule file (design §9.5).
# The module has no side effects on import.
from __future__ import annotations

import os
import re
from datetime import date, datetime
from dataclasses import dataclass
from pathlib import Path

import yaml

STRENGTH = {"MUST": 3, "SHOULD": 2, "MAY": 1}
ID = r"[A-Z]{2,}(?:-[A-Z]{2,})?-\d{2,}"
LOOKS_LIKE_RULE = re.compile(r"^#{1,6}\s+[A-Z]{2,}(-[A-Z0-9]+)+\b")
RULE = re.compile(rf"^## (?P<id>{ID}) \((?P<word>MUST|SHOULD|MAY)\) (?P<title>\S.*)$")
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
TIGHTENS = re.compile(r"^Tightens:\s*(?P<body>.*?)\s*$")
TIGHTENS_BODY = re.compile(rf"^(none|{ID}(?: \([^)]*\))?(?:, {ID}(?: \([^)]*\))?)*)$")
PAREN = re.compile(r" \([^)]*\)")
EXCEPTION_ID = re.compile(r"^EX-\d{4}-\d{3}$")
EXCEPTION_FIELDS = ("id", "rule", "scope", "what", "why", "approved_by", "date", "expires")

# (file relative to standards/, dotted key) -> the direction in which a number is stricter. It is the only number with
# a known direction. A new limit adds an entry here, in the same pull request as the rule.
STRICTER: dict[tuple[str, str], str] = {("hvergelmir/baseline.yaml", "images.min_age_days"): "higher"}
NOT_MERGED = {"urd/exceptions.yaml"}


@dataclass(frozen=True)
class Problem:
    where: str
    message: str
    warning: bool = False

    def __str__(self) -> str:
        kind = "warning: " if self.warning else ""
        return f"check-standards: {self.where}: {kind}{self.message}"


@dataclass(frozen=True)
class Level:
    name: str
    standards: Path


@dataclass(frozen=True)
class Rule:
    id: str
    word: str
    title: str
    tightens: tuple[str, ...]
    level: str
    where: str


def _files(standards: Path, suffix: str) -> list[Path]:
    found: list[Path] = []
    for folder, dirs, files in os.walk(standards):
        # a folder with a .git entry is a submodule: not ours to read
        dirs[:] = sorted(d for d in dirs if not (Path(folder, d) / ".git").exists())
        found += [Path(folder, f) for f in files if f.endswith(suffix)]
    return sorted(found)


def _markdown_files(standards: Path) -> list[Path]:
    return _files(standards, ".md")


def _next_content(lines: list[str], start: int) -> int | None:
    for i in range(start, len(lines)):
        if lines[i].strip():
            return i
    return None


def parse_rules(level: Level) -> tuple[list[Rule], list[Problem]]:
    rules: list[Rule] = []
    problems: list[Problem] = []
    for path in _markdown_files(level.standards):
        rel = f"{level.name}:standards/{path.relative_to(level.standards).as_posix()}"
        lines = path.read_text(encoding="utf-8").splitlines()
        fence: tuple[str, int] | None = None
        for i, line in enumerate(lines):
            m = FENCE.match(line)
            if fence:
                if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= fence[1] and not line.strip()[len(m.group(1)):]:
                    fence = None
                continue
            if m:
                fence = (m.group(1)[0], len(m.group(1)))
                continue
            if not LOOKS_LIKE_RULE.match(line):
                continue
            where = f"{rel}:{i + 1}"
            h = RULE.match(line)
            if not h:
                problems.append(Problem(where, f"rule heading does not parse: {line!r} "
                                        "(want '## <ID> (MUST|SHOULD|MAY) <title>')"))
                continue
            tightens: tuple[str, ...] = ()
            j = _next_content(lines, i + 1)
            if j is not None and TIGHTENS.match(lines[j]):
                body = TIGHTENS.match(lines[j]).group("body")
                if not TIGHTENS_BODY.match(body):
                    problems.append(Problem(f"{rel}:{j + 1}", f"Tightens line does not parse: {lines[j]!r} "
                                            "(want 'Tightens: none' or 'Tightens: <ID>[ (<text>)], ...')"))
                elif body != "none":
                    tightens = tuple(re.findall(ID, PAREN.sub("", body)))
            rules.append(Rule(h["id"], h["word"], h["title"], tightens, level.name, where))
    return rules, problems


def check_rules(chain: list[Level]) -> tuple[dict[str, Rule], list[Problem]]:
    by_id: dict[str, Rule] = {}
    owner: dict[str, str] = {}  # prefix -> the highest level that uses it
    problems: list[Problem] = []
    for level in chain:
        rules, found = parse_rules(level)
        problems += found
        above = dict(by_id)  # the rules of the levels above
        for r in rules:
            if r.id in by_id:
                problems.append(Problem(r.where, f"duplicate rule ID {r.id} (also in {by_id[r.id].where})"))
                continue
            prefix = r.id.split("-")[0]
            if owner.setdefault(prefix, level.name) != level.name:
                problems.append(Problem(r.where, f"prefix {prefix} belongs to {owner[prefix]}, not {level.name}"))
            by_id[r.id] = r
        for r in rules:
            if by_id.get(r.id) is not r:
                continue
            for t in r.tightens:
                target = above.get(t)
                if target is None:
                    problems.append(Problem(r.where, f"{r.id} tightens {t}, which no level above defines"))
                elif STRENGTH[r.word] < STRENGTH[target.word]:
                    problems.append(Problem(
                        r.where, f"{r.id} is a {r.word} but tightens {t}, a {target.word}"))
    return by_id, problems


def _is_number(v: object) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _kind(v: object) -> str:
    return "mapping" if isinstance(v, dict) else "list" if isinstance(v, list) else "scalar"


def _compare(rel: str, key: str, below: object, above: object, who: dict, out: list[str]) -> None:
    """Compare a lower value with the merged value above it. `who` maps a key (and a list entry) to the level that
    first set it. Messages are appended to `out`."""
    label = f"{key}: " if key else ""
    if _kind(below) != _kind(above):
        out.append(f"{label}is a {_kind(below)}, not a {_kind(above)} like the one in {who.get(key, '?')}")
    elif isinstance(above, dict):
        for k, v in below.items():  # a key absent below is inherited
            if k in above:
                _compare(rel, f"{key}.{k}" if key else str(k), v, above[k], who, out)
    elif isinstance(above, list):
        for entry in above:
            if entry not in below:
                out.append(f"{label}drops {entry} from {who.get((key, str(entry)), '?')}")
    elif _is_number(above) and _is_number(below):
        if below == above:
            return
        direction = STRICTER.get((rel, key))
        if direction is None:
            out.append(f"{key}: no direction is known for this number ({below} below {above} in "
                       f"{who.get(key, '?')}); add it to STRICTER in the pull request that adds the rule")
        elif (below < above) == (direction == "higher"):
            out.append(f"{key}: {below} loosens {above} ({who.get(key, '?')})")
    elif below != above:
        out.append(f"{label}{below} differs from {above} ({who.get(key, '?')})")


def _merge(rel: str, key: str, below: object, above: object, level: str, who: dict) -> object:
    """The merge of a lower value into the one above it; the types already agree (or `above` is None)."""
    if above is None:
        _own(key, below, level, who)
        return below
    if isinstance(above, dict) and isinstance(below, dict):
        merged = dict(above)
        for k, v in below.items():
            sub = f"{key}.{k}" if key else str(k)
            merged[k] = _merge(rel, sub, v, above.get(k), level, who) if k in above else _own(sub, v, level, who)
        return merged
    if isinstance(above, list) and isinstance(below, list):
        merged_list = list(above)
        for entry in below:
            if entry not in merged_list:
                merged_list.append(entry)
                who.setdefault((key, str(entry)), level)
        return merged_list
    direction = STRICTER.get((rel, key))
    if direction and _is_number(above) and _is_number(below) and (below > above) == (direction == "higher") \
            and below != above:
        who[key] = level  # the stricter number is the merged one, and this level set it
        return below
    return above  # any other scalar is equal (or already reported)


def _own(key: str, value: object, level: str, who: dict) -> object:
    """Record that `level` set `value` at `key`, for the messages."""
    who.setdefault(key, level)
    if isinstance(value, dict):
        for k, v in value.items():
            _own(f"{key}.{k}" if key else str(k), v, level, who)
    elif isinstance(value, list):
        for entry in value:
            who.setdefault((key, str(entry)), level)
    return value


def check_data(chain: list[Level]) -> list[Problem]:
    problems: list[Problem] = []
    merged: dict[str, object] = {}  # file -> the merge of the levels so far
    who: dict[str, dict] = {}  # file -> key -> the level that first set it
    for level in chain:
        if not level.standards.is_dir():  # a level with no standards/ folder is no problem
            continue
        for path in _files(level.standards, ".yaml"):
            rel = path.relative_to(level.standards).as_posix()
            if rel in NOT_MERGED:
                continue
            where = f"{level.name}:standards/{rel}"
            try:
                data = yaml.safe_load(path.read_text(encoding="utf-8"))
            except (yaml.YAMLError, UnicodeDecodeError) as e:
                first = str(e).strip().splitlines()[0] if str(e).strip() else type(e).__name__
                problems.append(Problem(where, f"{rel}: does not parse: {first}"))
                continue
            if data is None:  # an empty file holds nothing
                continue
            owners = who.setdefault(rel, {})
            if rel in merged:
                found: list[str] = []
                _compare(rel, "", data, merged[rel], owners, found)
                problems += [Problem(where, f"{rel}: {m}") for m in found]
                merged[rel] = _merge(rel, "", data, merged[rel], level.name, owners)
            else:
                merged[rel] = _own("", data, level.name, owners)
    return problems


def _day(v: object) -> date | None:
    """A date, or a string in the form YYYY-MM-DD; anything else is None."""
    if isinstance(v, date) and not isinstance(v, datetime):
        return v
    if isinstance(v, str) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
        try:
            return date.fromisoformat(v)
        except ValueError:
            return None
    return None


def check_exceptions(chain: list[Level], rules: dict[str, Rule], repo: str, below: dict[str, set[str]],
                     today: date) -> list[Problem]:
    """Check the exceptions of each level. `repo` is the repo being checked and `below[level]` the repos under a level.
    An expired exception is an error for the level that holds it when that is `repo`, and a warning for a repo in its
    scope."""
    problems: list[Problem] = []
    seen: dict[str, str] = {}  # exception ID -> the level that holds it
    for level in chain:
        path = level.standards / "urd" / "exceptions.yaml"
        if not path.is_file():
            continue
        where = f"{level.name}:standards/urd/exceptions.yaml"
        try:
            data = yaml.safe_load(path.read_text(encoding="utf-8"))
        except (yaml.YAMLError, UnicodeDecodeError) as e:
            first = str(e).strip().splitlines()[0] if str(e).strip() else type(e).__name__
            problems.append(Problem(where, f"urd/exceptions.yaml: does not parse: {first}"))
            continue
        if data is None:
            continue
        if not isinstance(data, list):
            problems.append(Problem(where, "urd/exceptions.yaml: is not a list of exceptions"))
            continue
        for n, rec in enumerate(data, 1):
            if not isinstance(rec, dict):
                problems.append(Problem(where, f"#{n}: is not a mapping"))
                continue
            raw = rec.get("id")
            name = raw if isinstance(raw, str) and raw else f"#{n}"

            def err(msg: str, warning: bool = False) -> None:
                problems.append(Problem(where, f"{name}: {msg}", warning))

            for f in EXCEPTION_FIELDS:
                if rec.get(f) in (None, "", []):
                    err(f"missing field {f}")
            if isinstance(raw, str) and raw:
                if not EXCEPTION_ID.match(raw):
                    err("the ID is not EX-YYYY-NNN")
                if raw in seen:
                    err("duplicate exception ID")
                seen.setdefault(raw, level.name)
            elif raw not in (None, "", []):
                err("the ID is not EX-YYYY-NNN")
            rule = rec.get("rule")
            if rule not in (None, ""):
                found = rules.get(rule) if isinstance(rule, str) else None
                if found is None or found.level != level.name:
                    err(f"rule {rule} is not a rule of {level.name}")
            scope = rec.get("scope")
            names: list[str] = []
            if scope not in (None, "", []):
                if not isinstance(scope, list) or not all(isinstance(x, str) for x in scope):
                    err("scope is not a list of repo names")
                elif "*" in scope and len(scope) > 1:
                    err("scope mixes * with names")
                else:
                    names = scope
                    for x in names:
                        if x != "*" and x not in below.get(level.name, set()):
                            err(f"scope {x} is not a repo below {level.name}")
            start, end = {}, {}
            for f, store in (("date", start), ("expires", end)):
                if rec.get(f) in (None, ""):
                    continue
                d = _day(rec[f])
                if d is None:
                    err(f"{f} is not YYYY-MM-DD")
                else:
                    store[f] = d
            if start and end and end["expires"] < start["date"]:
                err("expires before its date")
            elif end and today > end["expires"]:
                msg = f"expired on {end['expires'].isoformat()}"
                if repo == level.name:
                    err(msg)
                elif "*" in names or repo in names:
                    err(msg, warning=True)
    return problems
