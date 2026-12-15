# B-463 Stage 7 retro (report-only) — local-model loop 20261215-1616-b463

Reviewer: retro subagent (local Qwen), session ses_d85902d59ffe5mkDzwHtzeJm2X, attempt 2 (attempt 1 returned empty).
Report-only per loop rules: no retro candidate implemented in this session.

**Where the time went (agent time, gate user-wait excluded).** Packet epochs give ~2663 s wall
(1797347808 → retro start 1797350471), ~2500 s agent time: packet 101 s, T001 361 s, T002 458 s,
spec review 337 s, quality review 332 s, both fix rounds ≈302 s (1797349553→1797349855), Stage 6
(full suite + report + manual acceptance) ≈616 s (1797349855→1797350471). No single stage dominates,
but the two review stages each carried a wasted empty attempt, and Stage 6 was preceded by a killed
pre-fix suite run.

## Candidates (severity order)

**1. Reviewer dispatches returned empty on attempt 1 — both of them.**
*Category: tool economy.* Evidence: manifest.json `4-spec-review`/`4-quality-review` both
`"attempts": 2`, note "attempt 1 returned empty"; packet.txt:85,87. The spec attempt-1 empty alone
cost 251 s (stage4 start 1797348921 → re-ask 1797349172). 2 of 2 reviewer dispatches needed a re-ask.
*Smallest change:* one line appended to the reviewer dispatch prompt: "Your final message must
contain the report; if you cannot produce it, state why — never return empty." Keep the existing
re-ask-once protocol as the fallback (it worked both times).
*Expected effect:* removes a ~4 min per-review dead round trip when it prevents empties; at worst
makes the retry explicit rather than discovered.

**2. `check-standards` is dark in every local replay checkout — a real check that never runs.**
*Category: automated checks.* Evidence: it failed on all four pre-commit captures
(`t001-precommit.log`, `t002-precommit.log`, `t005-precommit.log`, `t005b-precommit.log`); manifest
T001/T002/5 notes "fails environmentally… identical on clean tree"; `.pre-commit-config.yaml:31-35`
passes only `--root ouroboric-dev/ouroboric`; the hook derives the checked repo only from
`$GITHUB_REPOSITORY` or a GitHub-URL origin, and this checkout's origin is a local path
(packet.txt:31-36, 81).
*Smallest change:* harness env — export `GITHUB_REPOSITORY=ouroboric-dev/asgard` when invoking
pre-commit in replay checkouts (one line in the packet's check-commands section / harness setup). No
repo file touched. Alternative for the human: add `--repo ouroboric-dev/asgard` to the hook args,
but that hardcodes the slug in the config.
*Expected effect:* re-enables a standards check that has been failing-and-excused every run; removes
four investigation cycles. **Verification needed:** I cannot run it — parent should confirm with
`GITHUB_REPOSITORY=ouroboric-dev/asgard test-venv/bin/pre-commit run --files scripts/brand/designmd.py`
on a clean tree.

**3. A full suite was started before the fixer and had to be killed — wasted by design.**
*Category: automated checks / tool economy.* Evidence: packet.txt:89 "full-suite run against a5f10a8
started but STOPPED before the fix (would race the fixer's edits…); Suite re-runs after Stage 5." Any
pre-fix full-suite result is obsolete once Stage 5 edits code, and the per-commit green was already
established with the 9 s dm shard + guide test (manifest T001/T002 notes "parent verified dm shard…
exit=0").
*Smallest change:* harness rule — never start a full `scripts/tests/*.test.sh` run while an editing
subagent may be dispatched; run the full suite exactly once, after the final fix round, and use
`SHARD=dm` (~9 s, brand.test.sh:13-16) for intermediate green checks.
*Expected effect:* eliminates the wasted partial suite and the race-window risk (nondeterministic
failures from edits landing mid-suite).

**4. Same-class test gaps forced a second fix round — make the reviewer sweep the class once.**
*Category: prompts/packets (reviewer-prompt rule, judgement call).* Evidence: spec-review.md:50,53 —
all four findings are "inherited from the packet's named-test list… the gap is in the packet's test
spec, not a deviation by the implementer"; then manifest `5-fixes` note "Residual flagged: palette
scalars still hand-quoted; weight not type-checked → follow-up dispatched," closing only in `290e4dd`
(+36/−1). Two rounds instead of one.
*Smallest change:* add to the quality-reviewer prompt: "When filing a test-pinning gap, sweep the
diff for other instances of the same class (null-vs-missing variants, untype-checked fields,
unescaped interpolation) and list them all in that one finding." The fixer's discipline of flagging
rather than silently fixing was correct — the waste is the second dispatch, not the flag.
*Expected effect:* one fixer round + one parent verification cycle saved per run (~2–5 min), and fewer
residual same-class holes shipped-then-patched.

**5. Manifest `duration_s` is negative for the last three stages — timing evidence unusable.**
*Category: manifest/evidence tooling.* Evidence: manifest.json `5-fixes` −35, `5-fixes-followup`
−366, `6-report` −650, while stages 0–4 carry plausible positives. I had to re-derive stage5 (≈302 s)
and stage6 (≈616 s) from packet.txt epochs to write this report.
*Smallest change:* fix the duration computation in the manifest-append step (the sign/anchor is wrong
for stages appended after the follow-up); for this run, correct the three values from the packet
epochs.
*Expected effect:* the manifest's timing column becomes trustworthy for the next retrospective
without epoch archaeology.

## Smaller item (not ranked, no candidate)

Navigation: `company-checks.test.sh:9` hardcodes `BASE_CI="$HERE/../../../ouroboric/scripts/templates/ci"`
(ci.yml:28-32 checks ouroboric out beside asgard "as in the tree"). The `/tmp/opencode/ouroboric`
symlink satisfied it this run and persists in the pre-approved `/tmp/opencode`, so no run-time cost
recurred — but no packet documents the prerequisite. If the harness regenerates packets, one line in
the check-commands section ("ensure `/tmp/opencode/ouroboric` exists") would make it explicit. I did
not rank it because the environment already carries the fix.

## Worked well — keep

- **`SHARD=dm` fast shard** (brand.test.sh:13-16, ~9 s): made every TDD cycle cheap; red-first
  captured at each stage (`t001-red` 7 FAIL, `t002-red` 14 FAIL, `t005-red` 3 FAIL, `t005b-red` 2
  FAIL), green at 34/34 (`t005b-dm.log`). This is the single best environment feature of the run.
- **Capture form** `cmd >file 2>&1; echo exit=$?` + grep-FAIL-from-capture, never blind re-run
  (packet.txt:48): all 12 suite captures exit=0, no re-runs spent.
- **Gate-block-as-is approval** (163 s incl. user wait): no plan amendments; spec-review verified
  every gate-block override landed (singular `weight`, spacing-only Layout, pinned usage message).
- **Re-ask-same-session on empty returns**: produced both review reports on attempt 2 — keep as
  fallback, prevent via candidate 1.
- **Manual brand-copy acceptance done end-to-end as PR evidence**
  (`t006-brand-copy-acceptance.log`): the only check on the external reader contract; worked.

## Model limits (named, nothing proposed)

- The local model returned empty final messages on 2 of 2 reviewer dispatches — a model/runtime
  limit; the re-ask protocol mitigated it.
- The implementer faithfully coded to the plan's named-test list and did not probe untested refusal
  variants (null-vs-missing, type checks) on its own — the gaps were inherited, not deviations
  (spec-review.md:50,53); candidate 4 is the environment-side mitigation.

## Verification the parent should run (I cannot run checks)

1. `GITHUB_REPOSITORY=ouroboric-dev/asgard test-venv/bin/pre-commit run --files scripts/brand/designmd.py`
   on a clean tree — confirms candidate 2's fix actually re-enables the hook.
2. Re-derive the three negative manifest durations from packet epochs (stage5 ≈302 s, stage6 ≈616 s)
   to confirm candidate 5's diagnosis before fixing the append tool.

## Parent verification (after receiving the report)

1. **Candidate 2 confirmed**: ran the exact command on the clean tree at `290e4dd` —
   `GITHUB_REPOSITORY=ouroboric-dev/asgard test-venv/bin/pre-commit run --files scripts/brand/designmd.py`
   → **check-standards Passed, exit=0** (`t007-verify-check-standards.log`). The env-var fix
   re-enables the hook; no repo change needed.
2. Candidate 5 diagnosis confirmed by inspection: the parent's manifest-append snippets subtracted a
   growing list of stage offsets from a fixed base epoch, going negative once the accumulated
   offsets exceeded the stage's own end time. Not corrected here — the manifest is append-only and
   the retro is report-only; the packet epochs (which the retro used) remain the source of truth.