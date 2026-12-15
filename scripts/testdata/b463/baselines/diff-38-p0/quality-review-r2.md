# Quality review (closure pass, round 2): B-463 `brand.sh design-md` (diff-r2, 398d74d..3a6ee74)

Reviewer: `reviewer-quality` closure pass (session ses_d86f6115dffekOLcG2Cmdj6fKA), read-only. Shell denied in
that session; relied on the parent's captures (SHARD=dm exit 0 / 120 ok, SHARD=tools exit 0 / 286 ok,
guide.test.sh exit 0, shellcheck exit 0 — verify-*-r2.log in the run dir) as execution evidence.

## Prior findings

**quality-1 — CLOSED.** `findings()` now refuses every listed case, one line each: palette non-string
(designmd.py:84-85, "is not a string"); role `weight` non-number (:101-102), `family`/`fallback` non-string
(:103-104); `sizes` :120-121, `lineHeight` :131-132, `radius` :148-149 all via `is_number` :35-37 (bool
excluded, `math.isfinite` so `Infinity`/`NaN` are refused); `space` :137-138 ("space is not a list of
numbers"). Pinned by dm22 (brand.test.sh:888-905): five hostile values (123, 8, "big", True, "8 12"),
`says_all` with the five exact finding lines, exactly 5 lines, `dmclean`. One narrow residual (huge ints)
filed below as quality-7 (minor).

**quality-2 — CLOSED.** `quoted()` is `return json.dumps(value)` (designmd.py:30-32); no hand-rolled quoting
remains. Pinned by dm23 (brand.test.sh:907-914): family `A"B\` + newline + `C`, exit 0, and
`grep -qF -- '    family: "A\"B\\\nC"'` asserts the JSON-escaped scalar is written verbatim.

**quality-3 — STILL OPEN (narrow, minor).** All three code fixes are in: empty title refused (designmd.py:57-59),
non-UTF-8 refused via `except (OSError, UnicodeDecodeError)` :53 (no traceback), picker skips `---` and fence
lines :60-62. Three of the four required pins exist — dm24 empty title (brand.test.sh:918-924), `---`-only
prose (:925-931), non-UTF-8 with `lacks_text … "Traceback"` (:932-939); dm19 pins the heading skip
(:845-852) — but the **backtick-fence skip is unpinned**: no test carries a fenced line. Deleting
`not line.startswith("`")` (designmd.py:61) fails nothing, against the criterion "each pinned by a test".
Smallest fix: one dm24-style case whose prose under the title is a fenced block.

**quality-4 — CLOSED.** The `DESIGN.md exists` refusal is ahead of the README checks: designmd.py:237-238
before `readme()` at :239. Note, not a finding: the new order has no pinning test (dm4's folder has a valid
README, so one line prints under either order); the criterion asked for the code order only.

**quality-5 — CLOSED.** dm18's second check now has a distinct assertion:
`[ "$(head -n1 "$C/docs/7-branding/DESIGN.md")" = "---" ]` (brand.test.sh:841-842), replacing r1's duplicate
`dmcode 0`; still runs under `env -i PATH="$NEWPY"` with the fake 3.14 interpreter. The `:g` branch is pinned
by dm21 (:880-886): `sizes.h2 = 25.0` → exact line `    size: 25px`, which `str(25.0)` (`25.0px`) would fail.

**quality-6 — CLOSED.** AGENTS.md:40 names `design-md DIR` (after `adopt DIR`) and :41 lists `designmd.py`
(design-md) (after `adopt.py` (adopt)); diff-r2:11-12.

## Regression checks

(a) Plan-named checks kept exactly: brand.test.sh:840 `check "design-md runs with no tools environment"
dmcode 0` and :841-842 `check "and on a python3 outside the tools' 3.12/3.13 range, instead of refusing"` —
names verbatim; only the second assertion changed (the quality-5 fix).

(b) Spec contract intact: dm5 still asserts front-matter key order, the eleven light/dark colour hexes in
order, five roles with the chosen weight 700 over the shipped list, the seven `##` headings in order, five
`### Named Rules`; refusal style — `refuse()` one line per problem at exit 2 with DIR-relative paths
(designmd.py:40-44), pinned by dm20's eight exact lines + `dmclean`. All green in the parent's SHARD=dm run
(120 ok).

(c) Round-2 scope: r1→r2 adds only AGENTS.md to the file set; kickstart-guide.md and brand.sh are identical
across both diffs — untouched. designmd.py changes are exactly: `import math`, `is_number()`,
`quoted()`→`json.dumps`, `findings()` type checks, `readme()` hardening, `main()` reorder, and the write
path; brand.test.sh changes are dm18's second assertion plus dm21–dm24. All map to the six findings. **The
declared deviation is in the spirit, not scope drift:** r1 evaluated `document()` inside
`with open(DESIGN, "w")`, so a raise would leave a truncated/empty DESIGN.md; r2 builds the text first
(designmd.py:247-249), keeping the write all-or-nothing — two lines, no behaviour change on any tested path.

## New finding

**quality-7 — minor — `scripts/brand/designmd.py:37` (`is_number`)**
`math.isfinite(value)` raises `OverflowError` on an int too large for a float (≥ ~309 digits; `json.load`
yields such ints at full precision). A tokens.json carrying e.g. a 309-digit int in a size therefore crashes
with a traceback at exit 1 instead of a named refusal line — the same failure class quality-1 fixed, narrowed
to absurd inputs (nothing is written: `findings()` runs before the write). Unpinned: dm22 carries no huge int.
Smallest fix: catch `OverflowError` around `math.isfinite` in `is_number` (or short-circuit by
`bit_length`) and add one huge-int value to dm22.

## Verdict

**PASS** — no blocker or major open. quality-1, -2, -4, -5, -6 closed with proof; quality-3 remains open only
for the unpinned fence-skip clause (minor); quality-7 is a new minor residual. Both minors can ride along or
be filed as follow-ups.
