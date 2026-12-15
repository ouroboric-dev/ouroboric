# Spec review (closure pass, fix round 1): B-463 `brand.sh design-md` (diff 398d74d..f479d12)

Reviewer: `reviewer-spec` subagent, closure pass (session ses_d87147e78ffe7vIx2WQPFSRFH9), read-only.
Shell access was denied in that session; it verified file state by reading the tree and comparing the two
frozen patches (`diff.patch` pre-fix, `diff-r1.patch` post-fix). Parent's round-1 captures: verify-dm-r1.log,
verify-tools-r1.log, verify-guide-r1.log, verify-shellcheck-r1.log — all exit 0.

## Prior findings

**spec-1 (major) — CLOSED.** The plan-named test exists verbatim: `scripts/tests/brand.test.sh:840`
`check "design-md runs with no tools environment" dmcode 0`, on the dm18 run
`env -i PATH="$NEWPY" HOME="$HOME" XDG_CACHE_HOME="$T/empty" "$BRAND" design-md "$C"` (brand.test.sh:839,
diff-r1.patch:528-529). It still covers the no-tools-environment behaviour (bare `env -i` environment plus
empty XDG cache; the code it exercises is `scripts/brand.sh:180-185` — no `need_env`, `PY=python3` fallback),
and the previous descriptive check is kept at :841 as the fix prompt required, so nothing was deleted. Without
the dispatch block the run would die on the usage line, so the check fails without the code.

**spec-2 (minor) — CLOSED.** After dm5's successful write, `scripts/tests/brand.test.sh:708-712`
(diff-r1.patch:397-401) re-runs `dmrun "$C"` and asserts `dmcode 2`, the exact exists line
`docs/7-branding/DESIGN.md: exists; it is written once, then edited by hand`, and "the refusal changes
nothing new" via the block's git-status equivalence (`?? docs/7-branding/DESIGN.md`) — the correct equivalent
of `dmclean` here, since DESIGN.md is untracked.

**spec-3 (minor) — CLOSED.** `scripts/brand/designmd.py:52-53` now takes the first non-empty line under the
title that is not a heading (`not line.lstrip().startswith("#")`); a README with a title but no prose line is
refused with the exact message `README.md: no description line under the title` at exit 2 (designmd.py:219-220,
`refuse` returns 2 at :74). Pinned by two named tests: dm17, title-only README (brand.test.sh:827-834) and dm19,
title + `## Section` heading (brand.test.sh:844-852), each asserting one line and nothing written. Scaffold
fixture behaviour unchanged: dm5's README carries prose and the front matter still asserts
`description: "Portraits that feel like you."` (brand.test.sh:686 area, diff-r1.patch:378), and the green
`verify-dm-r1.log` confirms it.

**spec-4 (minor) — CLOSED.** dm20 (`scripts/tests/brand.test.sh:854-877`, diff-r1.patch:543-566) sets eight
sibling gaps at once — null `family`, null `fallback`, null `weight`, null `sizes.display`, missing
`lineHeight.heading`, missing `space`, null `radius.md`, missing `elevation.card` — and asserts `dmcode 2`,
exactly 8 stderr lines, each finding line via `says_all` (:868-876), and nothing written. Deleting any of those
branches changes the line count and/or breaks `says_all`. Every branch class from the finding is covered; the
`lineHeight` loop is exercised through `heading` missing alongside the pre-existing `sizes.h2` missing (dm16,
:822-825).

## Scope and regression checks

- **Scope:** the fix round touched only `scripts/tests/brand.test.sh` and `scripts/brand/designmd.py`. Proof:
  the guide and `brand.sh` hunks in `diff.patch` and `diff-r1.patch` carry identical blob hashes
  (`87ee80e..25e9283` and `afe7c5f..22996c1`, diff.patch:2/15 vs diff-r1.patch:2/15), so neither file changed
  between 8258377 and f479d12; the only content deltas between the two patches are in the designmd.py and
  brand.test.sh hunks, matching `fix-round1-prompt.md`'s allowed file list. The working tree matches the
  diff-r1 post-image (checked by reading designmd.py:41-230 and brand.test.sh:690-877).
- **Contract regression: none.** `findings()` and `document()` are unchanged by the fix round — the designmd.py
  delta is confined to `readme()` (comment plus the heading-skip, 228→230 lines, diff.patch:36 vs
  diff-r1.patch:36). The front-matter key order, eleven colour keys, five roles with chosen `weight: 700`, seven
  `##` headings in order and five `### Named Rules` are still asserted (brand.test.sh:681-706) and passed in the
  parent's `verify-dm-r1.log` / `verify-tools-r1.log` (SHARD=tools, 265 ok), `verify-guide-r1.log`, and
  `verify-shellcheck-r1.log`, all exit 0.

## Findings

None. All four prior findings closed; no new findings.

**Verdict: PASS**
