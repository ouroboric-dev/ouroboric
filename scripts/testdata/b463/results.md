# B-463 loop bench: results and rerun recipes

One M task (`brand.sh design-md DIR` in asgard, backlog B-463) run through the local-Qwen loop and
its role variants, scored by one acceptance script written from the change proposal alone. The
journal entry is `docs/6-journal/2026-12-14-local-qwen4-loop.md`; this folder is its evidence kit —
the packet every run started from, the scorer, the extra probes, and every number below.

## Kit contents

- `packet.txt` — the Stage-0 packet: goal, contract, checks. The only spec material any run saw.
  It never contained another run's diff, branch or review.
- `acceptance.py` — 26 checks from the proposal: exit 0 on a filled company, writes only
  `DESIGN.md`, header values against the fixtures' palette, chosen heading weight 700 beside a
  shipped `[400, 700]`, seven sections, five Named Rules, every refusal class, guide naming, and the
  brand-copy round trip (`--source` → `--check` passes → fails after the brand document changes).
  Run: `python3 acceptance.py <asgard-checkout> <ouroboric>/scripts/brand_copy.py`.
- `probe.py` — the two hostile cases the scorer does not cover: a quote in the README title and a
  string where a number belongs (`radius.sm = "4px"`).

## Bases (all runs)

- Code base: asgard `b70fa8c` (pre-implementation), plus the `SHARD=dm` fast-path commit from
  asgard#68 applied on top (test-harness guards only; the design-md block does not exist there yet).
  Recorded as the loop's base ref in each run's packet.
- Reference solution (scored, never shown to a run): asgard#67.
- Factory baseline: asgard#66 at `e79aaa2` (round 1) and `da736a1` (its post-review head).

Effort presets in the operator's model list during these runs: Qwen4 server preset `low`, Qwen3.8
`medium`; planner/reviewers/retro pin per-agent variants, implementers inherit the session model.
Per-request `reasoning_effort` is honoured by the server (verified: same prompt at `low` vs `high`
differed in completion tokens and reasoning length), so no model reload is involved in effort changes.

## Runs

| Run | Type | Setup | Wall (model time) | Acceptance | Round-1 review findings |
| --- | --- | --- | --- | --- | --- |
| Original (#67) | CLEAN | Planner/reviewers Qwen4 `#high`; parent+implementer Qwen3.8 (launcher alias default then, preset `medium` — see Provenance correction); headless stages; no `SHARD=dm` yet | ~147m | 26/26 | spec 0 major/1 minor; quality 0 blocker/3 major/3 minor/2 nit → 2 fix rounds |
| Baseline rerun | CLEAN | All Qwen4 via `/qwen-loop` (interactive parent), `SHARD=dm` live | ~72m | 26/26 | spec 0 major (3 minor, 2 nit); quality 1 major (overflow guard missing), 2 minor, then minors/nits → 1 fix round |
| Implementer swap | CLEAN | Parent + implementers Qwen3.8 (`medium` preset), planner/reviewers Qwen4 | ~92m (implementer stage 43m vs baseline 26.6m) | 24/26 | spec 0 major/2 minor; quality 0 major/3 minor → 1 fix round |
| Implementer from plan-p0 | REPLAY | Frozen plan-p0 replayed; parent+implementers Qwen3.8 (`medium`), reviewers Qwen4 `#high` | ~121m total (implementer stages ~44m vs baseline 26.6m) | 26/26 | spec 1 major/3 minor → closure PASS; quality 2 major/4 minor → closure PASS; residuals: fence-skip unpinned, new `is_number` OverflowError on huge ints |
| All-Muse loop | REPLAY | Frozen plan-p0 replayed headlessly; parent+implementers+reviewers+retro Muse Ember 1.1 Free via OpenCode (hosted, no GPU) | ~35m agent wall (implement 555s, reviews 381s, fixes 671s, closures 499s) | 26/26 | spec 1 blocker+5 major, quality 5 major+1 minor → 2 fix rounds → closures PASS (quality closure 1 added 2 new majors); pre-fix probe: string number silently written |
| Hardened replay (Q4) | REPLAY | Frozen plan-p0 replayed via `/qwen-loop --from`; parent+implementers Qwen4 (preset `low`), reviewers Qwen4 `#high` | ~60m active (gate wait 1962s excluded; parent full-suite runs 1441s included) | 26/26, **probe FAIL** (string radius silently written) | spec PASS (1 minor); quality 1 major (space typing + build-before-open) + 3 minor → parent-verified closure (no reviewer closure dispatch — protocol deviation) → radius type hole survived to final tree |
| Hardened replay v3 (Q4) | REPLAY | Frozen plan-p0 replayed via `/qwen-loop --from` with v3 harness (auto-retry, precheck, suite diet, closure checklist); parent+implementers Qwen4 (preset `low`), reviewers Qwen4 `#high` | ~38m active (start→Stage 6 2047s + report/retro; gate wait ~2m excluded) | 26/26, probes pass | spec PASS (4 minor); quality 2 major + 2 minor/nit → fixed in 1 round (2 dispatches), closure still parent-verified (parent's Stage-6 menu omitted closure dispatches) — but both probe classes pass on the final tree |
| Clean run (Q4, v3) | CLEAN | Fresh plan from `packet.txt` via `/qwen-loop` (no replay); parent+implementers Qwen4 (preset `low`), planner/reviewers Qwen4 `#high` | ~129m manifest agent time (implement+fix dispatches 5831s; gate wait excluded) | 26/26, **probe FAIL** (string radius silently written) | plan review 0 blocker/4 major (caught pre-code); spec PASS (4 minor); quality 2 major + 2 minor/nit → 1 fix round, closure **parent-verified again** (3rd consecutive interactive Qwen4-parent run) → radius type hole survived |
| Driver speed replay | REPLAY | Frozen plan-p0 via `qwen-loop-drive.sh` v2 (harness suite per candidate, tier l via scope m × risk high); implementers Qwen4 (`low`), reviewers Qwen4 `#high` | steady stages 3220s (agent dispatches 2133s + harness checks 1087s); two-leg elapsed ~71m incl. one aborted leg | **23/26**, probes pass | spec 1 major (false: extra refusals dropped) + minor/nit; quality 2 major + 3 minor → 1 fix round → closures closed all incl. dropping 3 gate-required refusals; closure filed a new major (huge-int overflow) no stage owned |
| Driver steady replay | REPLAY | Frozen plan-p0 via `qwen-loop-drive.sh` v2 single-leg (tier l); spec prompt carries gate hierarchy + preamble | 2870s wall (agents 1787s, harness checks 1083s), every dispatch first-attempt | 26/26, **strnum probe FAIL** (string radius written), quote pass | spec minors only (no false major); quality 1 major (quoting) + 1 minor → fixed/closed; closure filed new quality-3 major (finite/type validation) surfaced as residual |

Original run, probes on its round-1 code before fixes: quote probe wrote invalid YAML
(`name: "The "Studio""`); string-number probe crashed with a traceback (exit 1) *and* left a partial
file. Both probes pass after its fix rounds, and on the baseline rerun's final tree. The implementer
swap's round-1 code already passed both probes (its packet carried the gate lessons explicitly) but
emits typography `size` as a unit-less ratio (2.438) instead of the scale-step px (39) — the genuine
divergence behind its 24/26; its other scorer miss is wording only (exit 2 with
`README.md: no prose line under the title` where the scorer's needle is "description").

Factory baseline for scale: #66 round 1 drew 7 bot-review comments (3 blocking including its merge
conflict, 1 chosen-weight bug, low/minor rest) and scores 21/26 (`e79aaa2`) / 23/26 (`da736a1`) on
the same scorer. Three of its misses are choices the proposal leaves open — fixed-sentence
`description`, no refusal when a role has no chosen weight — where the loop runs refuse instead.

### Provenance correction (2026-12-15)

The original run's table row and the journal originally described all 11 sessions as Qwen4. Freezing
the baselines surfaced the truth from the model server's logs: during the T001/T002 window the gate
spawned each model 12 times in strict alternation — parent/implementer turns requested the launcher's
alias default of the time (`qwen3.8-27b`, preset `medium`), while the pinned planner/reviewers
requested Qwen4 — so per dispatch the loaded model switched. The merged asgard#67 was therefore
**implemented by Qwen3.8 under Qwen4 planning and review**, orchestrated headlessly by the parent
session. The baseline rerun (session alias explicitly Qwen4) and the implementer-swap loop (alias
Qwen3.8) are unaffected: their implementer models are as labelled. Comparisons that used the original
run as "Qwen4 implementer" evidence should re-read it as a second Qwen3.8-implementer sample (under a
strong orchestrator, without `SHARD=dm`). The manifests in `baselines/` record the actual producer
per stage.

## Isolated benches (same task, one role swapped)

- **Reviewers on Qwen3.8** (`medium`, same prompts, on the baseline rerun's pre-fix diff): spec
  (4m27s) found a mutation-proven major the Qwen4 spec reviewer missed — scale/radius/elevation/
  spacing refusals unpinned by any test — plus the description-value minor Qwen4 also found; it
  missed two Qwen4 minors. Quality (4m10s) matched Qwen4's major (huge-int overflow) and minors and
  added a values-unasserted major. Confound: bench reviewers ran as `general` subagents with
  shell/probe access; production reviewer agents are shell-denied, so part of the edge is tooling.
- **Planner on Qwen3.8** (same packet, 3m19s): got the chosen-weight trap right unaided (Qwen4's
  planner needed gate correction in both full runs), explicit `json.dumps` quoting, description from
  the README prose line; its named-test list is shorter than Qwen4's. n=1 per cell, packets assembled
  by different parents — directional only.

### Bench cells on frozen inputs (2026-12-15)

Extracted reports: `baselines/cells-2026-12-15/`.

- **Spec reviewer, Qwen4 preset-low** (`general` subagent, 10m56s solo after a slot-wait): **5 majors**
  the production `#high` spec reviewer did not report — Layout body written empty against the gate's
  "spacing steps only"; `spacing` as a one-line flow list against the planned shape; four refusal
  classes with no test that fails without them (convergent with Qwen3.8's bench major); success path
  asserting shape only; and an operator absolute path in a tracked test comment (invariant 9). Plus
  2 minors (no-prose wording/shape, missing-README refusal unpinned). Confound: it ran probes and a
  neutralised-copy proof the shell-denied production agent cannot; effort vs tooling attribution is
  unresolved until a production-agent low-effort cell runs.
- **Quality reviewer, Qwen4 preset-low** (3m57s): majors on the overflow/`isfinite` crash and the
  unasserted test block; minors on the AGENTS.md Map and a missing trailing newline. Same classes
  as the `#high` production review — no quality loss visible at low effort on this diff.
- **Production-agent low-effort cells (2026-12-16, frozen `4975bc3` tree, guard packet)**:
  spec-low **invalid** — 165s, final text was a raw leaked tool-call (no findings; driver
  validation would retry it); quality-low found the quoting major but missed the
  finite/type-validation major and was no faster (61s vs quality-high 52s, which found both
  majors + 2 minors). Spec-high refilled the false major (gate preamble absent in diff mode —
  fixed by extracting it into the packet). Verdict: **keep `#high` for both axes**; no split
  default. Note `#high` itself missed the finite major in 1 of 3 samples (guard cell) —
  variance, not effort, dominates at n=1 per cell.
- **Reviewer steps cell (12 vs 20)**: at `steps: 20` the spec reviewer verified more deeply but
  exhausted its budget *before filing findings* (candidates left unfiled in prose); quality completed
  with the same classes in 2m14s. Production `steps: 12` stands — the binding constraint is
  work-per-step allocation (whole-file reads, verification breadth), not the cap size.
- **Inkling 2 Mini isolated cells** (full report in the folder): planner **fails 5 of 6 traps** —
  walks into the shipped-list weight trap unaided, leaves description/missing-groups/values/shard
  placement unpinned, though fast (~8m) and well-shaped; reviewer-spec is a useful second reviewer
  (reproduces and widens the untested-refusals major in ~2m) but carries one false-positive major
  and misjudges the numeric-crash defects as merely untested. Not a sole gate in either role; an
  implementer cell is not justified until packet discipline improves (backlog B-473).
- **JSON-format bench (B-474, completed 2026-12-15): retain free text.** 12 dispatches (3 repeats ×
  both reviewers × free/JSON arms, production shell-denied agents, post-fix frozen diff, blind-coded).
  JSON passed parse (6/6 strict-valid first try), empties (0/6 both arms) and cost (median 129s vs
  169s free, 2 vs 4.5 steps) but **failed substance**: matched+unique-true JSON 4 < free 8, and JSON
  lost the named major Q-major-2 (values unasserted) that quality-free recovered. Two JSON returns
  were valid empty-findings passes on a diff containing defects. Per the pre-registered rule: no
  adoption; a retest requires a new bench, not a repair. Frozen record:
  `baselines/cells-2026-12-15/json-{summary.md,metrics.json,schema.json,bench-packet.md,recording-sheet.tsv}`;
  raw event streams (2.9M) remain on the operator machine under `/tmp/opencode/json-findings/results/raw/`.

## Confounds (read before quoting any number)

- Effort presets differ (Qwen4 `low`, Qwen3.8 `medium`): implementer comparisons include a reasoning
  budget difference, not only model speed (decode at equal effort was 1.4–2× in the December notes).
- Plan splits differ per run (writer-first, refusals-first, single-task), and the parent assembling
  the packet differs (strong parent session vs Qwen parent). Stage times are therefore indicative,
  not a controlled A/B of one variable.
- The scorer encodes the first run's gate choices (description source, refusing a missing chosen
  weight, px scale steps). Divergences on exactly those are flagged as choices above, not silently
  counted as defects.
- Empty subagent returns recurred in every run (planner, spec, quality, retro; 1–5 per run) and each
  cost a re-ask or a fresh dispatch. Both retros proposed auto-retry before escalation.
- One slot, one model at a time: mixed-model runs pay gate load-switches (~30–47s) at every
  parent↔reviewer dispatch. All-Qwen4 runs pay none.

## Frozen baselines

`baselines/` freezes the inputs later benches replay from, one directory per artifact with a
`manifest.json` (producer model/effort per stage, input hashes, base/head commits, patch sha256,
durations, source run):

- `plan-p0/` — the original run's amended plan (gate block included) and its plan review. The shared
  input for future implementer cells: one plan, many implementers.
- `diff-orig/` — asgard#67's tree vs `b70fa8c` (implementer Qwen3.8, see Provenance correction).
- `diff-q4-rerun/` — baseline rerun tree vs its base `a1cbadf` (implementer Qwen4).
- `diff-38/` — implementer-swap tree vs `398d74d` (implementer Qwen3.8).
- `diff-38-p0/` — clean implementer cell from frozen `plan-p0` vs `398d74d` (parent+implementer
  Qwen3.8, reviewers Qwen4), with both review rounds, closures, report and retro frozen alongside
  the diff.
- `diff-muse-p0/` — all-Muse-Ember loop from frozen `plan-p0` vs `398d74d` (headless stages via
  OpenCode; planner frozen), with both reviews, both closures, and its retro frozen alongside.
- `diff-q4-p0/` — hardened-harness all-Qwen4 replay from frozen `plan-p0` vs `398d74d`, with both
  reviews, report and retro frozen alongside (see the probe regression note in its manifest).
- `diff-q4-v3/` — v3-harness all-Qwen4 replay from frozen `plan-p0` vs `398d74d`, with both
  reviews, report and retro frozen alongside (see the closure note in its manifest).
- `diff-q4-clean/` — clean all-Qwen4 loop from a fresh plan vs `398d74d`, with both reviews,
  report and retro frozen alongside (see the closure/probe note in its manifest).
- `diff-driver-speed/` — headless-driver v2 replay from frozen `plan-p0` vs `398d74d` (harness
  tools suite per candidate, tier l), with both reviews, both closures, summary and retro frozen
  alongside (see its manifest for the 23/26 score and the two-leg resume).
- `diff-driver-steady/` — single-leg steady replay from frozen `plan-p0` vs `398d74d` with the
  post-fix driver, with both reviews, both closures, summary and retro frozen alongside (see its
  manifest for per-check durations and the strnum probe failure).

Each `diff.patch` is `git diff <base>..<head>` from the run's clone, generated at freeze time;
manifest hashes verify the files as committed. Known loss: the baseline rerun's plan/review texts
lived only in the shared `/tmp/opencode/qwen-loop/` and were overwritten by the implementer-swap run
before freezing existed — its diff is intact in git, its prose reports survive only in session logs
outside this kit. Freeze-on-complete (plan slice 2) prevents recurrence.

## Harness hardening (2026-12-15, after the cells above)

The retrospective items that changed the harness itself (operator-local `~/.config/opencode/`
agents + `/qwen-loop` command; verified via `debug agents` and probes, no repo diff):

- **Empty-return auto-retry** (command): re-ask same session once, then fresh dispatch ≤2 attempts,
  attempts logged; escalate only after. Exercised in the impl38p0 run (quality reviewer empty →
  re-ask delivered, no human intervention).
- **Captures authoritative** (reviewer prompts): packet captures are cited as execution evidence;
  commands-to-run lists only for genuinely unrun checks.
- **Field-source pinning** (Stage 0 packet + planner prompt): every written field names its exact
  source path; derived fields name source file + extraction rule.
- **Fast-cycle discipline** (Stage 3 dispatch): targeted shard (`SHARD=dm`) for TDD cycles, full
  suite once at task end, outputs captured to files.
- **Exact pre-commit incantation** (Stage 0): slug derived from origin, `--repo <slug>` appended
  for local-path origins (smoke-proved in the replay run's packet).
- **Freeze/replay** (command): per-run directory with append-only `manifest.json` (prompt/input/
  output hashes, model+effort, durations computed from packet epochs — required, null only when
  no timestamps exist); `--from=<baseline-dir>` replays a frozen plan (skips to gate) or diff
  (skips to Stage 4). Smoke-verified against `baselines/plan-p0`: skipped Stages 1–2, presented
  the gate, stopped; manifest hashes matched the frozen artifacts.
- **Reviewer fast-shard execution**: parent prechecks at review time (fast shard + guide +
  named-test greps, commit-stamped `precheck.log`) are primary evidence; reviewers additionally
  may run exactly `SHARD=dm bash scripts/tests/brand.test.sh` (pattern
  `SHARD=dm *bash scripts/tests/brand.test.sh`) when no capture answers — probe-verified: exact
  invocation allowed (53 ok), suffix-chaining, prefix-injection and plain `echo` all denied.
  Reviewers also carry the file-before-verify clause (file candidates before optional checks).
- **Steps cap**: `steps: 20` cell rejected (spec reviewer exhausted budget before filing);
  production `steps: 12` stands.
- **Measured on the replay run**: dm cycles were fast (7.7s) and empty returns needed no human
  escalation, but the parent re-ran the full suite three times (1441s) — hardening gains were spent
  on parent verification, not saved — and its quality closure was parent-verified rather than
  reviewer-dispatched, letting a residual type hole (`radius.sm: "4px"` silently written,
  `4pxpx` in the body) survive to the final tree despite 26/26. Next harness iteration: parent
  suite runs are dm+guide only until Stage 6, and parent verification never substitutes for the
  closure review.

Not done, deliberately: vacuous-assertion test lint (speculative infra, no proven winner — backlog
candidate); headless driver script (only if the bench matrix grows); Inkling implementer cell
(B-473, gated on packet discipline its planner cell did not show).

**Measured on the v3 replay** (the row above): ~38m active vs the v2 replay's ~60m — implementer
stages 819s combined (dm cycles 7.7s), reviews 669s, one empty return (retro, re-ask recovered, no
escalation). The parent stopped one pre-fix full-suite run mid-flight and re-ran once after fixes:
the suite diet works when followed. Closure was *again* parent-verified (the parent's Stage-6 menu
omitted closure dispatches and the operator approved the menu as presented) — but this time the fix
dispatches swept the type class wider than the findings scoped, so both probes pass on the final
tree. Manifest durations for the fix/report entries went negative (parent epoch arithmetic; packet
epochs remain authoritative). Enforcement of the closure checklist, not its wording, is the
remaining gap.

- **Clean run (v3, fresh plan)**: planner defaults still walked into both known traps (weights[0]
  with 400 fallback; empty-string description) — field-source pinning got them *named*, the plan
  review + gate corrected them. Empty first returns: quality reviewer ×1, retro ×1 (both re-ask
  recovered, no escalation). Its retro's top candidates: deliverable-first reviewer prompts
  (findings incrementally to file), ≤2-attempt fresh-session retry in place of same-session re-ask,
  and reviewers granted read-only git/diff access instead of shell-denial dead ends. The
  parent-verified closure pattern is now 3-for-3 in interactive Qwen4-parent runs (v2 replay, v3
  replay, clean) against 0-for-2 in reviewer-closed runs (rerun, impl38p0) — mechanical
  enforcement (driver-side Stage-6 gate) is the remaining fix, not more wording.
- **Driver speed replay (v2 driver)**: harness-owned suite per candidate + scope×risk tiers.
  Agent dispatches fell to 2133s (from 2735s in `diff-driver-p0`: implement 1154s vs 1370s,
  fix 599s vs 1022s) — but harness checks are now visible stages (546s + 541s), so the steady
  stage total is ~3220s against the previous wall of 3249s: **no wall gain on this task**, the
  suite cost moved from inside dispatches to the harness, twice per candidate (pre-review and
  post-fix), where it is at least stamped, timed and reusable by closures. The run also
  regressed on quality for an unrelated reason: the spec reviewer's false major (extra
  refusals "not asked for" — they are in the wider plan/gate) made the fix drop three
  gate-required refusal classes (final tree 23/26, probes pass), and a closure-filed major
  (huge-int overflow) initially vanished from residuals. Both driver bugs behind the
  incidents (bold-markdown validator, unreachable `--from-diff`, invisible closure majors,
  invalid local-origin slug) are fixed with fake-opencode regressions in the same PR.
- **Driver steady replay (single leg, post-fix driver)**: 2870s wall vs `diff-driver-p0`
  3249s (−12%) and vs the speed run's 3220s steady estimate; agent dispatches 1787s (vs
  2735s/2133s), zero retries. Per-check durations settle the duplicate-suite question: the
  fast shard is 4s and guide 0s, while the full tools suite is 535–539s — both prechecks
  (1083s, 38% of wall) are the tools suite, run twice per candidate by design; skipping the
  fast pass would save ~8s/run. Quality: spec minors only (hierarchy + gate preamble held),
  quoting major fixed and closed, but the strnum probe fails again — the finite/type
  validation class surfaced only as a closure-filed major (quality-3), which the loop now
  surfaces as a residual rather than owning. Remaining wall lever on this task is the
  twice-per-candidate full suite (1074s), e.g. sharding it CI-style in parallel.

## Rerunning

Clone asgard at `b70fa8c`, cherry-pick the `SHARD=dm` commit from asgard#68's branch, branch from
there. Then either:

- **Interactive (current harness):** `QWEN_ALIAS=qwen4-35b-a3b scripts/qwen-opencode.sh` (the env
  var is unneeded once ouroboric#147 merges), then `/qwen-loop` with the goal pointing at
  `packet.txt`. Approve the plan gate with the standing amendments used above: chosen singular
  weight required (never a shipped-list entry), description = first prose line under the README
  title (refuse none), every quoted scalar through `json.dumps`, finite-number validation,
  missing carried groups as collected findings, `SHARD=tools` final check.
- **Headless stage replay:** one `scripts/qwen-opencode.sh run --auto` per stage — planner dispatch,
  plan review, one implementer dispatch per task, spec review, quality review, fix dispatches,
  closure reviews — each printing its subagent report verbatim, packets from `packet.txt` and the
  previous stage's files. This was the original run's shape.

Variants: implementer swap = launch the parent session on the other alias (implementers inherit it;
planner/reviewers/retro stay pinned). Planner/reviewer swaps in isolation = dispatch a `general`
subagent on the target-model parent with the agent file's body as its system prompt (the registry
agents pin Qwen4; `general` inherits the session model and its preset effort).

Score any resulting tree with `acceptance.py` and `probe.py` from this folder. A run is comparable
to the table above only if its packet, base and gate amendments match the ones recorded here.
