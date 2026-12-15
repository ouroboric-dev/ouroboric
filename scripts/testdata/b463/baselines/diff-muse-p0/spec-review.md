
> build · muse-ember-1.1-free
Dispatching the spec reviewer as instructed.
✓ Review design-md spec compliance General Agent
> build · muse-ember-1.1-free
Dispatched one general subagent to perform the spec review. Awaiting its report.
waiting for 1 background job
> build · muse-ember-1.1-free
Evidence: `SHARD=dm bash scripts/tests/brand.test.sh` at HEAD — all design-md checks `ok`, “end of suite: every check ran”. The findings below are therefore gaps the passing suite does not catch.

- **spec-1 — blocker — `scripts/brand/designmd.py:44-99`** — The gate decision requires every formatted number to be finite-number-validated first, but `validate()` checks only missing/null and `num()` formats anything: `Infinity` becomes `inf`, a string weight/radius/size is written verbatim, and `space: [null]` writes `None`. Such tokens exit 0 with a dishonest document instead of exit 2 with one named line per finding and nothing written. Fix: in `validate()`, refuse any size/leading/weight/radius/space value that is not a non-bool finite `int`/`float`, one named line per bad value, and add a refusal check for it.

- **spec-2 — major — `scripts/tests/brand.test.sh:756-775`** — Null/missing `fallback` is a named refusal (code loops it at `designmd.py:64`), but only a null `family` and a missing chosen `weight` are tested; removing `"fallback"` from that tuple passes the whole dm suite. Fix: add a check that nulls/deletes one role’s `fallback` and asserts exit 2, the named line, and nothing written.

- **spec-3 — major — `scripts/tests/brand.test.sh:816-825`** — Scale-step refusals are tested only for `sizes.h2`; no test deletes/nulls a `lineHeight` step (required at `designmd.py:73-75` for typography `leading`), so removing the `LEADINGS` loop passes the suite. Fix: add a check deleting e.g. `type.scale.lineHeight.body` asserting the named refusal and nothing written.

- **spec-4 — major — `scripts/tests/brand.test.sh:708-716`, `scripts/brand/designmd.py:166-169`** — “Layout holds the spacing steps only” is untested: the writer test asserts only the `##` heading list and Named Rules emptiness, never the lines under `## Layout`, so extra Layout content (e.g. breakpoints) would pass. Fix: assert the Layout section lines are exactly one `- <step>px` per `space` value.

- **spec-5 — major — `scripts/tests/brand.test.sh:628-707`, `scripts/brand/designmd.py:102-103`** — Escaping is unproven: every fixture scalar (README name/description, families, colours) is plain ASCII, so naive `"`-wrapping instead of the required `json.dumps` quoting (and no description escaping) would pass the suite. Fix: add a fixture with quotes/backslashes in title, description and a family, asserting the parsed front-matter values round-trip equal.

- **spec-6 — major — `scripts/tests/brand.test.sh:615-619,684-685`, `scripts/brand/designmd.py:31-41`** — “First non-empty prose line” selection is tested only for title-plus-blank and a scaffold whose first candidate is already prose; a README whose first non-empty lines are a heading/list/quote/table/fence before prose (or only such lines, which must be refused) has no test, and returning the first non-empty line would pass. Fix: add both README fixtures, asserting the prose line is chosen / refusal with `README.md: no description line under the title`.

