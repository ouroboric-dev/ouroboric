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
# The command (main) derives the repo's chain from the tree: from the root down, every submodule of an umbrella's
# .gitmodules is below it (except one under standards/), and a child that umbrella.yaml lists kind: umbrella is walked
# into. It fails when the ## Standards list of AGENTS.md differs, runs the three checks over that chain, and, in an
# umbrella, checks each child its umbrella.yaml lists at its pinned commit: its chain, and for a child umbrella the
# three checks over this chain with the child's standards below it, so a change here brings the child's fixes.
# Each level above is a shallow, sparse clone of its main (Tree); the repo being checked is read from DIR, its working
# tree. Exit 0 no error (warnings allowed), 1 an error, 2 usage or a fetch failure.
#   check-standards --root OWNER/NAME [--repo OWNER/NAME] [--github URL] [--today YYYY-MM-DD] [DIR]
# The module has no side effects on import.
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import tempfile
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


def _reason(e: Exception) -> str:
    """Why a file could not be read, in a few words."""
    if isinstance(e, UnicodeDecodeError):
        return f"not UTF-8 (byte {e.start})"
    if isinstance(e, OSError) and e.strerror:
        return e.strerror
    return str(e) or type(e).__name__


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
        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except (UnicodeDecodeError, OSError) as e:
            problems.append(Problem(rel, f"cannot read: {_reason(e)}"))
            continue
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
                text = path.read_text(encoding="utf-8")
            except (UnicodeDecodeError, OSError) as e:
                problems.append(Problem(where, f"{rel}: cannot read: {_reason(e)}"))
                continue
            try:
                data = yaml.safe_load(text)
            except yaml.YAMLError as e:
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
        if not os.path.lexists(path):
            continue
        where = f"{level.name}:standards/urd/exceptions.yaml"
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError) as e:
            problems.append(Problem(where, f"urd/exceptions.yaml: cannot read: {_reason(e)}"))
            continue
        try:
            data = yaml.safe_load(text)
        except yaml.YAMLError as e:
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
                msg = f"expired after {end['expires'].isoformat()}"  # expires is the last day covered
                if repo == level.name:
                    err(msg)
                elif "*" in names or repo in names:
                    err(msg, warning=True)
    return problems


# --- the tree, the chain and the command ---

GIT_TIMEOUT = 60
SHA = re.compile(r"^[0-9a-f]{40}(?:[0-9a-f]{24})?$")
OWNER_NAME = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
GITHUB_URL = re.compile(r"^(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)"
                        r"(?P<owner>[A-Za-z0-9_.-]+)/(?P<name>[A-Za-z0-9_.-]+?)(?:\.git)?(?:/.*)?$")
LOCAL_LINK = "standards/README.md"
CHAIN_LINK = re.compile(r"^https://github\.com/(?P<owner>[A-Za-z0-9_.-]+)/(?P<name>[A-Za-z0-9_.-]+)"
                        r"/blob/main/standards/README\.md$")
CHAIN_LINK_FORM = f"{LOCAL_LINK} or https://github.com/OWNER/REPO/blob/main/standards/README.md"
LIST_ITEM = re.compile(r"^\s*\d+[.)]\s+(?P<body>\S.*)$")
LINK = re.compile(r"^\[(?P<name>[^\]]+)\]\((?P<link>[^)\s]+)\)")


class FetchError(Exception):
    def __init__(self, repo: str, ref: str, detail: str):
        super().__init__(f"cannot fetch {repo} at {ref}: {detail}")


class ChainError(Exception):
    def __init__(self, where: str, message: str):
        super().__init__(message)
        self.where, self.message = where, message


def owner_name(url: str, base: str | None = None) -> str | None:
    """owner/name of a GitHub URL (https or SSH, with or without .git and a path after it), or of a URL under `base`
    (the --github prefix); None for anything else."""
    url = url.strip()
    m = GITHUB_URL.match(url)
    if m:
        return f"{m['owner']}/{m['name']}"
    if base and url.startswith(base):
        rest = url[len(base):].rstrip("/")
        rest = rest[:-4] if rest.endswith(".git") else rest
        return rest if OWNER_NAME.match(rest) else None
    return None


def _repo_arg(value: str, base: str) -> str | None:
    """A repo given as owner/name or as a URL, normalised to owner/name."""
    value = value.strip()
    if OWNER_NAME.match(value) and not value.endswith(".git"):
        return value
    return owner_name(value, base)


def _bare(repo: str) -> str:
    return repo.split("/", 1)[1]


# The variables that tie git to one repo, as `git rev-parse --local-env-vars` prints them (git 2.56). A pre-commit hook
# runs with some set (GIT_INDEX_FILE, GIT_DIR) for the user's repo: a clone that kept them would write there.
LOCAL_ENV_VARS = ("GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_CONFIG", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT",
                  "GIT_OBJECT_DIRECTORY", "GIT_DIR", "GIT_WORK_TREE", "GIT_IMPLICIT_WORK_TREE", "GIT_GRAFT_FILE",
                  "GIT_INDEX_FILE", "GIT_NO_REPLACE_OBJECTS", "GIT_REPLACE_REF_BASE", "GIT_PREFIX",
                  "GIT_SHALLOW_FILE", "GIT_COMMON_DIR")
_clean_env: dict[str, str] | None = None


def _no_repo_env() -> dict[str, str]:
    """os.environ without the variables of LOCAL_ENV_VARS, nor any more that this git lists."""
    global _clean_env
    if _clean_env is None:
        env = {k: v for k, v in os.environ.items() if k not in LOCAL_ENV_VARS}
        try:
            r = subprocess.run(["git", "rev-parse", "--local-env-vars"], env=env, stdin=subprocess.DEVNULL,
                               capture_output=True, text=True, encoding="utf-8", errors="replace",
                               timeout=GIT_TIMEOUT)
            listed = set(r.stdout.split()) if r.returncode == 0 else set()
        except (OSError, subprocess.TimeoutExpired):
            listed = set()
        _clean_env = {k: v for k, v in env.items() if k not in listed}
    return _clean_env


def _git(*args: str, own_repo: bool = False) -> subprocess.CompletedProcess:
    """Run git. Only a call on DIR itself (`own_repo`) keeps the variables of the caller's repo, so a hook reads the
    index being committed; every other call (the clones, the files they hold) runs without them."""
    env = dict(os.environ if own_repo else _no_repo_env(), GIT_TERMINAL_PROMPT="0")
    return subprocess.run(["git", *args], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                          encoding="utf-8", errors="replace", timeout=GIT_TIMEOUT)


def _git_error(stderr: str) -> str:
    """The line of git's output that says what failed; a warning (such as a file:// server that ignores the blob
    filter) is never the reason."""
    lines = [ln.strip() for ln in stderr.splitlines() if ln.strip()]
    for ln in lines:
        if ln.startswith(("fatal:", "error:")):
            return ln
    real = [ln for ln in lines if not ln.startswith(("warning:", "hint:"))]
    return (real or lines or ["git failed"])[-1]


class Tree:
    """The repos of the tree, each fetched once per run as a shallow, sparse clone (standards/ and the root files)
    under `workdir`. `local_repo` is served from `local`, the working tree being checked, and never fetched."""

    def __init__(self, github: str, workdir: Path, local: Path, local_repo: str):
        self.github = github if github.endswith("/") else github + "/"
        self.workdir = Path(workdir)
        self.local = Path(local)
        self.local_repo = local_repo
        self._cache: dict[tuple[str, str], Path] = {}
        self.walks: dict[str, _Walk] = {}

    def fetch(self, repo: str, ref: str = "main") -> Path:
        if repo == self.local_repo and ref == "main":
            return self.local
        key = (repo, ref)
        if key not in self._cache:
            dest = self.workdir / f"{len(self._cache)}-{repo.replace('/', '-')}"
            self._clone(repo, ref, str(dest))
            self._cache[key] = dest
        return self._cache[key]

    def _clone(self, repo: str, ref: str, dest: str) -> None:
        url = self.github + repo
        if SHA.match(ref):
            steps = [["init", "-q", dest], ["-C", dest, "remote", "add", "origin", url],
                     ["-C", dest, "sparse-checkout", "set", "standards"],
                     ["-C", dest, "fetch", "-q", "--depth", "1", "--filter=blob:none", "origin", ref],
                     ["-C", dest, "checkout", "-q", "--detach", "FETCH_HEAD"]]
        else:
            steps = [["clone", "-q", "--depth", "1", "--filter=blob:none", "--sparse", "--branch", ref, url, dest],
                     ["-C", dest, "sparse-checkout", "set", "standards"]]
        for step in steps:
            try:
                r = _git(*step)
            except (OSError, subprocess.TimeoutExpired) as e:
                raise FetchError(repo, ref, f"git {step[2] if step[0] == '-C' else step[0]}: {e}") from None
            if r.returncode != 0:
                raise FetchError(repo, ref, _git_error(r.stderr))


@dataclass
class _Walk:
    parent: dict[str, str]  # repo -> the umbrella that lists it
    umbrellas: set[str]  # the root and every child of kind umbrella


def _read(path: Path, where: str, label: str) -> tuple[str | None, Problem | None]:
    try:
        return path.read_text(encoding="utf-8"), None
    except FileNotFoundError:
        return None, Problem(where, f"{label}: missing")
    except (UnicodeDecodeError, OSError) as e:
        return None, Problem(where, f"{label}: cannot read: {_reason(e)}")


def _umbrella(folder: Path, repo: str) -> dict:
    """The umbrella.yaml of a repo, its children checked to be a mapping of path to an entry of kind umbrella or
    leaf."""
    text, problem = _read(folder / "umbrella.yaml", repo, "umbrella.yaml")
    if problem:
        raise ChainError(problem.where, problem.message)
    try:
        data = yaml.safe_load(text)
    except yaml.YAMLError as e:
        first = str(e).strip().splitlines()[0] if str(e).strip() else type(e).__name__
        raise ChainError(repo, f"umbrella.yaml: does not parse: {first}") from None
    if not isinstance(data, dict):
        raise ChainError(repo, "umbrella.yaml: is not a mapping")
    children = data.get("children") or {}
    if not isinstance(children, dict) or not all(isinstance(e, dict) for e in children.values()):
        raise ChainError(repo, "umbrella.yaml: children is not a mapping of path to entry")
    for path in children:
        if not isinstance(path, str):
            raise ChainError(repo, f"umbrella.yaml: children has a path that is not a string: {path!r}")
    for path, entry in children.items():
        if entry.get("kind") not in ("umbrella", "leaf"):
            raise ChainError(repo, f"umbrella.yaml: {path}: kind is {entry.get('kind')!r}, not umbrella or leaf")
    data["children"] = children
    return data


def _gitmodules(folder: Path, repo: str) -> dict[str, str]:
    """path -> url, from a repo's .gitmodules."""
    path = folder / ".gitmodules"
    if not path.is_file():
        return {}
    try:
        r = _git("config", "--file", str(path), "--null", "--get-regexp", r"^submodule\..*\.(path|url)$")
    except (OSError, subprocess.TimeoutExpired) as e:
        raise ChainError(repo, f".gitmodules: cannot read: {e}") from None
    if r.returncode not in (0, 1):
        raise ChainError(repo, f".gitmodules: does not parse: {_git_error(r.stderr)}")
    by_name: dict[str, dict[str, str]] = {}
    for item in r.stdout.split("\0"):
        key, _, value = item.partition("\n")
        if not key:
            continue
        name, _, field = key[len("submodule."):].rpartition(".")
        by_name.setdefault(name, {})[field] = value
    return {m["path"]: m["url"] for m in by_name.values() if "path" in m and "url" in m}


def _in_standards(path: str) -> bool:
    """A submodule under standards/ belongs to the standards (design §9.5), not to the tree."""
    return path == "standards" or path.startswith("standards/")


def _walk(tree: Tree, root: str) -> _Walk:
    """The tree from `root`. Every submodule in an umbrella's .gitmodules is below it, except one under standards/;
    a child is an umbrella, and is walked into, only when its parent's umbrella.yaml lists it kind: umbrella."""
    if root in tree.walks:
        return tree.walks[root]
    folder = tree.fetch(root)
    data = _umbrella(folder, root)
    if data.get("root") is not True:
        raise ChainError(root, "umbrella.yaml has no root: true")
    walk = _Walk({}, {root})
    queue = [(root, folder, data)]
    while queue:
        umbrella, folder, data = queue.pop(0)
        urls = {p: u for p, u in _gitmodules(folder, umbrella).items() if not _in_standards(p)}
        listed = data["children"]
        for path in sorted(listed):
            if path not in urls:
                raise ChainError(umbrella, f"umbrella.yaml lists {path}, but .gitmodules has no url for it")
        for path in sorted(urls):
            child = owner_name(urls[path])
            if child is None:
                raise ChainError(umbrella, f".gitmodules: the url of {path} is not a GitHub URL: {urls[path]}")
            if child == root or child in walk.parent:
                raise ChainError(umbrella, f"{path} ({child}) is listed twice; also by {walk.parent.get(child, root)}")
            walk.parent[child] = umbrella
            entry = listed.get(path)
            if entry is None or entry["kind"] != "umbrella":
                continue
            walk.umbrellas.add(child)
            if entry.get("visibility") == "private" and child != tree.local_repo:
                continue  # its children are not ours to read
            child_folder = tree.fetch(child)
            queue.append((child, child_folder, _umbrella(child_folder, child)))
    tree.walks[root] = walk
    return walk


def derive_chain(tree: Tree, root: str, repo: str) -> tuple[list[str], dict[str, set[str]]]:
    """The chain of `repo` (owner/name), root first: the umbrellas from the root to the one whose .gitmodules holds
    it, and the repo itself when it is an umbrella; [root] for a repo in no umbrella. Also `below`: for each umbrella's
    bare name, the bare names of every submodule repo under it, at any depth."""
    walk = _walk(tree, root)
    chain = [repo] if repo in walk.umbrellas else []
    up = walk.parent.get(repo)
    while up is not None:
        chain.append(up)
        up = walk.parent.get(up)
    if not chain:
        chain = [root]
    below: dict[str, set[str]] = {_bare(u): set() for u in walk.umbrellas}
    for child in walk.parent:
        up = walk.parent.get(child)
        while up is not None:
            below[_bare(up)].add(_bare(child))
            up = walk.parent.get(up)
    return chain[::-1], below


def declared_chain(agents_md: str, self_repo: str) -> list[str]:
    """The chain an AGENTS.md declares in its ## Standards ordered list, each link as owner/name. A link is exactly
    standards/README.md (`self_repo`) or https://github.com/OWNER/REPO/blob/main/standards/README.md."""
    lines = agents_md.splitlines()
    start = next((i for i, ln in enumerate(lines) if ln.rstrip() == "## Standards"), None)
    chain: list[str] = []
    for line in lines[start + 1:] if start is not None else []:
        if re.match(r"^#{1,2}\s", line):
            break
        item = LIST_ITEM.match(line)
        if not item:
            continue
        link = LINK.match(item["body"].strip())
        if not link:
            raise ChainError(self_repo, f"AGENTS.md: a ## Standards item is not [Name](link): {line.strip()!r}")
        if link["link"] == LOCAL_LINK:
            chain.append(self_repo)
            continue
        m = CHAIN_LINK.match(link["link"])
        if not m or m["name"].endswith(".git"):
            raise ChainError(self_repo, f"AGENTS.md chain link {link['link']} is not {CHAIN_LINK_FORM}")
        chain.append(f"{m['owner']}/{m['name']}")
    if not chain:
        raise ChainError(self_repo, "AGENTS.md has no ## Standards chain")
    return chain


def _compare_chains(where: str, agents: Path, repo: str, expected: list[str], hint: str = "") -> list[Problem]:
    text, problem = _read(agents, where, "AGENTS.md")
    if problem:
        return [problem]
    try:
        declared = declared_chain(text, repo)
    except ChainError as e:
        return [Problem(where, e.message)]
    if declared != expected:
        return [Problem(where, f"AGENTS.md chain is [{', '.join(declared)}], expected [{', '.join(expected)}]{hint}")]
    return []


def _pin(folder: Path, path: str) -> tuple[str | None, str]:
    """The commit a submodule path is pinned to in the index of `folder`, or None and why."""
    try:
        r = _git("-C", str(folder), "ls-files", "-s", "--", path, own_repo=True)
    except (OSError, subprocess.TimeoutExpired) as e:
        return None, f"git ls-files: {e}"
    if r.returncode != 0:
        return None, _git_error(r.stderr)
    for line in r.stdout.splitlines():
        info, _, name = line.partition("\t")
        fields = info.split()
        if name == path and len(fields) == 3 and fields[0] == "160000":
            return fields[1], ""
    return None, "no pinned commit: it is not a submodule in the index"


def _check_children(tree: Tree, root: str, folder: Path, repo: str, levels: list[Level], below: dict[str, set[str]],
                    today: date, known: set[Problem]) -> list[Problem]:
    """Each child of the umbrella in `folder`, at its pinned commit: its AGENTS.md chain; and for a child of kind
    umbrella, the three checks over `levels` (this umbrella's chain, its own level from the working tree) with the
    child's standards at its pin below them, so a change here is checked against the child before it merges (design
    §9.5). A problem already in `known` (this umbrella's own) is not repeated."""
    try:
        children = _umbrella(folder, repo)["children"]
        urls = _gitmodules(folder, repo)
    except ChainError as e:
        return [Problem(e.where, e.message)]
    problems: list[Problem] = []
    for path, entry in sorted(children.items()):
        if entry.get("visibility") == "private":
            problems.append(Problem(path, "skipped: private", warning=True))
            continue
        child = owner_name(urls.get(path, ""))
        if child is None:
            problems.append(Problem(path, ".gitmodules has no GitHub url for it"))
            continue
        sha, why = _pin(folder, path)
        if sha is None:
            problems.append(Problem(path, why))
            continue
        try:
            expected, _ = derive_chain(tree, root, child)
        except ChainError as e:
            problems.append(Problem(e.where, e.message))
            continue
        where = f"{path} ({child} at {sha[:12]})"
        pinned = tree.fetch(child, sha)
        problems += _compare_chains(where, pinned / "AGENTS.md", child, expected)
        if entry["kind"] != "umbrella":
            continue
        chain = [*levels, Level(_bare(child), pinned / "standards")]
        rules, found = check_rules(chain)
        found += check_data(chain)
        found += check_exceptions(chain, rules, _bare(child), below, today)
        problems += [Problem(f"{where}: {p.where}", p.message, p.warning) for p in found if p not in known]
    return problems


def _check(tree: Tree, root: str, repo: str, folder: Path, today: date) -> list[Problem]:
    try:
        expected, below = derive_chain(tree, root, repo)
    except ChainError as e:
        return [Problem(e.where, e.message)]
    walk = tree.walks[root]
    # a repo the tree does not hold is often a fork, or a clone whose origin was renamed: say how to name it
    hint = "" if repo == root or repo in walk.parent else \
        f" (checked as {repo}; pass --repo OWNER/NAME if this is a fork or a renamed remote)"
    problems = _compare_chains(repo, folder / "AGENTS.md", repo, expected, hint)
    levels = [Level(_bare(r), tree.fetch(r) / "standards") for r in expected]
    rules, found = check_rules(levels)
    problems += found
    problems += check_data(levels)
    problems += check_exceptions(levels, rules, _bare(repo), below, today)
    if (folder / "umbrella.yaml").is_file():
        problems += _check_children(tree, root, folder, repo, levels, below, today, set(problems))
    return problems


def _identity(given: str | None, folder: Path, base: str) -> tuple[str | None, str]:
    """The repo being checked: --repo, else $GITHUB_REPOSITORY, else the origin URL of DIR; or None and why."""
    for value, what in ((given, "--repo"), (os.environ.get("GITHUB_REPOSITORY") or None, "$GITHUB_REPOSITORY")):
        if value is not None:
            repo = _repo_arg(value, base)
            return (repo, "") if repo else (None, f"{what} {value} is not OWNER/NAME or a GitHub URL")
    try:
        r = _git("-C", str(folder), "remote", "get-url", "origin", own_repo=True)
    except (OSError, subprocess.TimeoutExpired):
        r = None
    repo = owner_name(r.stdout, base) if r is not None and r.returncode == 0 else None
    return (repo, "") if repo else (None, f"cannot tell which repo {folder} is: pass --repo OWNER/NAME")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="check-standards",
                                     description="Check that a repo obeys the standards of its chain.")
    parser.add_argument("--root", required=True, metavar="OWNER/NAME", help="the root umbrella of the tree")
    parser.add_argument("--repo", metavar="OWNER/NAME",
                        help="the repo in DIR (default: $GITHUB_REPOSITORY, else DIR's origin URL)")
    parser.add_argument("--github", default="https://github.com/", metavar="URL",
                        help="the prefix to fetch OWNER/NAME from (default: https://github.com/)")
    parser.add_argument("--today", metavar="YYYY-MM-DD", help="the day to check expiry on (default: today)")
    parser.add_argument("dir", nargs="?", default=".", metavar="DIR", help="the repo's working tree (default: .)")
    try:
        args = parser.parse_args(argv)
    except SystemExit as e:
        return e.code if isinstance(e.code, int) else 2

    def usage(message: str) -> int:
        print(f"check-standards: {message}")
        return 2

    base = args.github if args.github.endswith("/") else args.github + "/"
    folder = Path(args.dir)
    if not folder.is_dir():
        return usage(f"{args.dir} is not a folder")
    try:
        today = date.fromisoformat(args.today) if args.today else date.today()
    except ValueError:
        return usage(f"--today {args.today} is not YYYY-MM-DD")
    root = _repo_arg(args.root, base)
    if root is None:
        return usage(f"--root {args.root} is not OWNER/NAME or a GitHub URL")
    repo, why = _identity(args.repo, folder, base)
    if repo is None:
        return usage(why)
    try:
        with tempfile.TemporaryDirectory(prefix="check-standards-") as workdir:
            problems = _check(Tree(base, Path(workdir), folder, repo), root, repo, folder, today)
    except FetchError as e:
        return usage(str(e))
    for p in problems:
        print(p)
    errors = sum(not p.warning for p in problems)
    if errors:
        print(f"check-standards: {errors} problem{'' if errors == 1 else 's'}")
        return 1
    print(f"check-standards: ok ({len(problems)} warning{'' if len(problems) == 1 else 's'})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
