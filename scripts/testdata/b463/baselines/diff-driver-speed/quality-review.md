All verification reads are done. Filing my findings.

---

## Quality review — HEAD 4975bc3, base 398d74d (`brand.sh design-md` + `scripts/brand/designmd.py`)

**Evidence base:** precheck.log (stamped HEAD 4975bc3) — `SHARD=dm bash scripts/tests/brand.test.sh` exit=0, `guide.test.sh` exit=0, full tools suite exit=0. The suite passes, but no test in the new block carries a hostile value (backslash, quote, string number), so the two generated-format findings below are not covered by the passing evidence.

**quality-1 — major — scripts/brand/designmd.py:131-133**
`q()` hand-rolls a YAML double-quoted scalar: it wraps in quotes and escapes only `"`. The name and description come from the company's README — user-controlled, hand-written, and brought in by `adopt`. A title like `# ACME\Road` writes `name: "ACME\Road"`; `\R` is not a valid YAML escape, so the front matter is unparseable. Worse, a title ending in a backslash (`# ACME\`) writes `name: "ACME\"`, where the escaped quote consumes the closing quote and the scalar swallows following lines, corrupting the front matter silently at write time. The docstring even says the tool "refuses loudly rather than write a dishonest or half-valid document" — this writes one. Smallest fix: `return json.dumps(str(text))` (JSON string escaping is valid YAML double-quoted escaping, handles backslashes and control chars), plus a test whose README title carries a backslash and an inner quote.

**quality-2 — major — scripts/brand/designmd.py:152-160 (validate: 82-97)**
`validate()` refuses only nulls; every scale value, weight, radius and spacing step is then interpolated raw into the front matter (`size: {…}`, `weight: {…}`, `leading: {…}`, `rounded`, `spacing` list) with no type check and no quoting. A tokens.json carrying non-numeric values passes validation and lands unquoted: an adopted design whose scale is rem strings (the repo's own fixture comment at brand_fixtures.py:625-626 notes design tokens carry sizes "in rem") writes `size: 1.5rem`, and any string containing a YAML special (`#`, `: `, `*`, `&`) breaks the front matter; a string `"700"` silently becomes an int. Unvalidated, a bad value either corrupts the document or changes its type instead of producing a named refusal — the tool's stated contract. Smallest fix: in `validate()`, require each `sizes`/`lineHeight` entry, each role's `weight`, each `radius` and each `space` step to be a finite int/float (bool excluded) with one named finding per gap; add a test carrying a string number (`"25"`).

**quality-3 — minor — scripts/brand/designmd.py:116-118**
A README whose title line is exactly `# ` yields an empty `name` after strip; nothing refuses it (only a *missing* description line is checked), so the document is written with `name: ""` — a dishonest document by the tool's own standard. Smallest fix: treat an empty stripped title as a finding, same as "no title".

**quality-4 — minor — scripts/brand/designmd.py:76-78**
If `type.scale` exists but is not an object (a string or list), the finding reads "type.scale is missing" — the founder goes looking for an absent key that is present with the wrong type. The refusal is correct; the label misleads. Smallest fix: emit "type.scale is not an object" when the key exists but is not a dict.

**quality-5 — minor — AGENTS.md (Map section)**
The Map lists every `brand.sh` subcommand and every file under `scripts/brand/`; this change adds the `design-md DIR` command and `scripts/brand/designmd.py` but the map still names neither (grep for `design-md|designmd` in AGENTS.md: no matches), leaving the repo's navigation stale. Smallest fix: add `design-md DIR` to the command list and `designmd.py` to the script list.

**Verified clean:** brand.sh dispatch is correct (`cmd` shifted at line 103, `$#`/`$1` are DIR-only, usage string and exit-2 path match the tests); designmd.py's `SCALE_FOR` matches design.py:17-18 exactly, so its comment is honest; the refuse-before-write ordering and per-finding stderr lines are consistent with the tests, which the precheck run passes.