# Stage 7 retro — B-463 loop (`20261215-1619-b463-design-md`)

**Verdict in one line:** the change itself was clean (full suite 780 ok / 0 FAIL, spec-complete 14/14, two majors found and fixed with tests); the waste in this loop was in review retries, a standing environmental hook failure, and bookkeeping — not in the work. Recorded stage time totals ~7,689 s (approximate — see candidate 4); the three Stage 3 implementer tasks are 5,451 s (~71%), with T002 the single longest entry at 2,236 s.

---

## Candidates (ranked by value)

### 1. Reviewer retries cost three extra turns — fix the prompt ordering, reading list, and retry policy
**Category:** automated checks / prompts (harness).
**Evidence:** `attempt-log.md`: spec review attempt 1 "step budget exhausted mid-review" (lines 3–9), re-ask "completed without a text response" (line 10), fresh session delivered (lines 11–14); quality review attempt 1 "ended with tool-call traces … but no report text delivered" (lines 18–23). The step-2 plan review *also* exhausted its budget: `plan-review.md` line 3 — "the step budget was exhausted before I could run any shell capture". Three reviewers, three extra turns; recorded stage-4 time 360 s (manifest, "approximated"), retries individually untimed.
**Proposal:** (a) reviewer prompts order deliverable-first — write findings to `*-review.md` incrementally and end the turn with a pointer, so a budget-exhausted attempt still leaves usable output; (b) cap the reading list in the prompt (the spec reviewer read `brand_copy.py` in full plus ~12 repo files); (c) retry policy: a failed review retries in a **fresh** session, never a same-session re-ask (the same-session re-ask came back empty).
**Cost/benefit:** three prompt lines; removes this run's dominant waste class — 2 of 3 reviewers needed retries.

### 2. `check-standards` fails environmentally in every pre-commit run — encode the routing once
**Category:** automated checks (packet/harness).
**Evidence:** `precheck.log:109–115` and `t006-precommit.log:7–13` (`check-standards: cannot tell which repo . is: pass --repo OWNER/NAME`); `deviations.md` item 1; the manifest note re-records it on **every** Stage 3 entry (lines 101, 138, 203) and Stage 5 (line 302); `report.md` item 13 carries a standing caveat. Four implementer turns each recorded and routed around the same failure; the packet even anticipated the slug problem (`packet.txt:25–27`) but the routing was never encoded.
**Proposal:** the harness passes the flag the hook asks for (`--repo OWNER/NAME`) or the packet's CHECKS block marks `check-standards` expected-fail in this clone, so a red pre-commit stops being a per-turn recording event.
**Cost/benefit:** one harness flag or one packet line; removes four repetitions and the standing caveat from every future report.

### 3. Reviewer sessions have no shell — evidence gets re-derived or carried
**Category:** information access / permissions.
**Evidence:** `spec-review.md` line 3 ("shell execution was denied in this session … combined log call was done with read-only grep/read"); `attempt-log.md:13–14`; spec-review item 14 ("Git not re-run in this session (shell denied); carried from prior review"). This retro session was itself shell-denied (its first tool call was rejected), so this is standing config, not a one-off.
**Proposal:** grant reviewer sessions read-only shell, **or** have the harness pre-capture an evidence bundle into the Stage 4 inputs (`diff --stat`, `git show --stat` per commit, log tails with exit codes) so verification is a read, not a re-derivation.
**Cost/benefit:** one permission entry or one packet section; removes the "carried from prior review" caveat and makes verdicts self-contained.

### 4. Manifest bookkeeping: the duration model broke, and the run dir carries un-indexed artifacts
**Category:** tool economy / harness.
**Evidence:** `deviations.md` item 2 — Stage 3 durations approximated, "the cumulative model broke at the Stage 4 entry (negative), corrected there by anchoring to precheck.log mtime"; every manifest entry says "approximate" (lines 101, 138, 203, 249, 302, 342). Separately, the run dir holds `t002-baseline.log` and `designmd.py.t002` (glob) that appear in **no** manifest outputs (T002 entry, lines 104–139). The T002 red re-capture detour (`set -e` chain aborted mid-protocol, per the task brief) is recorded nowhere in the packet — the final `t002-red.log` is a clean re-capture (exit=1, only expected FAILs), and T002 is the longest single entry (2,236 s).
**Proposal:** the harness records per-entry anchors (mtime at dispatch and at end) instead of start-epoch + summed durations; indexes every file it writes into the manifest (or cleans strays); protocol hiccups that change evidence (a re-capture) get one line in `deviations.md`.
**Cost/benefit:** a few harness lines; stage timing becomes trustworthy for retros and the manifest is the single index — this retro had to guess at two artifacts.

### 5. The packet never carried the test harness's variable vocabulary
**Category:** navigation / information access.
**Evidence:** `plan-review.md` R-11 — the plan referenced `$A` and `$ROOT`, "neither of which exists in brand.test.sh"; the commands "would expand to `/README.md` and fail confusingly". The packet pinned line numbers well (`brand.test.sh:200`, `brand.sh:174–180`) but never said what the harness calls its variables (`use NAME` → `$C`, `$HERE`, `$BRAND`).
**Proposal:** two lines in the packet's CHECKS/constraints naming the brand.test.sh harness variables.
**Cost/benefit:** two lines; prevents an R-11-class plan error that a fresh implementer would have hit.

---

## Minor observations (not candidates)

- Every suite run emits an unexplained `cp: -r not specified; omitting directory .../__pycache__` (`precheck.log:7`, `t002-red.log:6`, `t005-red.log:6`). One packet line pre-explaining it as known setup noise would save reviewers a decision; a real fix is a repo change, out of retro scope.
- SIM-7 (fixture recipe inlined before `dm_fill` existed) was caught by the simplicity reviewer with line numbers and folded in Stage 5 — verified at HEAD: `dm_fill` is now defined at `brand.test.sh:589`, first used at `:601`. No environment change needed; this one is a judgement call, correctly left to the reviewer.

## Model limits (named, no proposal)

- The empty re-ask and the quality reviewer's report-less turn are model failure modes (turn ends without final text); candidate 1's structure mitigates, not fixes.
- The spec reviewer's budget exhaustion on broad reading is partly a read-everything-then-verdict habit; the reading-list cap is the mitigation.

## What worked well

- **Packet pre-verified the environment:** venv pinned to ci.yml, brand-env completeness checked (`packet.txt:57–65`) — no setup failure appears in any log.
- **Test-first held on all four turns:** `t001/t002/t003/t005-red.log` all exit=1 with only expected FAILs; greens followed; per-task cycles stayed on SHARD=dm, the 780-check full suite ran only at T003 and Stage 6.
- **The SHARD=dm fast cycle behaved as advertised** (~9 s, first in `precheck.log`).
- **Plan review caught four majors** (R-1, R-2, R-3, R-7) as test-coverage gaps against explicit checklist wording before any code landed.
- **Simplicity reviewer delivered in one pass** with line-numbered findings; four of eight folded, the rest deliberately skipped with reasons (`report.md:58–60`).
- **Deviations were logged honestly**, including the in-session approval for the AGENTS.md scope extension (`deviations.md` item 3).
- **The byte-identity proof** carried the T003 e2e acceptance from 8db9700 to ba31949 without re-running brand-copy against a changed writer (`report.md:43–48`).

All candidates are recommendations for the human to decide on; nothing here was implemented, and no follow-up is automatic.
