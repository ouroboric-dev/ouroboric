
> build · muse-ember-1.1-free
Dispatching the quality review subagent with your exact prompt and packet.
✓ Quality review final tree General Agent
> build · muse-ember-1.1-free
Subagent dispatched; waiting for its report.
waiting for 1 background job
> build · muse-ember-1.1-free
## Closure verification

All checks below were verified directly against the current code and tests at HEAD, and the `dm` shard was run once:

`SHARD=dm bash scripts/tests/brand.test.sh` — completed to `end of suite: every check ran`, with the final `dmtokensunreadable` checks reporting `ok`.

- **quality-7 — closed.** `scripts/brand/designmd.py:144-145` `cell()` now escapes `|` and replaces both `\r` and `\n` with a space. It is applied to the colour cells (`:188`) and to family/fallback in the typography rows (`:199-200`). The `dmescape` test (`scripts/tests/brand.test.sh:988-1029`) carries `\r` (and `#`) in family, fallback, and both accents (`:992`), asserts the exact heading and accent rows (`:1024-1027`), and asserts `b"\r" not in` the written file (`:1028`). Removing the CR replacement would now fail.
- **quality-8 — closed.** The same `dmescape` fixture now actually contains pipe, newline, and CR in the heading family/fallback and both light/dark accents (`scripts/tests/brand.test.sh:992`), and the check claims and verifies that coverage (`:996-997`). It asserts exact front-matter round-trips via `json.loads` (`:1005-1016`) and exact escaped body-table rows (`:1019-1028`), replacing the previous substring-only assertion.
- **quality-9 — closed.** `text()` at `scripts/brand/designmd.py:85` now requires `value.strip()` to be non-empty, covering colours, family, fallback, and elevation through its callers (`:94-129`). The README title is likewise strip-checked after unquoting (`:259-263`). Tests cover whitespace-only `light.accent`, `dark.crit`, heading family, body fallback, and elevation card, each named with nothing written (`brand.test.sh:928-936`), plus `# "   "` (`:1040-1044`).
- **quality-10 — closed.** The tokens read at `scripts/brand/designmd.py:240-247` now mirrors the README read (`:253-256`): `UnicodeDecodeError` → “is not valid UTF-8”, `FileNotFoundError` → “missing; not a company folder”, other `OSError` → “is missing or unreadable”, `ValueError` → “is not valid JSON”, correctly ordered (`UnicodeDecodeError` before `ValueError`, `FileNotFoundError` before `OSError`). Tests `dmtokensutf8` and `dmtokensunreadable` (`brand.test.sh:1067-1080`) pin the named lines, absence of “not valid JSON”/traceback, and nothing written.

## Spot-checks (no regression)

- **quality-1 — still closed.** `_finite_number` (`designmd.py:54-59`) excludes `bool`, accepts any `int` without an `isfinite` overflow, and requires finite floats; `numeric()` applies it to weight, sizes, lineHeight, radius, and every `space` element (`:76-79`, `:102-126`). `num()` (`:133-137`) formats floats with `json.dumps` — no `:g` remains. The `dmnum*`/`dmhugeint`/`dmfloatnum` tests (`brand.test.sh:849-908`) remain present and passed in the run above.
- **quality-5 — still closed.** The document is built and UTF-8-encoded before opening (`designmd.py:274-277`, encode failure → named refusal), then opened `"xb"` with `FileExistsError` translated to the exists-refusal (`:278-282`). `dmsurrogate` (`brand.test.sh:1045-1053`) asserts the named refusal and that no `DESIGN.md` is left behind.

## New findings

None.

`quality: no findings`

