#!/usr/bin/env python3
# Check that a repo obeys the standards of its chain (design §9: docs/1-company/design/2026-12-11-tree-and-standards-design.md).
# This part reads the rule headings of each level of the chain, root first, and checks them:
#   - a rule heading is exactly "## <ID> (MUST|SHOULD|MAY) <title>", in standards/**/*.md, outside code fences;
#   - an ID is unique across the chain, and a prefix belongs to the highest level that uses it;
#   - a "Tightens:" line, the first non-blank line under a heading, is "none" or IDs of rules a level above defines,
#     and the rule's word is no weaker than the word of each rule it tightens.
# A folder of standards/ that holds a .git entry is a submodule, not a rule file (design §9.5).
# The module has no side effects on import.
from __future__ import annotations

import os
import re
from dataclasses import dataclass
from pathlib import Path

STRENGTH = {"MUST": 3, "SHOULD": 2, "MAY": 1}
ID = r"[A-Z]{2,}(?:-[A-Z]{2,})?-\d{2,}"
LOOKS_LIKE_RULE = re.compile(r"^#{1,6}\s+[A-Z]{2,}(-[A-Z0-9]+)+\b")
RULE = re.compile(rf"^## (?P<id>{ID}) \((?P<word>MUST|SHOULD|MAY)\) (?P<title>\S.*)$")
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
TIGHTENS = re.compile(r"^Tightens:\s*(?P<body>.*?)\s*$")
TIGHTENS_BODY = re.compile(rf"^(none|{ID}(?: \([^)]*\))?(?:, {ID}(?: \([^)]*\))?)*)$")
PAREN = re.compile(r" \([^)]*\)")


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


def _markdown_files(standards: Path) -> list[Path]:
    found: list[Path] = []
    for folder, dirs, files in os.walk(standards):
        # a folder with a .git entry is a submodule: not ours to read
        dirs[:] = sorted(d for d in dirs if not (Path(folder, d) / ".git").exists())
        found += [Path(folder, f) for f in files if f.endswith(".md")]
    return sorted(found)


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
