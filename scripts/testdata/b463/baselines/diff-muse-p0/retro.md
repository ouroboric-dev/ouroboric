# Retro — B-463 all-Muse-Ember loop run (2026-12-15)

Not a clean fast run: final acceptance was green (26/26, both probes pass), no empty returns, and planner variance was excluded by the frozen plan-p0 replay — but first-pass completeness gaps drove most of the wall time.

**Where the time went** (packet stage durations, total 2,106s ≈ 35m):
- Implement T001+T002: 555s (26%)
- Initial spec+quality reviews: 381s (18%)
- Fix rounds 1+2: 671s (32%) — the largest single block
- Three closures: 499s (24%)

Review/fix/closure after implementation was 1,551s, 74% of the run. Findings: initial reviews 1 blocker + 10 majors + 1 minor; quality closure 1 then added 2 new majors (q7, q8) + 2 minors. Per the packet, every major clustered on hostile-value handling (types, finiteness, escaping, blank strings, unreadable inputs, unguarded write/read edges) and tests not pinning those classes, while happy-path and null-refusal coverage was complete first pass.

## Candidates (severity order)

### 1. Add a hostile-value matrix to the frozen plan's named tests
- **Category:** Information access
- **Evidence:** `scripts/testdata/b463/baselines/plan-p0/plan.md:30` lists refusals only as missing/null/non-object/no-key; its named tests (`plan.md:37`) cover only null/missing classes. The scorer's refusals are the same set (`acceptance.py:165-186`), and `probe.py:7-10` covers just two hostile cases the scorer misses. Yet 13 blocker/major findings clustered precisely on the unlisted classes.
- **Smallest change:** One paragraph in the Stage-0/implementer dispatch for any task that parses input and writes output: enumerate wrong-type (string-for-number, bool-for-number), non-finite (NaN/inf/huge-int), quote/backslash/newline/pipe in every emitted scalar including body tables, blank/whitespace-only strings, invalid-UTF8/unreadable inputs, and unwritable destination — with one named `SHARD=dm` test per class, red first.
- **Expected effect:** Moves discovery from the review/fix chain (671s of fix rounds) into the T001/T002 red cycle; at minimum targets the q7/q8 tail (quality closure 1 + fix 2 + closure 2 = 636s) that a first-pass pin would have prevented.

### 2. Require a sink sweep per fixed class in fix-round dispatches
- **Category:** Coding standards
- **Evidence:** Fix round 1 (5m10s) closed spec and q1–q6, yet quality closure 1 (2m53s) found a *new* major, q7: body-table escaping unverified — the same escaping class in an adjacent output surface the fix round did not pin, plus q8 (tests).
- **Smallest change:** One line in every fix dispatch: "for each fixed class, grep every emission sink of that helper/value and name a test per sink in your report." Closure spot-checks unnamed sinks.
- **Expected effect:** Prevents the fix-2 + closure-2 tail (6m01s + 1m42s = 463s) spent on a sink-adjacent recurrence of an already-fixed class.

### 3. Capture the brand-copy e2e before review instead of flagging it as a deviation
- **Category:** Automated checks
- **Evidence:** T002 (296s, `9ffc861`) explicitly did not run the brand-copy e2e. The check exists and is deterministic — `acceptance.py:188-199` (source → `--check` passes → drift fails) — and the plan itself calls it "the only check on the reader contract" (`plan.md:44`), but relegates it to manual PR evidence (`plan.md:36`, `:46`). Final scorer passed 26/26, so no defect resulted this run; the gap is that the implementer stage closed with the reader contract unverified.
- **Smallest change:** Make a captured brand-copy run a T002 completion criterion (parent runs it at task end, since the reader lives outside asgard: `python3 scripts/testdata/b463/acceptance.py <asgard-checkout> scripts/brand_copy.py`, per `results.md:16`); a report without the capture is incomplete, not deviated.
- **Expected effect:** Reader-contract breaks surface in the implement stage instead of at final scoring; converts a known unverified deviation into a captured log line.

## Model limits (named only, no proposal)
- Unaided hostile-input enumeration and adjacent-sink completeness remained reviewer-dependent despite complete happy-path/null coverage first pass.

No project checks were run for this retro; verification commands are named in candidate 3. Every candidate above is the human's decision; nothing was implemented.
