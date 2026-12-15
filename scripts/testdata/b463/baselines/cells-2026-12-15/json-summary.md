# B-463 reviewer format bench — results (free text vs strict JSON)

Executed 2026-12-15 per `/tmp/opencode/json-findings/bench-packet.md` (not redesigned),
against the pre-registered decision rule in `/tmp/opencode/json-findings/notes.md`.
12 dispatches: 3 repeats × {reviewer-spec, reviewer-quality} × {free text, JSON},
production shell-denied reviewer agents, frozen `diff-q4-rerun` inputs, one dispatch
at a time under GPU-slot discipline.

## Verdict

**Retain free-text reporting for both reviewers. Do not adopt strict JSON.**
Condition 2 (substance) fails; conditions 1, 3 and 4 pass. Per notes.md, a retest
requires a new bench, not a repair of this one.

Pre-registered rule (notes.md, verbatim in substance): adopt strict JSON only if every
condition holds — (1) parse: ≥5/6 JSON first-try strict-valid and neither role below
2/3, and 6/6 usable after ≤1 format-only retry, no dispatch lost solely to format;
(2) substance: pooled blind-coded `matched + unique-true` JSON ≥ free text, and JSON
loses no named major (already-fixed-in-frozen-diff excluded) that free text recovered,
in either role; (3) empties: JSON empty first returns ≤ free-text empty first returns;
(4) cost: median total wall JSON ≤ 1.25× free-text median and median steps JSON ≤ free
median + 1. Any failure retains free text for both reviewers.

| Condition | Result | Evidence |
| --- | --- | --- |
| 1 Parse | **PASS** | JSON first-try strict-valid 6/6 (spec 3/3, quality 3/3); usable after ≤1 retry 6/6; 0 retries used; no validator errors; no dispatch lost to format |
| 2 Substance | **FAIL** | Pooled matched+unique-true: JSON 4 < free 8. Named major Q-major-2 (values unasserted) recovered by quality-free (1/3 repeats) and lost by quality-JSON (0/3). S-major-1 recovered by both spec arms |
| 3 Empties | **PASS** | Empty first returns: JSON 0/6, free 0/6. Valid empty-findings returns (d02 quality-JSON, d06 spec-JSON) counted as successes, not empties |
| 4 Cost | **PASS** | Median total wall: JSON 129.1 s ≤ 1.25 × free 169.3 s (ratio 0.76). Median steps: JSON 2 ≤ free 4.5 + 1 |

## Frozen inputs (verified before dispatch, abort-on-mismatch honoured)

All four sha256 matched bench-packet §2 exactly: `packet.txt`
`85d8577f…b3e69`, `results.md` `bd1801e8…55e4`, `diff.patch` `642f0c40…bee`
(473 lines, 5 files), `manifest.json` `09fa035c…77f` (base `a1cbadf…`, head
`3eef77d…`). No frozen baseline was edited; no repo file and no
`~/.config/opencode` file was edited by this bench (see `git status` note below).

## Execution

- Agents: production `reviewer-spec` / `reviewer-quality` from
  `~/.config/opencode/agents/` (shell-denied except `git diff/status/log`, edit and
  subagent denied, `steps: 12`), model `qwen-local/qwen4-35b-a3b#high` in every
  dispatch (session exports). No `general` subagents, no Qwen3.8 swap.
- Dispatches via `opencode run --agent <role> --format json --auto` with the §4.1
  common block, an identical locator paragraph (packet/diff file paths; results,
  acceptance and probe files excluded from reviewer input), and the §4.2/§4.3 arm
  block. Prompts verbatim in `prompts/` (index in `prompts/index.tsv`).
- Order (§3 interleaving): R1 spec-free, quality-JSON, spec-JSON, quality-free;
  R2 quality-free, spec-JSON, quality-JSON, spec-free; R3 spec-JSON, quality-free,
  spec-free, quality-JSON.
- Extraction rule (fixed before coding, `extract_validate.py`): the first return is
  the text of the last text-bearing assistant message in the `--format json` event
  stream; all text messages are preserved in `extracted/*-all-texts.txt`.
- Slot discipline: before each dispatch the runner checked for other `opencode run`
  processes and waited 2 min at a time (`slot-wait.log`). Waits: d01 240 s, d03 840 s,
  d05 960 s, all others 0 s; never blocked (all waits < 30 min). One dispatch at a
  time; load-switch seconds 0 observed in every dispatch (single loaded model,
  all-Qwen4). Total model wall across the 12 dispatches: 1983.0 s.
- Retries: none used. Every JSON first return validated, every free-text first
  return was coder-usable, and there were no empty first returns, so neither the §4.4
  format retry nor the §5 empty re-ask was triggered. Raw event streams for every
  attempt are saved unoverwritten under `raw/` with `.meta.json` timings and session
  exports.

## Per-dispatch record (see `recording-sheet.tsv` for the full sheet)

| dispatch | arm | wall s | steps | tokens in/out (cache-read) | empty first | first-try valid / usable | verdict (raw) | returned severity (B/M/m/n) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| d01-r1-spec-free | free | 198.0 | 4 | 31100/26982 (77347) | n | usable y | fix-needed | 0/2/0/0 |
| d02-r1-quality-json | json | 173.0 | 2 | 25986/21717 (15094) | n | valid y | pass | 0/0/0/0 |
| d03-r1-spec-json | json | 290.1 | 3 | 30706/31017 (45810) | n | valid y | fix-needed | 0/1/1/0 |
| d04-r1-quality-free | free | 168.5 | 3 | 38010/21854 (41093) | n | usable y | fix-needed | 0/1/0/0 |
| d05-r2-quality-free | free | 170.2 | 7 | 29521/23285 (194408) | n | usable y | fix-needed | 1/0/0/0 |
| d06-r2-spec-json | json | 93.0 | 6 | 28152/11362 (110227) | n | valid y | pass | 0/0/0/0 |
| d07-r2-quality-json | json | 67.5 | 2 | 25986/9013 (15072) | n | valid y | fix-needed | 1/0/0/0 |
| d08-r2-spec-free | free | 258.7 | 7 | 18231/36539 (198584) | n | usable y | fix-needed | 0/1/1/0 |
| d09-r3-spec-json | json | 132.8 | 2 | 25833/17095 (14915) | n | valid y | fix-needed | 0/1/0/0 |
| d10-r3-quality-free | free | 145.3 | 5 | 14753/19839 (125554) | n | usable y | fix-needed | 1/1/2/0 |
| d11-r3-spec-free | free | 160.6 | 3 | 30552/20189 (44161) | n | usable y | fix-needed | 0/0/1/0 |
| d12-r3-quality-json | json | 125.4 | 2 | 26027/17271 (15121) | n | valid y | fix-needed | 1/0/0/0 |

Load-switch 0 s and retry steps/tokens 0 for every row. Reasoning-token counts in
the event stream were 0 (not exposed separately; input/output/cache are as recorded).

## Metrics (bench-packet §7)

### 1. Parse / usable

- JSON strict-valid first try: **6/6 pooled** (spec-JSON 3/3, quality-JSON 3/3);
  validator-error classes seen: none. Validation applied §5 exactly (parse, exact
  top-level keys, exact 7 finding keys, id pattern, severity/status enums, integer
  line ≥ 1, mechanical verdict rule) to the verbatim extracted return of every JSON
  dispatch (`parse/*.json`, `validator_errors: []` throughout).
- Usable after ≤1 format-only retry: **6/6** (no retry needed on any dispatch).
- Free-text coder-usable first returns: **6/6** (severity, file:line, claim, fix and
  verdict extractable from every free-text return).

### 2. Overlap against recorded P/Q (blind-coded, §6)

Catalogue denominators exclude already-fixed items: **Q-major-1 (huge-int overflow
guard missing) is already-fixed in the frozen diff** (OverflowError handler in
`designmd.py` plus the `dm-huge` test) and no return restated it as a missing guard
(0 findings coded `already-fixed`). Named-item recovery (any repeat in the cell
recovers; per-dispatch rates in `metrics.json`):

| Catalogue item | spec-free | spec-JSON | quality-free | quality-JSON |
| --- | --- | --- | --- | --- |
| S-major-1 scale/radius/elevation/spacing refusals unpinned (major) | recovered, 2/3 (elevation aspect) | recovered, 1/3 (elevation aspect) | n/a | n/a |
| S-minor-1 description-value (minor) | missed, 0/3 | missed, 0/3 | n/a | n/a |
| Q-major-1 overflow guard (major) | — already-fixed, excluded — | | | |
| Q-major-2 values unasserted (major) | n/a | n/a | **recovered, 1/3** | **missed, 0/3** |

Elevation findings were coded `matched` to S-major-1 for the elevation aspect of
that bundle (same test file, same refusals-unpinned defect; severity major = major,
no delta); the scale/radius/spacing aspects were not separately re-proven by any
return, and that limitation is recorded per-finding in `coding/blinded-coding.tsv`.

Severity-profile distance (returned pooled counts minus recorded round-1 P/Q:
spec 0/0/3/2, quality 0/1/2/0; reported per §7.2b, never overriding named items):

| Cell | Returned B/M/m/n | Distance vs recorded |
| --- | --- | --- |
| spec-free | 0/3/2/0 | 0/+3/−1/−2 |
| spec-JSON | 0/2/1/0 | 0/+2/−2/−2 |
| quality-free | 1/2/2/0 | +1/+1/0/0 |
| quality-JSON | 2/0/0/0 | +2/−1/−2/0 |

### 3. Unique catches and false positives (blind-coded)

15 findings extracted in total (free 10, JSON 5). Pooled:

- free text: matched 3, unique-true 5 → **matched+unique 8**; false-positive 2.
- JSON: matched 1, unique-true 3 → **matched+unique 4**; false-positive 1.

Per cell: spec-free matched 2 / unique 1 / FP 2; spec-JSON 1/1/1; quality-free 1/4/0;
quality-JSON 0/2/0. Highlights: the operator-path comment finding (absolute
`/home/<operator>/…` path committed in the frozen diff's test comment) was raised in
both arms (free 2×, JSON 3×) and coded unique-true on the governing invariant-9 basis
the production reviewer bodies instruct reviewers to apply — see sensitivity note.
Free-text-only substance: Q-major-2 values-unasserted (quality, d04), the spec
front-matter-inner-shape finding (d01), and d10's "is null" diagnostic-wording and
tokens-`OSError` findings. JSON-only substance: none beyond the shared operator-path
and elevation findings. False positives: both SHARD=dm findings (premise contradicted
by the recorded `SHARD=dm` fast-path base; one return itself hedged it could not be
settled from the diff) and the "extra `size:` field" finding (the acceptance scorer
expects `size` to carry the scale-step value). No format retry occurred, so there is
no first-vs-retry substance drift to report.

### 4. Empty returns

Empty first returns 0/6 in both arms and both roles. The two valid
empty-findings returns (d02, d06, both JSON `findings: []` / verdict pass) are
successes and are counted separately from empties, per §5/§7.4.

### 5. Wall time and steps

| Cell | Wall median s (range) | Steps median (range) |
| --- | --- | --- |
| spec-free | 198.0 (160.6–258.7) | 4 (3–7) |
| spec-JSON | 132.8 (93.0–290.1) | 3 (2–6) |
| quality-free | 168.5 (145.3–170.2) | 5 (3–7) |
| quality-JSON | 125.4 (67.5–173.0) | 2 (2–2) |
| **Pooled JSON** | **129.1 (67.5–290.1)** | **2 (2–6)** |
| **Pooled free** | **169.3 (145.3–258.7)** | **4.5 (3–7)** |

Total wall includes retries (none). Load-switch seconds 0 throughout, excluded as
none observed. JSON was cheaper on this bench — driven by two valid pass returns and
single-finding quality returns — but it returned less substance (§7.2), which is the
gated trade the decision rule refuses.

## Coding method and limitations

- Blinding: all 15 extracted findings (severity, file:line as returned, coder
  claim/fix paraphrase; JSON ids dropped, free-text numbered by the coder) were
  shuffled (seed 463) into `coding/blinded.md` (B01–B15) with arm, dispatch and
  repeat withheld. Coding decisions were written against the §6 catalogue in
  `coding/blinded-coding.tsv` before unblinding to `coding/unblinded.tsv`.
  Limitation, stated plainly: the coder was the executor (no independent coder was
  dispatched, to preserve the one-slot discipline), so blinding was procedural
  (format-stripped, shuffled, decisions recorded pre-unblind), not independent.
- Verification per finding used the frozen diff itself, with `acceptance.py` /
  `probe.py` as adjudication evidence only (e.g. scorer expects typography `size`;
  `dm-huge`/`dm-nan` cases show the "is null" wording), and `results.md` solely as
  the catalogue/scorer source it is in §6 (e.g. the recorded `SHARD=dm` base).
- Sensitivity: if the five operator-path findings are recoded false-positive under a
  strict packet-only reading, pooled matched+unique becomes JSON 1 vs free 6 — still
  a substance failure, and the Q-major-2 guard still fails. The verdict does not
  depend on that coding choice.
- Returned line numbers were coded as returned; two free-text returns gave
  patch-side/approximate lines (noted per-finding). Substance matching required the
  same defect in the same file/subsystem, per §6.

## Files in this folder

`prompts/` (12 prompts + index), `raw/` (per-dispatch `.jsonl` event streams,
`.stderr.txt`, `.meta.json`, session exports), `extracted/` (verbatim first returns
+ all-texts audit), `parse/` (per-dispatch parse/validation JSON),
`coding/` (blinded list + coding, blind mapping, unblinded table),
`recording-sheet.tsv` (§6 sheet), `metrics.json` (all §7 numbers and the four
condition results), `slot-wait.log`, and the runner/validator/aggregator scripts
(`run_dispatch.py`, `extract_validate.py`, `make_prompts.py`, `make_blinded.py`,
`aggregate.py`) that reproduce every number above from the raw files.

Git working tree: this bench edited no repo files; `git status` shows only the
pre-existing `products/yggdrasil` submodule modification present before the bench
started.
