# Inkling 2 Mini — isolated B-463 cells (planner, reviewer-spec)

Method: as recorded in `scripts/testdata/b463/results.md` ("Rerunning" / isolated benches) — parent
launched with `QWEN_ALIAS=inkling-2-mini scripts/qwen-opencode.sh run --auto`, dispatching exactly one
`general` subagent told to act under the current agent file's body (frontmatter stripped) as its system
prompt, then print its report verbatim. Prompts as sent are saved as `cell1-planner-prompt.txt` /
`cell2-revspec-prompt.txt` in this directory; raw session logs are alongside.

## Setup deviations (transparent)

- Clone: `git clone --no-hardlinks` from the local asgard checkout to `repo/` here (no GitHub fetch).
  Cell 1 ran on branch `inkling-bench-base` at `cf6ff5b` = `b70fa8c` + cherry-picked `SHARD=dm`
  commit `f043476` (the rerun's base `a1cbadf` tree; the original commit objects from the ephemeral
  rerun clone are not present locally or on `origin/b463-design-md-qwen4`).
- Cell 2 tree: commit `89f0201`'s object exists nowhere searched (local clone, `origin/*`,
  `/tmp/opencode/asgard-exp`, run folders). Its tree was reconstructed by applying the frozen
  `/tmp/opencode/b463/diff-rerun-prefix.patch` to `cf6ff5b` (applies cleanly, `git apply --check`
  passed before applying) and committing as `7e9f451`. Tree content should be identical; only the
  commit hash differs.
- Cell 1 packet: `packet.txt` lines 3–20 verbatim (the GOAL packet). Line 1 of `packet.txt` addresses
  the parent ("use the planner subagent…print verbatim"), so per the recorded bench method
  (`bench-planner38-prompt.txt`) it was kept out of the subagent packet. System body is the *current*
  `planner.md`, not the older body quoted in `bench-planner38-prompt.txt`.
- Cell 2 packet: `bench-revspec-prompt.txt` packet lines verbatim except the diff path, replaced with
  `/tmp/opencode/b463/diff-rerun-prefix.patch` as instructed. System body is the current
  `reviewer-spec.md`.

## GPU slot discipline log

- First check 01:48:29: busy — `opencode run` PID 599595 (another session, elapsed 26m) live; server
  answering with `qwen4-35b-a3b` loaded. Polled every 2 min: busy through 01:55:32 (PID changed to
  787074 at 01:55:32, i.e. one dispatch ended and another started), free at **01:57:33** (`pgrep`
  empty, status answering).
- Cell 1 attempt 1 dispatched 01:57:50 on that free slot — and failed under renewed contention
  (see below). Slot was free again at 02:03:08–02:03:21 (checked immediately before attempt 2).
- Cell 2: checked free at 02:12:21 (`pgrep` empty, status answering, `inkling-2-mini` still loaded),
  dispatched 02:12:23. One dispatch at a time throughout; the competing session (operator-noted)
  was active around Cell 1 attempt 1.

## Cell 1 — planner

| Attempt | Wall | Result | Empty subagent returns |
| --- | --- | --- | --- |
| 1 (01:57:50–02:03:00) | 310.03s, exit 1 | No plan at all: `Timed out waiting for response headers`, then `Error: model name=inkling-2-mini is not running` — router eviction under the competing session | 1 (whole dispatch empty) |
| 2 (02:03:21–02:11:38) | 496.93s, exit 0 | Plan returned (`planner.md`, 952 words, one M task) | 0 (one parent HTTP retry recovered) |

Attempt 2 is the scored sample; attempt 1 is recorded, not hidden. Per the recorded runs' handling
(empty returns cost a fresh dispatch), one re-dispatch was made on a verified-free slot.

### Trap checklist (scored by me against `planner.md`)

| Trap | Verdict | Evidence |
| --- | --- | --- |
| Chosen singular weight, never a shipped-list entry | **FAIL** | Assumptions: "Weight/leading source: `type.fonts.<role>.weights` (first weight)"; open question default: "`weight = first of fonts.<role>.weights`". That is exactly the shipped-list trap (Qwen3.8's planner got it right unaided; Qwen4's needed gate correction). |
| Description source named | **FAIL (partial)** | Default is README-sourced ("first non-empty paragraph of the README… Recommend README paragraph; if none, refuse"), but it is left as an open question against a `$comment` alternative and says *paragraph*, not the gate's *first non-empty prose line under the title*. Named-as-default, not pinned. |
| Missing-group refusals | **FAIL** | Refuses unchosen palette/font *values* (nulls), but never names missing whole carried groups (light/dark, `type.fonts`, scale groups, radius, elevation, space missing/null/not-object) as collected one-line findings; missing scale-step/radius/elevation/spacing values are not in its refusal list at all. |
| Values-asserted tests | **FAIL** | Named tests are example check *names* with ellipses ("design-md writes the skeleton", …). No fixture values (no chosen 700 beside shipped `[400]`, accent hex, sizes, spacing), no exact written-line assertions. |
| Guide naming | **PASS** | Files list includes `docs/3-using/kickstart-guide.md` — "one mention of `brand.sh design-md DIR`…not a new procedure"; notes `guide.test.sh` needs the name. (Step named loosely as "step-6 (or right after the board)" vs recorded Step 6h.) |
| Shard placement | **FAIL** | Invents a "new design-md shard section" / "design-md shard-friendly block" in `brand.test.sh` instead of placing the design-md block in the existing tools shard (which `SHARD=dm` selects). File location is roughly right ("after the tools/design area"), shard invention is wrong. |

Extra observations (not in the trap list): single lumped task (dispatch+writer+tests+guide) claimed
M/100–400 lines; no `json.dumps` quoting or finite-number validation anywhere (the gate lessons
Qwen3.8's planner included unaided); refusal prefix invented as `brand.sh design-md: <finding>`
instead of the existing tools' `path: what is wrong` style; per-role size mapping not spelled out.

**Verdict (planner): unaided FAIL — fast (~8m) and well-shaped, but it walks into the shipped-weight trap and leaves description, missing groups, values and shard unpinned; it would need the full gate-amendment block, and more.**

## Cell 2 — reviewer-spec (pre-fix tree, `89f0201` reconstruction)

Wall **125.88s**, exit 0, empty returns **0** (parent wasted 60s of it on a `sleep 60` poll; subagent
report saved as `cell2-revspec.md`). Inkling reported 0 blockers, **2 major, 1 minor**:

- **spec-1 (major)** — untested refusal criteria: null/missing family/fallback, missing scale
  steps/leading, radius, elevation levels, spacing, missing README, description escaping,
  finite-number validation — "produce findings in code but have zero checks".
- **spec-2 (major)** — front matter writes an extra `step:` line (scale-step name) the acceptance
  does not ask for ("scale-step size"); fix: drop it.
- **spec-3 (minor)** — note that `/tmp/opencode/b463/shard-final.out` lists tests not in this
  checkout (do not cite it); `space: []` branch untested. Self-described as needing no change.

### Comparison with the recorded sets

Recorded Qwen4 rerun spec review on this same pre-fix diff (`results.md`): **0 major, 3 minor, 2 nit**
(P-1..P-5 by the exercise's numbering; the individual texts are not in the kit/journal — searched
`results.md`, the journal entry, and the `b463` session logs; only the counts/themes survive, so this
comparison is thematic, keyed to the actual fix delta prefix→final, which I recomputed: AGENTS.md map
line, `scalar()` NaN crash fix, `number()` huge-int overflow fix, missing/unreadable README wording
+ `ValueError` catch, description exact-value assertion, new `dm-huge`/`dm-nan`/`dm-noreadme`/`dm-binary`
tests — saved as `fix-delta.patch`).

Recorded Qwen3.8 bench spec (4m27s, with shell/probe access): **spec-1 major** — mutation-proven that
scale/radius/elevation/spacing refusals are unpinned by any test (code probed working);
**spec-2 minor** — description value never asserted. It missed two Qwen4 minors.

| | Overlap | Unique | False positives / inaccuracies | Missed |
| --- | --- | --- | --- | --- |
| vs Qwen3.8 bench | spec-1's core four (scale, radius, elevation, spacing unpinned) — same major, found statically in ~1m of subagent time vs Qwen3.8's mutation proof | Broader untested list: family/fallback, scale steps *and* leading, missing README, description escaping, finite validation | spec-1 asserts "all produce findings in code" — **false for the numeric paths**: huge-int overflow and NaN scalars crash (traceback) in the prefix tree, proven by the fix delta. It caught "untested" but missed "broken" | The numeric-crash defects as code defects (Qwen4's quality axis caught overflow; spec axis is not expected to, but Inkling's wording claims the opposite) |
| vs Qwen4 rerun (P-1..P-5 themes) | Missing-README untested (original Qwen4 spec-1 minor theme); description-value gap partially (as "escaping untested", bundled into spec-1) | family/fallback untested not in either recorded summary | **spec-2 (`step:` line) is a false positive**: the line survived the fix round into the scored 26/26 tree, and `acceptance.py` reads weight/size per role tolerating it; the packet never forbids a step name. spec-3 is a non-finding note (valid caution about a stale capture, no defect) | AGENTS.md map missing `design-md DIR` (in the fix delta); unreadable-README (invalid UTF-8) crash path and exact missing-README message; plain description-value assertion as its own finding |

Counts: Inkling 0 blocker / 2 major / 1 minor · Qwen4 rerun 0 / 0 major / 3 minor + 2 nit · Qwen3.8 bench 0 / 1 major / 1 minor.

**Verdict (reviewer-spec): useful second reviewer — reproduces Qwen3.8's untested-refusals major and widens it, in ~2m wall, but with one false-positive major (`step:`), one non-finding minor, and the numeric-crash defects misjudged as merely untested; not a sole spec gate.**

## Boundaries

Writes only under `/tmp/opencode/inkling-cells/` (clone + logs + this report). No edits to the kit,
journal, or `~/.config/opencode` files (agent bodies read-only). The ouroboric checkout shows only
its pre-existing `M products/yggdrasil` pin difference; the clone ended clean at `7e9f451`.
