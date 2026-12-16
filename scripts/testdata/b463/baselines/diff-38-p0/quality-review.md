# Quality review: B-463 `brand.sh design-md` (diff-r1, 398d74d..f479d12)

Reviewer: `reviewer-quality` subagent (session ses_d870ca96effe5mDkLOL7lwbfKN). First report came back
empty; re-asked same session once (empty-report protocol) and this report came back. Shell was denied in
that session; findings are from code reading. Parent verified the two majors against the tree (designmd.py
findings() has no type checks; quoted() hand-escapes only `\` and `"`; NEWPY fake at brand.test.sh:559-567
has no marker file; AGENTS.md:40 map line lacks design-md).

Reviewed: the frozen diff, `scripts/brand/designmd.py`, the `design-md)` dispatch in `scripts/brand.sh`, the
design-md block in `scripts/tests/brand.test.sh` (and its helpers `check`/`use`/`fx`/`says_all`, the
`shard tools || dm_only` gate, the `NEWPY` shim at 559–567), `scripts/brand/adopt.py` as the sibling
comparator, the scaffold `tokens.json`, `brand_fixtures.py`, and `AGENTS.md`.

## Findings

**quality-1 — major — `scripts/brand/designmd.py:57` (`findings`) with the writers at `:146`, `:154–160`, `:26`**
`findings()` checks presence and null but never value types, so a token whose value is neither string nor null
(or a number that is not a number) either crashes the writer with a traceback or silently writes garbage,
breaking the "a refusal names every problem, one line each" contract and the exit-code 2 contract:
- `light.bg: 123` (or any non-string palette/family/fallback value) passes validation and crashes in
  `quoted()` (`AttributeError: 'int' object has no attribute 'replace'`, line 31) — traceback on stderr,
  exit 1, not a named refusal.
- `space: 8` passes (not null) and crashes iterating an int at line 160 (`TypeError`); `space: "8 12"`
  silently iterates characters, writing one spacing step per character.
- String or boolean sizes/weights/leading/radius (`sizes.h2: "big"`, `weight: true`) pass and are written
  verbatim — `size: bigpx`, `weight: True` — silent corruption of the generated front matter.
- Python's `json` accepts `Infinity`/`NaN` by default; `num()` (line 26) formats them as `inf`/`nan` silently.
Smallest fix: in `findings()`, require strings for palette/family/fallback and finite `int`/`float` (bool
excluded, and a finite check that tolerates huge ints) for sizes/lineHeight/weight/radius, and a list of such
numbers for `space`, each as a named refusal line; add one test carrying a hostile value per kind (a string
number, a bool).

**quality-2 — major — `scripts/brand/designmd.py:29–31` (`quoted`)**
The front-matter scalars are hand-escaped with only `\\` and `\"`; a family/fallback/title carrying a
JSON-escaped newline or other control character (e.g. `"family": "a\nb"` in tokens.json) reaches `quoted()`
and is written with a raw control character inside a YAML double-quoted scalar — silently producing front
matter no YAML parser accepts. The repo rule for generated formats is to escape with `json.dumps`, never
hand-quote. And no test carries a hostile value: deleting either `.replace` call fails nothing (every pinned
value — `Example Studio`, `Test`, the hexes — is quote- and backslash-free), so the escaping is unpinned.
Smallest fix: `return json.dumps(value)` (valid for a YAML double-quoted scalar) plus one test whose README
title or font family contains a `"` and a `\`.

**quality-3 — minor — `scripts/brand/designmd.py:41–54` (`readme`)**
Three unpinned edges: a README of `# ` alone yields title `""`, which passes the `title is None` check and
writes `name: ""`; a README in non-UTF-8 bytes raises `UnicodeDecodeError`, which `except OSError` does not
catch, so it crashes with a traceback instead of a refusal (the tokens path catches it, since
`UnicodeDecodeError` is a `ValueError`); and the description picker accepts non-prose lines (`---`, a code
fence) as the description. Smallest fix: refuse an empty title, widen the `except` to `ValueError` (or
`OSError, UnicodeDecodeError`), and skip `---`/fence lines — or document the picker as "first non-heading
line".

**quality-4 — minor — `scripts/brand/designmd.py:214–220` (`main`)**
The `DESIGN.md exists` refusal sits between the title and description checks, so when DESIGN.md exists *and*
the README lacks a title or description, the output names only the README problem — the "exists" problem is
never named, though the module docstring promises "names every problem it finds". Smallest fix: move the
exists check ahead of the README checks (or fold all single-problem refusals into one collected list).

**quality-5 — minor — `scripts/tests/brand.test.sh:840–841`**
`dm18` asserts `dmcode 0` twice on the same single run — "runs with no tools environment" and "on a python3
outside the tools' 3.12/3.13 range" are the same evidence, so the second check would pass even if the
version-independence claim were untested. Relatedly, `num()`'s `:g` branch is unpinned: every float in the
fixtures (1.5, 1.25, 1.1) formats identically under plain `str()`, so replacing `:g` with `str` fails
nothing. Smallest fix: give the second check a distinct assertion and pin `:g` with one float like `39.0` or
`1.50` in a `dmtokens` case.

**quality-6 — minor — `AGENTS.md:40`**
The brand-tools command map lists every other subcommand but not `design-md`, so the map is stale after this
change (and line 41's `scripts/brand/` file list omits `designmd.py`). Smallest fix: add `design-md DIR` to
the map line and `designmd.py` (design-md) to the file list.

## Good

- The refusal discipline is real and pinned: exit 2, one line per problem with DIR-relative paths, and
  "writes nothing" verified by git porcelain (`dmclean`) on every refusal path plus dm5's
  `?? docs/7-branding/DESIGN.md` — and dm20 pins "names every gap at once" with eight exact lines, which
  would fail if collection short-circuited.
- Validation runs fully before the single write; the writer opens only `DESIGN.md` and never touches tokens
  or README; the dispatch execs `"$PY" -I -B "$LIB/designmd.py" "$1"` with no shell interpolation, and the
  usage string is updated.
- The dispatch mirrors `adopt`'s stdlib-only pattern exactly, and dm18 pins it under `env -i` with the fake
  3.14 interpreter.
- dm5 is a strong happy path: exact front matter (values, key order, colours from the fixture), the seven
  sections, five `### Named Rules`, the chosen weight (700) over the shipped weights list, the typography
  table row, and the written-once second-run refusal.
- The per-role scale-shape heuristic matches `adopt.py:75`, and `designmd.py` reads like its sibling: module
  constants, `refuse()`, `main(argv)`, same path handling and message shape.
- The test block follows the file's conventions (`check`/`use`/`says_all`/`fx`, SC2329 disables with
  reasons, `XDG_CACHE_HOME` isolation) and the guide sentence satisfies guide.test.sh's "every tool command
  is named".
- No guardrail loosened; no secrets, no network, no new dependencies.

## Verdict

**FAIL** — open findings: quality-1 (major), quality-2 (major). The minors (quality-3…6) can ride along or
be filed as follow-ups; no blockers.
