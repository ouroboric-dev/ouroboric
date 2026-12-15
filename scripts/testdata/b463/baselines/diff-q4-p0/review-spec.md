# Review report — design-md T001 + T002 vs frozen packet

**Verdict: PASS** — every packet requirement I could check is done, tested, and behaving as worded. One minor out-of-packet observation and one verification limitation noted at the end.

Note on method: the shell tool was denied in this session (both `git log/show` attempts returned `permission.rejected`), so this review is static — code and tests read in full, no diff run, no test run (the parent also forbade running the suite). Everything below cites what was read at current HEAD.

## T001 acceptance criteria (plan L11–14)

- **L11 usage, exit 2** — `scripts/brand.sh:181` `die "usage: brand.sh design-md DIR"`; `die` (line 25) prefixes `brand.sh: `, producing the pinned `brand.sh: usage: brand.sh design-md DIR`. Usage string in the catch-all (line 186) ends `| design-md DIR`. Tested: `scripts/tests/brand.test.sh:596-601` (second arg and zero args, both `says` the exact wording, exit 2, nothing written).
- **L12 refusals** — `scripts/brand/designmd.py`: non-company/missing tokens (36-38), invalid JSON (40-44), non-object (45-47), README without `^# ` title → `README.md: no title` (132-133, verbatim pin), existing DESIGN.md → `docs/7-branding/DESIGN.md: exists; it is written once, then edited by hand` (208-209, verbatim pin). Findings collected before any `open` (203-213): nothing written on refusal. Paths relative to DIR (TOKENS/DESIGN/README constants, 9-11). Each class tested with exit code + `says` wording + `design_nothing` git-status check: test 602-633.
- **L13 no tools env, any python3** — brand.sh:180-185 mirrors `adopt)` exactly: no `need_env`, `[ -n "$PY" ] || PY=python3`, `command -v` guard. Tested at test 649-654: `env -i` with a PATH of symlinks only, empty `XDG_CACHE_HOME`, exit 0, document written, and `check "and builds no environment: nothing lands in the empty cache"` (654).
- **L14 guide.test.sh passes + shellcheck clean** — guide sentence present (below); guide.test.sh coverage verified statically (below). Could not execute shellcheck or guide.test.sh in this session; no static defect found.

**T001 stub (plan L18):** correctly replaced — `design-md is not written yet` appears nowhere in designmd.py or the tests; test 653 now asserts `on plain python3 it writes the document, not a refusal`. Removal is per packet ("T002 replaces the stub").

## T002 contract (plan L24–30) and acceptance (L32–35)

- **Front matter** — `designmd.py:144-167`: `---` first line, top-level order `name, description, colors, typography, rounded, spacing` (145, 150, 160, 163); `name` = README title with quotes stripped (135); `description` = first non-empty prose line under the title (136-141); eleven colour keys in packet order under `light:` and `dark:`, quoted hex (12, 147-149); five roles × `family, fallback, size, weight, leading` (13, 151-159); `rounded` sm/md/lg/button (17, 160-162); `spacing` one value per line (163-165).
- **SCALE_FOR identical to design.py:17-18** — verified by direct comparison: `{"wordmark": ("display","display"), "display": ("display","display"), "heading": ("h2","heading"), "body": ("body","body"), "ui": ("small","body")}` matches designmd.py:15-16 exactly.
- **Gate spec-1 (`weight` = singular chosen field)** — `designmd.py:158` writes `face['weight']`; the string `weights` appears nowhere in the writer. Tested exactly as the gate pins: fixture `dmtokens` (test 638-648) sets `weights: [400, 700]` with heading's chosen `weight: 700`; test 717-730 asserts the fixture's `weights[0] == 400`, the document says `weight: 700` for heading and 400 for the rest; refusal test 794-804 deletes the singular `weight` while the list still starts at 400 and asserts refusal naming `type.fonts.heading.weight is missing` — it fails only if the code reaches for the list.
- **Body (L29)** — `designmd.py:170-195`: seven `##` sections in the pinned order, no H1, no `## Brand`, no Components, no motion; five empty `### Named Rules` (after Colors' table 176, Typography's table 184, Layout 186, Elevation 189, Shapes 192; none under Do's and Don'ts). **Gate spec-2 honoured:** Layout holds only the spacing steps (184-185), no breakpoints. Tested at test 660-691: heading order, no-H1, no wrapper, `grep -c '^### Named Rules$'` = 5 (691), plus "no body under Named Rules" (689).
- **Refusals (L30)** — all classes present in `validate()`/`read_readme()`: per-role scale shape (86-87, wording contains `per-role shape` as the named test asserts), missing `languages`/`accepted` (53-55), null/absent light/dark keys one line per key (57-65), role family/fallback/weight gaps one line per gap (73-81), space/radius/elevation (99-119), missing scale keys (89-98), README title-without-prose → pinned `README.md: no description line under the title` (140). Exit 2 and nothing written for every class — `refuse()` returns 2 before the write (210-213); each class has an exit-2 + `says` + `design_nothing` test (test 742-855), satisfying L35.
- **L32 exit 0 / writes only DESIGN.md / second run refused** — write path only after all findings clear (210-214); test 692 `git status --porcelain` equals `?? docs/7-branding/DESIGN.md` alone. The "second run refused" behaviour is the existing-DESIGN.md rule, proven by T001's test (625-633), which the packet says to keep as the single overlap — so its absence as a fourteenth named test is correct per plan L37.
- **L34 values against fixtures (gate spec-3)** — accent asserted equal to the fx palette values `#0B5FCC`/`#6EA8FE` (test 693-701), which match `brand_fixtures.py:84,87`; every role's size/leading compared against `tokens["type"]["scale"]` at the SCALE_FOR step, heading = `sizes.h2` (702-716); weight 700-vs-400 (717-730); rounded and spacing compared to tokens (731-741). These assert values, not only shape.

## Named tests (plan L15, L37)

All six T001 names exist (test 597, 604, 610, 616, 630, 652). All thirteen kept T002 names exist with the asserted behaviour (660, 692, 745, 756, 779, 791, 802, 767, 813, 824, 835, 846, 853); the fourteenth ("refuses again once DESIGN.md exists") is deliberately absent per plan L37's "(overlaps T001's — keep T001's)". The T001 stub test named in L18 was replaced by T002, correctly.

## Guide (L9, criterion 6)

`docs/3-using/kickstart-guide.md:257-258` — the sentence is in Step 6h's **Run** paragraph, immediately after the board/reference sentence (254-256), and says design-md writes `docs/7-branding/DESIGN.md` once, that products copy the skeleton with `brand-copy`, and that it is edited by hand after. `scripts/tests/guide.test.sh:16` extracts commands from brand.sh's case list (`^  [a-z-]+\)` matches `design-md)`), and the check at line 52 (`grep -q "brand\.sh design-md"`, line 23) is satisfied by the guide text; line 31's reverse check is satisfied by the brand.sh case.

## Findings

No blocker or major findings.

- **spec-1 (minor, out of packet):** `AGENTS.md` (repo root, "Map" section, brand-tools bullet) enumerates the brand.sh commands (`setup | adopt DIR | … | board [--check] DIR`) and does not name `design-md DIR`, so the repo's own command map is now stale. The packet froze the file list (plan L9, L22) and did not ask for AGENTS.md, so this is not a packet violation — flagging only so the parent can decide on a follow-up. Smallest fix: add `| design-md DIR` to the map line.

## Verification limitation (not a finding)

Could not run git in this session, so could not diff-verify item 7 (T001 touched exactly brand.sh + designmd.py + guide + brand.test.sh; T002 touched only designmd.py + brand.test.sh). Indirect evidence is consistent: design.py:17-18 still carries the original SCALE_FOR (identical to the copy), the tests use the pre-existing `fx palette`/`fx role` fixtures as the packet prescribed rather than new fixture code, and no template/tokens file is referenced in the new test block. Closed by parent: `git show --stat` confirms 0ebbc9c = 4 files, fcde594 = 2 files.

Accepted residuals confirmed as described and not re-reported: no dedicated null/`fallback` test (spec-4 — family and chosen-weight gaps have tests, fallback code path exists at designmd.py:77-81); manual brand-copy acceptance open as PR evidence with no import of brand_copy.py anywhere in the tests (spec-8); designmd.py trailing-newline nit (last line 219).
