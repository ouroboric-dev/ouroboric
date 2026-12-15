# B-463 spec review — `brand.sh design-md` (a4c38d9 T001, a5f10a8 T002, base 398d74d)

Reviewer: reviewer-spec (local Qwen), session ses_d85a7d416ffehpLBzihQPBp0h5, attempt 2 (attempt 1 returned empty).

Method: read the frozen plan + packet, `git diff 398d74d..a5f10a8` (stat + per-commit stat + full diff of brand.sh/guide), then `scripts/brand.sh`, `scripts/brand/designmd.py`, the design-md block of `scripts/tests/brand.test.sh` (586–836), the guide's Step 6h, fixtures (`brand_fixtures.py` GOOD/palette/role), template `tokens.json`/`README.md`, `design.py` SCALE_FOR, `playground.py` weight write, and the run-dir captures. No files changed; the dm shard was not re-run because HEAD captures exist.

## Per-criterion verdicts

### T001 (plan.md:10–15)

| Criterion | Verdict | Evidence |
|---|---|---|
| `design-md` with 0 or 2 args exits 2, stderr `brand.sh: usage: brand.sh design-md DIR` | PASS | `scripts/brand.sh:181` (`[ $# -eq 1 ] || die "usage: brand.sh design-md DIR"`) + die prefix `brand.sh:25`; gate block wins over the plan's bare-text wording — message matches the gate form exactly. Tested both arities: `scripts/tests/brand.test.sh:589–596` |
| Refusals (not a company; bad JSON / not object; README without `^# `; existing DESIGN.md) exit 2, one stderr line each, `path: what is wrong`, relative paths, nothing written | PASS | `scripts/brand/designmd.py:156–177`; pinned strings verbatim: `docs/7-branding/identity/tokens.json: no such file` (:157), `: not valid JSON` (:162), `: not an object` (:164), `README.md: no title` (:171), `docs/7-branding/DESIGN.md: exists; it is written once, then edited by hand` (:177). All writes happen only after every check (:183). Tests: brand.test.sh:598–627; the existing-DESIGN.md case also `cmp`s the file unchanged (:620–626) |
| Runs with no tools environment and on plain python3 outside 3.12/3.13; case mirrors adopt (no `need_env`, `[ -n "$PY" ] \|\| PY=python3`, `command -v`) | PASS (see spec-1) | brand.sh design-md) case (≈:180–185) carries the three adopt lines verbatim, no `need_env`. No-env half tested: brand.test.sh:629–635 (`XDG_CACHE_HOME="$T/empty"`). Out-of-range-python half: code verified by inspection; no design-md test pins it (NEWPY host check exists only for adopt, brand.test.sh:568–571, skipped under SHARD=dm) |
| `guide.test.sh` passes; shellcheck on brand.sh clean | PASS | Guide sentence `docs/3-using/kickstart-guide.md:257–258`; check string `scripts/tests/guide.test.sh:52` matches the plan's named test; case extraction guide.test.sh:16 picks up `design-md)`. Captures: `t001-guide-red.log:22` FAIL first, then `t001-verify-guide.log:33 exit=0` no FAIL; `t001-precommit.log:16` shellcheck Passed (`:19` check-standards Failed = environmental per packet.txt:81) |
| Named tests (6 checks + guide check) | PASS | brand.test.sh:596, 602, 607, 618, 627, 635 — exact strings. Stub check `design-md refuses valid tokens for now, naming the missing writer` existed in T001 (stub at a4c38d9 `designmd.py` last line: `docs/7-branding/identity/tokens.json: design-md is not written yet`; red at `t001-red.log:16`) and was replaced by T002 — gate-approved; string absent from HEAD (grep over `scripts/` = no match) |

### T002 (plan.md:22–37)

| Criterion | Verdict | Evidence |
|---|---|---|
| Filled scaffold → exit 0, writes only `docs/7-branding/DESIGN.md` (porcelain shows that file alone), second run refused | PASS | Writer designmd.py:183–185; refusal of second run :176–177. Test fixture `dm_valid` brand.test.sh:643–657 (inline `python3 - <<PY` as the btype test); `dm_write_only` :721–723 asserts porcelain `== "?? docs/7-branding/DESIGN.md"` and second run exit 2 + exact message |
| Reader contract: first line `---`; top-level keys exactly `name, description, colors, typography, rounded, spacing`; eleven colour keys per mode; five roles; first `## ` is `## Overview`; 5 Named Rules; heading order; no Components/Brand/Motion/wrapper | PASS (see spec-3 for H1) | designmd.py:87 (opening `---`), :87–110 key order, KEYS :12, ROLES :13, render_body :116–146. Test dm_write_doc brand.test.sh:666–718 uses brand_copy's `KEY = ^([A-Za-z][\w-]*):` regex (:672) and asserts every item; `grep -c '^### Named Rules$'` ≡ :717; h2 list equality :714–716 pins order and the absence of extra `##` headings |
| Written values equal the fixtures, not only shape (gate block demand) | PASS | Accent `#0B5FCC`/`#6EA8FE` (fixture brand_fixtures.py:84,87 ↔ assert brand.test.sh:696); sizes from flat scale (template tokens.json:18: small 14/body 16/h2 25/display 39; lineHeight :19) ↔ wants brand.test.sh:702–710; heading chosen weight 700 while shipped list is `[400]` (:654) and 700 is asserted (:702) — render reads the singular `rec["weight"]` (designmd.py:97), never `weights` (source field confirmed at playground.py:219); rounded sm2/md4/lg6/button4 (tokens.json:23 ↔ :711); spacing 8–64 (tokens.json:22 ↔ :712); SCALE_FOR identical to design.py:17–18 (designmd.py:15–16) |
| Each refusal class exits 2, finding present (`says`), nothing written | PASS (see spec-4) | validate() covers every contract class: per-role scale designmd.py:35–36, languages :37–38, accepted :39–40, palette null/missing one line per key :41–48, fonts family/fallback/weight :49–58, space :59–62, radius :63–69, elevation :70–76, the seven scale keys :77–81 (SCALE_KEYS :19–20), README description :174–175. All printed one per line before any write (:178–184). Tests brand.test.sh:728–835 (11 checks), each via `dm_refused` which also asserts `[ ! -e DESIGN.md ]` (:601); dm_nulls counts all 22 null lines (:746–750) |
| Manual brand-copy acceptance is PR evidence only, not automated | PASS | No `brand_copy` import or run anywhere in the suite; the string "brand-copy" appears only in the check name (brand.test.sh:724). Matches plan.md:36,46 |
| Named tests (13 checks; duplicate existing-DESIGN.md test omitted per gate) | PASS | brand.test.sh:724, 725, 730, 741, 751, 762, 774, 786, 797, 808, 819, 830, 834 — exact strings. "refuses again once DESIGN.md exists" not added (gate-approved); second-run refusal is asserted inside dm_write_only (:722–723) |

### Gate-block items (plan.md:1)

| Item | Verdict | Evidence |
|---|---|---|
| description = first non-empty prose line under README title; refusal `README.md: no description line under the title`, exit 2 | PASS (see spec-2) | designmd.py:173–175, string verbatim; test brand.test.sh:832–835; scaffold prose source templates/company/core/README.md:3; happy path asserted at brand.test.sh:675 |
| Layout = spacing steps only, no breakpoints | PASS | designmd.py:136–138 ("The spacing steps, in px:" + steps); `breakpoints` is never read (tokens.json:31 untouched) |
| Usage message `brand.sh: usage: brand.sh design-md DIR` | PASS | brand.sh:25 + :181; asserted brand.test.sh:594–595 |
| weight = singular chosen `weight`, refusal when missing | PASS | designmd.py:54–58, :97; refusal test brand.test.sh:765–775; fixture ships `weights:[400]` vs chosen 700 (brand.test.sh:654) |
| Guide sentence in Step 6h after the board/reference sentence, no company name | PASS | kickstart-guide.md:257–258, inside 6h's Run paragraph (:247–260), directly after the board/reference sentence (:254–256); no company name in the sentence |
| Tests assert written values against fixtures | PASS | brand.test.sh:696, 702–712 (values, not shape) |

### Scope, out-of-scope, red-first

| Check | Verdict | Evidence |
|---|---|---|
| Files beyond the named ones | PASS (none) | `git diff --stat 398d74d..a5f10a8`: exactly 4 files (guide, brand.sh, designmd.py, brand.test.sh). a4c38d9 touched the four T001 files; a5f10a8 touched only designmd.py + brand.test.sh. No design.py/board.py/tokens.json/template/fixture changes; no `--force`; stdlib-only imports (designmd.py:5–7); no network/venv/browser |
| Tests seen failing first | PASS | `t001-red.log:10–16` (7 FAIL: the six named checks + stub), `t001-guide-red.log:22` (guide check FAIL), `t002-red.log:15–28` (14 FAIL: all T002 named checks + dm_env). Green at HEAD: `t002-verify-dm.log:30 exit=0` (no FAIL), `t001-verify-guide.log:33 exit=0`, `suite-brand-tools.log:196 exit=0` (no FAIL). Satisfies AGENTS.md invariant 2 |

## Findings

- **spec-1 — minor — `scripts/tests/brand.test.sh:568–571`** — T001 AC3's second half ("runs … on a plain `python3` outside 3.12/3.13") is implemented exactly as the criterion words it (the design-md) case carries adopt's three lines verbatim, brand.sh ≈:183–184), but no design-md check pins it: the NEWPY out-of-range host test exists only for `adopt` and is skipped under SHARD=dm. Removing `[ -n "$PY" ] || PY=python3` would fail no test on a 3.12/3.13 host. The plan's named-test list itself omits such a check, so this gap is inherited from the packet. Smallest fix: run `env -i PATH="$NEWPY" … "$BRAND" design-md "$C"` once inside the dm block.
- **spec-2 — minor — `scripts/brand/designmd.py:173`** — the description is the first non-empty line that does not start with `#`, i.e. "non-heading", not strictly "prose" as the gate block words it; a badge or raw HTML line directly under the title would be written as the description. For the only README the command sees in practice (the scaffold's, whose first such line is prose, templates/company/core/README.md:3) and for the pinned refusal line, behaviour matches. Smallest fix: skip lines starting with `#`, `!`, `>` or `<`, or document the approximation.
- **spec-3 — minor — `scripts/tests/brand.test.sh:713–716`** — the contract's "Body: no H1" is not asserted by any check: dm_write_doc enumerates only `## ` lines, so a stray `# ` line would pass. The writer emits no H1 (render_body starts at `## Overview`, designmd.py:120), so behaviour is correct; the named-test wording ("heading order") is met. Smallest fix: add `assert not any(ln.startswith("# ") for ln in body)` to dm_write_doc.
- **spec-4 — minor — `scripts/brand/designmd.py:68–69,75–76`** — the null-variant refusals for `radius.*` and `elevation.*` are implemented but untested; only the missing variants are exercised (brand.test.sh:808, 819). This matches the plan's named-test list ("refuses a missing radius", "refuses a missing elevation level"), so the gap is in the packet's test spec, not a deviation by the implementer. Smallest fix: set `radius.md`/`elevation.overlay` to `null` instead of `del` in those two edits.

## Deviations from packet wording (noted, non-finding)

- `designmd.py:150–152` carries its own python-side usage guard printing `usage: brand.sh design-md DIR` **without** the `brand.sh: ` prefix. It is unreachable through brand.sh (`$# -eq 1` is enforced at brand.sh:181, and `exec` passes only `$1`), so no user-visible promise differs from the gate-pinned message.
- The T001 stub and its named test were replaced by T002, and the duplicate existing-DESIGN.md test was not added — both are the gate-approved adaptations recorded in packet.txt (gate1 approval note, line 77) and verified above.

## Overall verdict

**PASS.** No blockers, no majors. Every acceptance criterion of T001 and T002 is implemented at the cited locations, behaves as worded (including all gate-block overrides: singular `weight`, spacing-only Layout, README-prose description with the pinned refusal line, the `brand.sh:`-prefixed usage message), all twenty named checks exist with exact strings minus the two gate-approved adaptations, the exact contract matches field-for-field against the fixtures, the diff touches only the named files, and red-then-green captures exist for both tasks. The four minor findings are test-pinning gaps around clauses the packet's own named-test list does not cover; none changes shipped behaviour.