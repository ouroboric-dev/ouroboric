Verification complete. The findings stand; no other issues surfaced. Final report:

---

## Quality review — HEAD 254e7d3, base 398d74d

**Evidence note:** `/tmp/opencode/qwen-loop-runs/20261215-2101-drive/precheck.log` is stamped `HEAD 398d74d…` (the base, not the reviewed HEAD) and shows `fast-check exit=0` for `SHARD=dm bash scripts/tests/brand.test.sh` plus `guide-check exit=0`, with all named `design-md` tests FOUND except one ("refuses valid tokens for now, naming the missing writer" — a pre-writer placeholder, superseded). The shell was denied in this session, so I could not re-run the check at 254e7d3; the log is cited as-is with this caveat.

### quality-1 — major — `scripts/brand/designmd.py:79-82` (validate) vs `:119,139` (write)

`validate()` checks `space` only for presence and non-null, but `write()` iterates it (`for value in tokens["space"]`) and also indexes `scale['sizes']`, `radius`, `elevation` values into output without type checks. Two wrong cases:

- `space: "16"` (a JSON string, or any non-list truthy) passes validation, then iterates **per character**, silently writing bogus spacing steps `- "1"`, `- "6"` in both the front matter and the Layout section — the module docstring promises it "refuses loudly instead of writing a dishonest or half-valid document."
- `space: 16` (a number) raises an unhandled `TypeError: 'int' object is not iterable` — a raw traceback instead of the promised `path: what is wrong` refusal with exit 2. Same class for a dict `weight` or dict size value: written as a Python repr into the document.

No test carries a hostile value here: every `dmgap` test uses `None` or `pop` on the valid fixture, so none of these paths is exercised. Smallest fix: in `validate()`, require `tokens["space"]` to be a list (of numbers) and each scale/radius value an int/float; add one test with `t["space"] = "16"` (and/or `16`) expecting a named finding, exit 2, nothing written.

### quality-2 — minor — `scripts/brand/designmd.py:126-135` (body tables)

The front matter correctly uses `json.dumps` quoting via `q()`, but the markdown body interpolates raw token values into table cells and list items (`| {rec['family']} | {rec['fallback']} | … px |`, `` | `{tokens['light'][key]}` | ``, `- {value} px`). A value containing `|` or a backtick (a hand-edited family or color in `tokens.json`) breaks the generated table silently. Values are tool-generated in practice (curated faces, hex palettes), hence minor. Smallest fix: strip `|` and backticks (or replace with spaces) when interpolating into body cells, with a test carrying such a value.

### Checked, no finding

- `brand.sh` dispatch (`design-md DIR`, arity check, usage line) matches the `adopt` pattern and the test pins it; the guide names `brand.sh design-md` (guide.test passes in precheck.log, and "every brand.sh command of the tools is named in the guide" is FOUND).
- `SCALE_FOR` in `designmd.py:21` matches `design.py:17` and `board.py` uses `design.SCALE_FOR`; the duplication is deliberate (designmd is stdlib-only, cannot import `design.py`) and the comment says so.
- Refusal ordering, "nothing written" guarantee (`git status --porcelain` checks per refusal class), write-once refusal, and the empty-`XDG_CACHE_HOME` no-setup test are all covered by the new tests and are consistent with the captured precheck results.