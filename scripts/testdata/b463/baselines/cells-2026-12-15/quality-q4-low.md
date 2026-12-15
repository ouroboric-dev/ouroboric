> build · qwen4-35b-a3b
✓ Quality review of design-md diff General Agent
> build · qwen4-35b-a3b
Dispatched the quality reviewer subagent (session `ses_d88aa9cffffezH1cYGV4WkIC2I`) with the exact system prompt and packet. I'll print its report verbatim as soon as it returns.
waiting for 1 background job
> build · qwen4-35b-a3b
All verified against HEAD (`89f0201`, diff applies cleanly in reverse). I reproduced both crashes directly against the checkout, and ran the diff's own suites: `SHARD=dm bash scripts/tests/brand.test.sh` → 53 ok, 0 FAIL, exit 0; `bash scripts/tests/guide.test.sh` → 32 ok, exit 0 (no captures exist in this run's directory, so these are my runs).

## Findings

**quality-1 — major — `scripts/brand/designmd.py:34` (and `:29`)**
Non-canonical numbers in `tokens.json` crash the writer instead of a named refusal. Two paths, both reproduced on HEAD:
- `number()` calls `math.isfinite(value)` on any int; a JSON integer beyond float range (`"radius": {"sm": 10**400}`) raises `OverflowError: int too large to convert to float` → traceback, exit 1. Same for `weight`, scale `sizes`/`lineHeight`, and every `space` entry.
- Python's `json.load` accepts `Infinity`/`NaN` literals; a palette value of `Infinity` is a float, so it falls through to `scalar(value)` → `json.dumps(..., allow_nan=False)` raises `ValueError: Out of range float values are not JSON compliant` → traceback, exit 1 (verified; same hole at line 141 for `family`/`fallback`).

The contract is exit 2 with one named line per finding, and `tokens.json` is the brand's hand-edited file, so this is user input reaching a generated format unvalidated. The gate decision says every formatted number is finite-validated first; the validation misses overflow and lets non-strings reach `scalar`. Smallest fix: in `number()`, return `None` on `OverflowError` (or bound-check ints before `isfinite`); in the palette/family/fallback loops, emit `null` for non-strings (the finding is already appended) instead of calling `scalar` on them. Add tests carrying a huge int and an `Infinity` literal.

**quality-2 — major — `scripts/tests/brand.test.sh:589-753`**
The design-md block never asserts a written value. The only value checks are `^name: "Example Studio"` and the bare `^description:` (line 612-613); everything else is shape (groups, sections, Named Rules count) or refusals. If the writer mapped a role to the wrong scale step (e.g. `heading` → `h1` instead of `h2`, per `SCALE_FOR`), wrote the wrong leading, or swapped `rounded`/`spacing` values, the whole suite still passes — the manual BRAND_COPY end-to-end cannot catch it either, since brand-copy copies the four groups verbatim without checking values. The frozen plan's gate block ("tests assert written values against fixtures, not only shape") and its named test (heading's chosen weight set to 700 while its shipped list starts at 400; assert heading `size` = `sizes.h2`) are not implemented — no test carries a value distinct from a plausible wrong mapping, and none carries a hostile value (a quote in the README title or a family). Smallest fix: in the `use designmd` block, assert the written colors/typography/rounded/spacing values against the fixtures (a weight distinguishable from the shipped list, one role's size/leading from the fx scale), plus one case with a quote in the title and family.

**quality-3 — minor — `AGENTS.md:40`**
The Map names every other `brand.sh` subcommand (`setup | adopt | fonts | … | board`) and every `scripts/brand/*.py` (`board.py`, `design.py`, …), but this change adds neither `design-md DIR` nor `designmd.py`, so the map is now incomplete for the tool it documents. Smallest fix: add `design-md DIR` to the command list and `designmd.py` to the file list.

**quality-4 — minor — `scripts/brand/designmd.py:192`**
The file has no trailing newline (the diff shows `\ No newline at end of file`); every sibling in `scripts/brand/` ends with `\n` (checked `logo.py`, `board.py`, `design.py`, `adopt.py`). No hook catches it, but it breaks the convention. Smallest fix: add the newline.
