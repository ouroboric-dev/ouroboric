# Retrospective — run 20261215-2101-drive (`brand.sh design-md`, asgard-drive2)

**Run shape.** Agent time ≈ 3,145 s over 10 attempts (wall 21:08–21:54, ~46 min). Time went to: 5-fix-round1 **1022 s** (single largest stage, ~33% — fixed quality-1/quality-2 plus the spec-1 re-stamp bookkeeping), task-02 954 s, task-01 416 s, reviewers 240 s total. Retry overhead was **513 s (~16%)**: 4-review-spec attempt 1 (318 s, invalid — hit max steps) and retro attempts 1–2 (123 s invalid + 72 s empty). Outcome was clean: 0 open blockers/majors, full suite green (1169 ok) at `a46ca9e`, diff confined to the 4 planned files. The waste is in retries and evidence bookkeeping, not in the build.

## Environment fixes (candidates, severity order)

**1. Reviewers are shell-denied; one burned 318 s hitting max steps against that denial.**
Category: automated checks / information access.
Evidence: both reviewers state it — quality-review.md: "The shell was denied in this session, so I could not re-run the check at 254e7d3"; spec-review.md: "I was unable to run the fallback fast check myself — shell permission was denied." `4-review-spec.attempt1.jsonl` shows a `shell` call returning "Permission denied: shell" and the attempt ending "Maximum steps for this agent have been reached; tool calls are now disabled" — 318 s marked invalid, while attempt 2 (packet-only) took 74 s.
Smallest change: either allow reviewer agents read-only shell scoped to `SHARD=dm bash scripts/tests/brand.test.sh` and `guide.test.sh`, or have the driver run both checks **at the review HEAD** and add the stamped capture to the reviewers' packet inputs (the manifest already wires `precheck.log` as an input).
Expected saving: removes the 318 s invalid attempt and the recurring "I could not re-run" caveat; makes the fast check actually verifiable by the stage that depends on it.

**2. `precheck.log` is stamped with the base commit, and every consumer pays for it.**
Category: information access.
Evidence: `precheck.log:1` reads `HEAD 398d74d…` — the base, not the reviewed `254e7d3`. Both reviewers had to flag it independently (spec-1 minor; quality-review evidence note), and the fix round absorbed the bookkeeping: fix1-report.md "all stamped HEAD at capture time — the spec-1 bookkeeping fix."
Smallest change: one line in the precheck capture step — `git rev-parse HEAD` at capture time instead of the pre-task ref.
Expected saving: eliminates a finding class both reviewers spend effort on and keeps evidence bookkeeping out of the 1022 s fix stage.

**3. The `check-standards` pre-commit hook fails environmentally on local-remote checkouts, and two build agents re-diagnosed it from scratch.**
Category: automated checks.
Evidence: task-02-report.md: "check-standards fails environmentally — it fails identically on the clean stashed tree because origin is a local path, not OWNER/NAME (verified against a stashed clean tree)"; fix1-report.md repeats the diagnosis and the workaround ("run manually with `--repo ouroboric-dev/asgard` it reports ok"). Same conclusion derived twice in one run.
Smallest change: make the hook tolerate a non-`OWNER/NAME` origin, or add one line to the run packet: "check-standards fails locally because origin is a local path; verify with `--repo ouroboric-dev/asgard`."
Expected saving: each build agent skips the stash-and-rerun diagnosis; the packet carries the fact instead of it being re-derived per stage.

**4. `criteria.txt` ships empty as a spec-review input.**
Category: information access.
Evidence: `criteria.txt` is 0 lines (manifest sha256 `e3b0c44…` = empty string) yet is listed as the first input of 4-review-spec; spec-review.md notes "task-01.md and task-02.md (criteria.txt was empty)" — the reviewer re-derived acceptance criteria from plan.md/task files/gate preamble.
Smallest change: driver populates `criteria.txt` from the plan's acceptance-criteria checkboxes (they exist verbatim in plan.md), or drops the file from inputs when empty rather than passing an empty file.
Expected saving: spec review starts from the criteria instead of reconstructing them; cheaper first attempt.

**5. The retro stage took 3 attempts (~195 s wasted) and its failures are not in the summary table.**
Category: tool economy.
Evidence: attempt-log.md lines 9–10 — retro attempt 1 invalid (123 s, 93 chars), attempt 2 empty (72 s, 0 chars); `7-retro.attempt2.jsonl` shows the attempt also hitting "Permission denied: shell" on an `ls` of the run dir before stalling. The stage table in summary.md/retro-input.md ends at closure-spec-initial, so the retro retries are invisible to whoever reads only the packet.
Smallest change: in the retro (and review) dispatch prompts, state that shell is denied, name read/glob/grep as the tools, and require the final text message to be the complete report; include the retro stage's attempts in the summary table.
Expected saving: ~200 s per run and one fewer retry cycle; the packet then tells the whole story.

## Model limits (named, no proposal)

- qwen4-35b-a3b hit the agent step limit during 4-review-spec attempt 1 and ended retro attempts 1–2 without a final message (93 chars / 0 chars); the harness's retries absorbed this, but the failure mode is model-side.
- task-01 finished with rc=1 and a stale mid-task report ("Next, in order: … Want me to continue with step 1?") even though its commit landed and the driver marked it ok — the final message did not reflect the completed state.