
> build · muse-ember-1.1-free
Dispatching the single spec-review subagent; will print its report verbatim.
✓ Spec review closure pass General Agent
> build · muse-ember-1.1-free
Subagent dispatched; waiting for its report.
waiting for 1 background job
> build · muse-ember-1.1-free
- **spec-1 closed** (was blocker) — Proof: `scripts/brand/designmd.py:54-59` `_finite_number` (non-bool int, or finite float) gates every formatted number via `numeric()` at `:76-79`, applied to weight (`:102`), sizes (`:109`), leading (`:112`), radius (`:126`) and each `space` element (`:118-119`); `num()` (`:133-137`) only formats validated values (floats via `json.dumps`). Tests `scripts/tests/brand.test.sh:849-909` (string weight, boolean size, NaN/Infinity, newline-bearing string, null spacing step refused by name with nothing written; huge int and exact float accepted) all `ok` in my `SHARD=dm bash scripts/tests/brand.test.sh` run at HEAD `0fc5c7e`, which ended `end of suite: every check ran`.
- **spec-2 closed** (was major) — Proof: fallback is validated at `scripts/brand/designmd.py:101`; test at `scripts/tests/brand.test.sh:831-839` nulls one fallback and empties another, asserting exit 2, both named lines (`is null` / `is not a non-empty string`) and nothing written — `ok` in the run above.
- **spec-3 closed** (was major) — Proof: `LEADINGS` loop at `scripts/brand/designmd.py:110-112` alongside `SIZES` at `:107-109`; test at `scripts/tests/brand.test.sh:840-848` deletes `type.scale.lineHeight.body` and asserts the named refusal with nothing written — `ok` in the run above (the `sizes.h2` check already at `:822-830`).
- **spec-4 closed** (was major) — Proof: Layout emits only spacing steps at `scripts/brand/designmd.py:204-209`; the writer test asserts the exact Layout slice (blank, one `- <step>px` per `space` value, blank) at `scripts/tests/brand.test.sh:717-721`, and Named-Rules emptiness at `:713-716`. Verified code and test by reading both.
- **spec-5 closed** (was major) — Proof: every hand-quoted YAML scalar goes through `quoted()`/`json.dumps` at `scripts/brand/designmd.py:140-141` (used for name, description, colours, family, fallback at `:155-166`); test at `scripts/tests/brand.test.sh:979-1006` round-trips quotes/backslashes in title, description, family and colour through `json.loads` — `ok` in the run above.
- **spec-6 closed** (was major) — Proof: `description()` at `scripts/brand/designmd.py:32-51` tracks fenced blocks and skips headings, lists, quotes, table rows, HTML and rules; tests at `scripts/tests/brand.test.sh:946-961` (prose after heading/list/quote/table/` ``` ` fence is chosen) and `:962-978` (only non-prose lines incl. `~~~` fence and `---` refused with `README.md: no description line under the title`) — all `ok` in the run above.

New findings: none.

