Verification complete. All remaining candidates resolved or withdrawn; two minor findings stand.

**Resolved during verification (withdrawn, recorded here for the parent):**
- spec-2 (zero/two-arg usage): `scripts/brand.sh:103` does `cmd="${1:-}"; [ $# -gt 0 ] && shift` before the case, and `die()` (`scripts/brand.sh:26`) prints `brand.sh: $*` and exits 2 — so `design-md` with 0 DIRs (`$# -eq 0`) and with 2 DIRs both die with the exact prefixed usage line; tests assert it (`scripts/tests/brand.test.sh:590-596`, precheck.log fast-check and tools-check exit 0 at HEAD 06d43aa). Withdrawn.
- spec-3 (fixture values): the asserted values match the real fixtures — `scripts/tests/brand_fixtures.py:84,87` (accent `#0B5FCC`/`#6EA8FE`) and `templates/company/core/docs/7-branding/identity/tokens.json:18-23` (sizes small=14/body=16/h2=25/display=39, lineHeight.heading=1.25, space [8,12,16,24,32,48,64], radius sm=2/md=4/lg=6/button=4). Withdrawn.
- spec-1 (criterion 9 manual acceptance): evidence exists at `task-02-report.md:14` — `brand_copy.py --source` write → `--check` → hand-edit brand doc → `--check` = 0 → 0 → 1, exactly the criterion's sequence, captured as evidence rather than a test. Withdrawn.

**Criterion-by-criterion verdict** (all code locations in `scripts/brand/designmd.py` unless noted):
1. Usage for 0/2 args — done (`scripts/brand.sh:181-186`), tested (`brand.test.sh:589-596`), message matches gate exactly.
2. Refusal classes — done (`designmd.py:215-245`: not-a-company, not-valid-JSON, not-an-object, `README.md: no title`, `docs/7-branding/DESIGN.md: exists; it is written once, then edited by hand`), all refusals precede any write; tested with `says` plus `git status` cleanliness (`brand.test.sh:597-622`).
3. No tools env / plain python3 — done (`scripts/brand.sh:182-186` mirrors `adopt)`, no `need_env`); tested with unset `XDG_CACHE_HOME` and the existing `$NEWPY` fake python3 reporting 3.14.0 (`brand.test.sh:556-567, 740-749`).
4. Guide + shellcheck — guide sentence added in Step 6h after the board/reference sentence per plan; `guide.test.sh` exit 0 (precheck.log:6); shellcheck runs via the pre-commit hook (`.pre-commit-config.yaml:19-22`) and task-01-report.md:10 records it passing on `brand.sh`.
5. Fill + write + refuse-on-second-run — done and tested (`brand.test.sh:644-653`: exit 0, porcelain shows `?? docs/7-branding/DESIGN.md` alone, second run exit 2).
6. Reader contract — tested at `brand.test.sh:655-707`: first line `---`, exact six top-level keys, eleven colour keys per mode in order, five roles × five fields, first `## ` heading `## Overview`, exact heading order matching plan.md:29, no H1, exactly five `### Named Rules`.
7. Values equal fixtures — tested (heading size 25 = `sizes.h2`, heading weight 700 while the shipped list starts 400, accents, rounded, spacing).
8. Refusal classes exit 2 with finding lines + nothing written — `dmrefuse` helper (`brand.test.sh:640-650` equivalent region) does exit-2 + `says` + `git status` equality for nine classes; tools-check exit 0 proves they all ran and passed.
9. Manual acceptance — evidence cited above.

No more-than-asked routes, options or dependencies: the diff touches exactly the four planned files (precheck.log:53-57), `designmd.py` imports only stdlib (`json`, `os`, `re`, `sys`), no overwrite flag, no motion/component content.

---

## Findings

- **spec-4 — minor — `scripts/tests/brand.test.sh:606`** — The task names the check `design-md refuses a README with no description line` (plan.md:37, and precheck.log flags it MISSING). The behaviour is fully proven, but under different check names: `"and a README whose title has no prose line under it"` + `"with the gate's words"` asserting exit 2 and the exact line `README.md: no description line under the title` (task-02-report.md deviation 3 acknowledges this). Smallest fix: rename the check at brand.test.sh:606 to the named string.

- **spec-5 — minor — `scripts/brand/designmd.py:91,139,157`** — Three refusal branches go beyond the task's refusal list (plan.md:30 asks "no `languages` key", "no `accepted` key", "missing or null `space`"): the code also refuses `languages is null`, `accepted is null` and `space is not a list`. They serve the goal ("refusing loudly instead of writing a dishonest or half-valid document") and mirror the null-checks the task does ask for elsewhere, but they are behaviour the task does not name and no test covers them. Smallest fix: either add one `dmrefuse` line per branch or drop the three extra branches.

Everything else checked out against the criteria, the gate block, and the captured check outputs (precheck.log: fast-check, guide-check and tools-check all exit 0 at HEAD 06d43aa08225f8cebceb87b71e87443a4d34afef).