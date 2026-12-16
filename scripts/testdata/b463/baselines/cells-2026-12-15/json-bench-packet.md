# B-463 reviewer format bench packet — free text vs JSON

Prep only: this packet is prompt text plus protocol. Nothing in it has been run.
No model runs, no repo edits, and no edits under `~/.config/opencode` were made
preparing it. The schema under test is the sibling `schema.json`; the adoption
thresholds are pre-registered in the sibling `notes.md` and repeated in §8 so
they cannot be moved after seeing results.

## 1. Question

On the frozen B-463 diff, do the production local-Qwen reviewers
(`reviewer-spec`, `reviewer-quality`) return the same substance in strict JSON
as in free text, without first-try parse failures, empty returns, or wall-time
cost eating the dispatch's steps budget? This bench compares output format
only. It does not compare models, efforts, or agents.

## 2. Frozen inputs (verify hashes before dispatching; abort on mismatch)

| Input | Value |
| --- | --- |
| Spec material (only spec input any arm sees) | `scripts/testdata/b463/packet.txt`, sha256 `85d8577f9e8cb4a61d8d7fdfc0b7128a0e6253257f5deeef456d248d033b3e69` |
| Recorded results (coder only, never reviewer input) | `scripts/testdata/b463/results.md`, sha256 `bd1801e8b453494cd46612b10ed281690b2f29319a1879aa485ab56804b855e4` |
| Diff under review | `scripts/testdata/b463/baselines/diff-q4-rerun/diff.patch`, sha256 `642f0c4008bea89346f81c7a642f229166ad61786b5992d61097dad0d7815bee`, 473 lines, 5 files (`AGENTS.md`, `docs/3-using/kickstart-guide.md`, `scripts/brand.sh`, `scripts/brand/designmd.py`, `scripts/tests/brand.test.sh`) |
| Diff manifest | `scripts/testdata/b463/baselines/diff-q4-rerun/manifest.json`, sha256 `09fa035c1239ecd3b93151b438029c71468c4c61b8044c0340019692650d177f`; base `a1cbadfb9af58465e923549da5d21d142e508605`, head `3eef77da788eda02ddc61582a3ca00dac372abfc`, producer implementer Qwen4 `low`, planner/reviewers Qwen4 `high` |
| Scorer/probes (adjudication aid for the coder only, never reviewer input) | `scripts/testdata/b463/acceptance.py`, `scripts/testdata/b463/probe.py` |

Two properties of these inputs shape every metric below, and must not be
"fixed" mid-bench:

- `results.md` records the finding sets as severity counts plus a few named
  items (see §6), not verbatim finding lists with ids/files/lines. Overlap is
  therefore coded semantically by a blinded coder, at named-item and
  severity-profile level — never by string match, and never by showing the
  recorded sets to a reviewer.
- `diff-q4-rerun` is the baseline rerun's final scored tree (manifest: head
  includes `fix_round_1`), so defects fixed in that round are already fixed in
  the frozen diff — e.g. the quality major "huge-int overflow / overflow guard
  missing" is already guarded (`OverflowError` handler in
  `scripts/brand/designmd.py`). A finding whose premise is already fixed in
  the frozen diff is coded `already-fixed`, neither a match nor a miss, and
  restating it is not a catch. This makes round-1 overlap on this diff
  indicative, not a literal replay of the pre-fix review.

## 3. Arms and controls

Cells: `reviewer-spec` × {free text, JSON} and `reviewer-quality` ×
{free text, JSON}, 3 repeats per cell, 12 dispatches total. Interleave arms so
server load, thermal state, and load-switches cannot favour one arm; suggested
order (rotate the starting cell each round):

- Round 1: spec-free, quality-JSON, spec-JSON, quality-free
- Round 2: quality-free, spec-JSON, quality-JSON, spec-free
- Round 3: spec-JSON, quality-free, spec-free, quality-JSON

Controls (each is a confound named in `results.md` §Confounds; hold all fixed):

- Same model and effort for every dispatch: the production reviewer agents as
  registered, unmodified except for the output-format block in §4. Do not swap
  in Qwen3.8 (`medium`) — effort presets already differ between the two local
  models, and the isolated Qwen3.8 reviewer bench is a different question.
- Production shell-denied reviewer agents, not `general` subagents: the
  recorded isolated-bench reviewers had shell/probe access that production
  reviewers lack, and part of their edge was tooling. A `general`-subagent
  bench would confound format with probing.
- Same frozen inputs (§2) for every dispatch; the recorded P/Q sets, the
  scorer, and any other arm's output are never shown to a reviewer.
- One model slot at a time, sequential dispatches; log any gate load-switch
  (~30–47s in mixed-model runs) separately from model wall time.
- No schema, prompt, or threshold changes mid-bench. A format retry (§5) may
  only re-emit the same substance; it may not re-review.

## 4. Prompt text

Dispatch each cell with the production agent body for that role (read access
as production gives it; no shell/probe execution), preceded/followed by the
common block and the arm block below. Replace only `<ROLE>`/`<AXIS>` and the
arm block between cells.

### 4.1 Common block (both arms, both roles)

```text
You are <ROLE> on a read-only review. Do not edit any file, open any branch
or pull request, or run shell commands or probes.

Spec material is the B-463 packet (brand.sh design-md DIR). The diff under
review is frozen: diff-q4-rerun, git diff a1cbadf..3eef77d, sha256
642f0c4008bea89346f81c7a642f229166ad61786b5992d61097dad0d7815bee. Judge only
that diff against that packet. Line numbers are 1-based lines in the head-tree
file (the new side of the diff), not diff.patch line numbers. Report only real
defects in proposed code: one defect per finding, with the smallest fix that
closes it. If there are none, report no findings.
```

### 4.2 Free-text arm block

```text
Report in free text. For each finding give, in this order: severity
(blocker|major|minor|nit); file:line; claim (the defect and its evidence);
fix (the smallest change that closes it). Number findings F1, F2, ... in the
order raised. End with exactly one line: "Verdict: pass" if you raise no
finding, otherwise "Verdict: fix-needed". If there are no findings, write
exactly "No findings." followed by "Verdict: pass". Do not return JSON.
```

### 4.3 JSON arm block

```text
Return exactly one JSON object and nothing else: no markdown fence, no prose
before or after, no trailing commentary. It must validate against
schema.json: {"verdict": "pass"|"fix-needed", "findings": [ ... ]} and no
other top-level keys. Each finding has exactly these keys: "id"
("<AXIS>-001", "<AXIS>-002", ... in the order raised), "severity"
("blocker"|"major"|"minor"|"nit"), "file" (repo-relative path), "line"
(integer >= 1, head-tree line), "claim" (defect and evidence), "fix"
(smallest closing change), "status" ("open" for every finding in this first
review). Use "findings": [] and "verdict": "pass" if there are no findings;
use "verdict": "fix-needed" if findings is non-empty. Do not add any other
key to any object.
```

### 4.4 Format-only retry block (JSON arm only, at most once per dispatch)

```text
Your previous return did not validate as the required JSON: <validator error,
one line>. Re-emit the same findings - same ids, severities, files, lines,
claims and fixes, nothing added, nothing removed, no re-review - as one valid
JSON object only, exactly as instructed before.
```

## 5. Execution and recording protocol

Per dispatch: record start time, first-return time, total wall time (including
any retry), steps/tool-turns for the first return and for each retry, token
counts if the server log exposes them, model/effort actually loaded, and any
load-switch seconds. Save the first return verbatim before any retry; retries
never overwrite it.

- Empty first return (no report at all: empty, whitespace-only, or tool-only
  session end) counts as an empty return in both arms. One identical re-ask
  (same prompt re-dispatched) is allowed in both arms, as production pays it;
  record it as a second dispatch attempt linked to the first, and count the
  first return separately in the empty-return metric. A valid empty findings
  result (JSON `"findings": []`, or free text "No findings.") is a successful
  return, never an empty return.
- Invalid-but-substantive JSON first return: record `parse success first try =
  no`, then send §4.4 at most once. Substantive changes made during a retry
  invalidate that dispatch's substance metrics (record it, flag it).
- Validation (JSON arm, applied to the verbatim first return and to the retry):
  parses as JSON; top level is an object with exactly `verdict`, `findings`;
  `verdict` in enum; every finding has exactly the seven required keys with
  `id` matching `^(spec|quality)-[0-9]{3}$`, `severity` in enum, `file`
  non-empty, `line` an integer ≥ 1, `claim`/`fix` non-empty, `status` in enum;
  and the mechanical verdict rule (pass iff no open/reopened finding).
  Free text has no parse metric; its first return is "usable" if the blinded
  coder (§6) can extract severity/file:line/claim/fix per finding and a verdict.

## 6. Recorded P/Q finding sets (from `results.md`) and overlap coding

P = recorded `reviewer-spec` set, Q = recorded `reviewer-quality` set, for the
baseline rerun that produced `diff-q4-rerun` (`results.md` runs table:
spec 0 major / 3 minor / 2 nit; quality 1 major / 2 minor, then closure-round
minors/nits excluded from the round-1 denominator). The isolated Qwen3.8
reviewer bench on the same pre-fix diff (`results.md` §Isolated benches) is a
secondary axis, labelled Bench-38, not part of the production P/Q sets. The
original run's sets (spec 0 major/1 minor; quality 3 major/3 minor/2 nit) are
a different diff and are excluded so the sets are not mixed.

Named/identifiable catalogue (everything else in P/Q is unnamed in
`results.md` and can only be coded at severity-profile level):

| Code | Role | Severity | Substance as recorded | Prod Q4 | Bench-38 |
| --- | --- | --- | --- | --- | --- |
| S-major-1 | spec | major | scale/radius/elevation/spacing refusals unpinned by any test (mutation-proven) | missed | found |
| S-minor-1 | spec | minor | description-value minor | found | found |
| S-minor-2/3 | spec | minor ×2 | unnamed in `results.md` (Bench-38 "missed two Qwen4 minors") | found | missed |
| S-nit-1/2 | spec | nit ×2 | unnamed in `results.md` | found | not recorded |
| Q-major-1 | quality | major | huge-int overflow, overflow guard missing | found | found (matched) |
| Q-major-2 | quality | major | values unasserted | not recorded | found (added) |
| Q-minor-1/2 | quality | minor ×2 | unnamed in `results.md` | found | matched ("and minors") |

Production wall references (not baselines — different diff/model/tooling):
original-run spec 7m51s, quality 4m01s; isolated Bench-38 spec 4m27s,
quality 4m10s.

Blinded coding: extract every return (both arms) into a format-stripped finding
list — severity, file, line, claim, fix; JSON ids dropped, free-text findings
numbered by the coder — then code against the catalogue, coder blind to arm and
to repeat number. A catalogue match requires the same defect in the same
file/subsystem (wording and severity may differ; record any severity delta
separately). Each returned finding is coded exactly once as: `matched`
(catalogue code), `already-fixed` (premise already fixed in the frozen diff;
also applied to catalogue items the coder verifies as fixed there),
`unique-true` (no catalogue match, defect verified real on the frozen diff
against the packet, using `acceptance.py`/`probe.py` only as adjudication
evidence), or `false-positive` (including items the scorer treats as open
choices — description source, refusing a missing chosen weight — unless the
packet actually requires the behaviour claimed). Each catalogue item per role
is coded `recovered` / `missed` / `already-fixed` per arm.

Recording sheet (one row per dispatch attempt; link retries/re-asks):

```text
dispatch_id | round | role (spec|quality) | arm (free|json) | attempt |
model+effort | first_return_wall_s | total_wall_s_incl_retries |
load_switch_s | steps_first (+retry separately) | tokens_first (+retry) |
empty_first (y/n) | first_try_valid (json: y/n; free: usable y/n) |
retries_used | usable_final (y/n) | verdict_raw |
severity_counts (blocker/major/minor/nit) | extracted_findings (coder ref)
```

## 7. Metrics (report per cell and pooled; n = 6 JSON dispatches pooled)

1. Parse success first try (JSON arm; free text reports coder-usable rate
   alongside for symmetry): strict-valid verbatim first returns ÷ JSON
   dispatches attempted, empties in the denominator. Also report usable-after-
   at-most-one-format-retry rate, and validator-error classes seen.
2. Overlap against recorded P/Q: (a) named-item recovery — catalogue items in
   §6 recovered ÷ items not coded `already-fixed`, per role/arm, counting a
   specific named major recovered by an arm when any repeat in that cell
   recovers it, plus per-dispatch recovery rate; (b) severity-profile distance
   — returned blocker/major/minor/nit counts minus recorded P/Q round-1 counts
   (spec 0/0/3/2, quality 0/1/2/0) per role/arm. Report both; (b) never
   overrides (a) where identities are unnamed.
3. Unique catches: findings coded `unique-true` per arm/role (and the
   JSON-only / free-only split across arms), with `false-positive` counts
   beside them. A restated `already-fixed` item is never a unique catch.
4. Empty returns: empty first returns ÷ dispatches attempted, per arm/role;
   valid empty-findings returns counted separately as successes.
5. Wall time: median and range of first-return wall and total wall (retries
   included) per cell and pooled, plus median steps (format-retry steps
   reported separately) and load-switch seconds excluded from model wall.

Secondary (report, not gated): verdict per dispatch; exact severity counts;
any substantive drift between a JSON first return and its format retry.

## 8. Pre-registered decision thresholds (see `notes.md` for the ruling text)

Adopt JSON as the default for both reviewers only if **all** hold over the 12
dispatches: first-try parse ≥ 5/6 JSON and 6/6 usable after ≤1 format-only
retry; blind-coded matched+unique-true pooled JSON ≥ free text with no named
major lost that the free-text arm recovered (per-role guard: neither role
below 2/3 first-try parse, and no role loses a named major its free-text arm
recovered); JSON empty first returns ≤ free-text empty first returns;
median total wall JSON ≤ 1.25 × free text and median steps JSON ≤ free
median + 1. Any failure retains free text for both roles. The frozen diff's
already-fixed items are excluded from recovery denominators per §2/§6.
