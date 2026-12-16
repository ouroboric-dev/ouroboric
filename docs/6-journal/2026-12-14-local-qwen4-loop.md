---
date: 2026-12-14
tags: [harness, models, review, measurement, local]
status: resolved
post-candidate: yes
evidence: ["https://github.com/ouroboric-dev/asgard/pull/67", "https://github.com/ouroboric-dev/asgard/pull/66", "https://github.com/ouroboric-dev/asgard/pull/68", "https://github.com/ouroboric-dev/yggdrasil/pull/296", "https://github.com/ouroboric-dev/yggdrasil/pull/295"]
---
## Challenge

Implementation with the local Qwen through OpenCode came back subpar: many points flagged at review, on
whole-brief tasks in one long generalist session. The founder's own measurements already pointed at the
causes: Qwen as implementer on a whole brief scored 0.5 against the hosted model's 1.0, its context
reached 91,707 of 102,400 tokens on a single small bug, and the same-model reviewer missed the
implementer's faults. The question: is there a harness — tuned, with a plan/review/implement/review
loop whose reviewers run in clean contexts — that makes the local model good enough, and can it be
measured against the factory's own output rather than asserted?

## Context

The proposed loop already exists as a factory graph (`voluspa/software`): plan, conformance and reuse
reviews, then per task an implementer loop with three axis reviewers (spec, simplicity, quality),
deterministic checks, and gates. The interactive OpenCode setup had none of that: the global config
defined no agents and no reasoning variants (`reasoning: {supported: true}`, no effort list), the
server preset pinned one effort (`low`) for every role, compaction started at 90% full, and tool
output truncated at 16K. Backlog B-463 in asgard — `brand.sh design-md`, one M task with a written
change proposal and a factory-built pull request (#66, one commit, 3 files, +328/−1) already carrying
a bot review — offered a ready baseline with a live history.

## Options

1. **Tune only.** Per-role effort, compaction, output caps; keep one generalist session. Cheapest, but
   leaves the whole-brief failure and the same-context reviewer untouched.
2. **Import a persona agent pack.** Hundreds of specialised personas. For a 35B local model they spend
   context on roleplay and dilute the repository's own rules; the axis checklists that work (spec,
   quality, simplicity) already exist as the Voluspa reviewer prompts.
3. **A thin global harness (chosen).** Three subagents in `~/.config/opencode/agents/` — `planner`
   and `reviewer-spec`/`reviewer-quality` (plus `reviewer-simplicity` for larger work) — adapted from
   the Voluspa prompts: one axis each, read-only, `steps` capped, effort per agent by variant
   (`#high` for plan/spec/quality, `#low` for simplicity; Qwen4 refuses `medium`). Global, not
   per-repo, because the failure recurs in every project run on Qwen; Claude Code's separate config
   tree is untouched (hashes recorded before and after, identical). Compaction buffer 25%, tool output
   51,200 bytes. Every stage is a fresh session; the loop caps at two fix rounds per phase.
4. **Run the factory graph as-is on Qwen4.** Whole graph on one local model: reviewers queue on the
   single slot, packets sized for hosted models crowd 102,400 tokens, and local roles have no per-role
   effort. Deferred as backlog B-471 (yggdrasil#296), gated on this experiment's results.

## Decision

Build option 3, then measure it on B-463 against #66, with the success criterion written before the
run: at most two round-1 code blockers (the baseline's count, excluding its merge conflict), clean
within two fix rounds. Controls for an honest comparison: the implementer gets the spec material only
(the change proposal from yggdrasil#295), never #66's diff, branch or comments; the run starts from
asgard `main` at `b70fa8c` (the baseline branched before #65 and conflicts); and one acceptance scorer
written from the proposal alone — header values against the fixtures' palette, each role's chosen
weight, every refusal class, guide naming, the brand-copy round trip — is run unchanged against both
branches.

## Result

The loop ran in 11 local sessions, about 2h27m of model time (planner and reviewers on Qwen4; the
parent and implementer turns — corrected 2026-12-15, see Provenance correction below — on Qwen3.8):

| Stage | Time | Outcome |
| --- | --- | --- |
| plan | 4m16s | two tasks (S dispatch/refusals, M writer) |
| plan review | 8m29s | 1 blocker, 5 major, 4 minor — gate amended the plan |
| implement T001 | 15m57s | test-first, red seen, committed |
| implement T002 | 46m16s | test-first, 292 lines, committed |
| spec review | 7m51s | 0 blockers, 1 minor (untested missing-README refusal) |
| quality review | 4m01s | 0 blockers, 3 major, 3 minor, 2 nit |
| fix round 1 | 21m41s | all 8 findings, test-first |
| closure reviews | 6m31s + 8m15s | 7/8 quality closed; 1 major + 1 nit new |
| fix round 2 | 16m04s | the 3 remaining findings |
| final quality closure | 2m23s | all closed, no new findings |

The plan review's blocker was the planner's `weight` read from the shipped `weights` list instead of
the role's chosen singular `weight` — the same fault class the factory's first commit shipped and its
review caught as a bug. Two of the quality round's majors were our round-1 commit's real defects,
confirmed by probes after the fact: a string token value crashed the writer with a traceback (and a
partially written file), and a quote in the README title produced invalid YAML front matter. Both
classes were fixed, and the closure round then caught the same escaping class surviving in the colour
and family interpolations — fixed in round 2. Final state: spec and quality reviews clean, the tools
shard green at HEAD by the parent's own run (312 ok, exit 0), `guide.test.sh` and shellcheck clean.

The acceptance scorer, identical on both sides: **this branch 26/26; #66's first commit 21/26; #66's
current head 23/26** (the factory spent its own fix round in between: merge with main, chosen weights,
quoting). Three of the scorer's checks encode choices the proposal leaves open, where the two
implementations legitimately differ and the founder picks: `description` from the README's prose line
with a refusal when there is none (the factory writes a fixed sentence derived from the name), and
refusing a role with no chosen weight (the factory writes on). On the probes the scorer does not
cover, the two converge after one fix round each: quoted title escaped, string radius refused with a
named line and nothing written. Diff size round 1: ours 5 files +576/−3 including 327 test lines, the
guide sentence and the AGENTS.md map (the factory's round-1 guide miss was one of its blockers);
theirs 3 files +328/−1.

### Benchmarks on the same task

The task was then re-run as a bench, with the retrospective's improvements live (the `/qwen-loop`
command, packet-first reviewers, the generated-formats rule, `SHARD=dm`): all-Qwen4 finished in
~72m at 26/26, one fix round — against this entry's ~147m, though plan splits and parents differed.
Isolated swaps on the same diff and packet: Qwen3.8 as reviewer matched Qwen4's major and added a
mutation-proven test-coverage major Qwen4's spec reviewer missed (with the caveat that the bench
reviewers could execute probes the production agents cannot); Qwen3.8 as planner got the chosen-weight
trap right unaided where Qwen4's planner needed the gate. A full loop with Qwen3.8 as implementer
took ~92m (implementer stage 43m vs 26.6m), scored 24/26 — one genuine divergence, sizes emitted as
unit-less ratios instead of scale-step px — and drew zero majors at round 1, its packet having carried
the gate lessons explicitly. Qwen4's preset is also the faster by architecture (MoE ~3B active vs
dense 27B; both entries carry MTP, Qwen4's sets draft depth 2, and the effort presets are `low` vs
`medium` — per-request effort is honoured without reloading, as the agents' variants rely on). The
ideal setup for this task class is therefore all-Qwen4, with a second-model spec review worth its
model-switch cost only on larger tasks. The frozen kit — packet, scorer, probes, every run's numbers
and rerun recipes — is `scripts/testdata/b463/results.md`.

### Provenance correction (2026-12-15)

Freezing the bench baselines (`scripts/testdata/b463/baselines/`) surfaced an error in this entry's
framing: the original run's parent and implementer turns requested the launcher's alias default of
the time (`qwen3.8-27b`, preset `medium`), while only the pinned planner/reviewers ran Qwen4 — the
model server's logs show the two ids spawning in strict alternation, 12 each, through the
implementer sessions. Asgard#67 was therefore implemented by Qwen3.8 under Qwen4 planning and
review, and the table above is a Qwen3.8-implementer sample under a strong orchestrator, not an
all-Qwen4 run. The rerun and the implementer-swap loop that followed were launched with explicit
session aliases and are unaffected. The kit's manifests record the actual producer per stage.

The criterion was met: zero round-1 code blockers (gate: at most two), clean after two fix rounds.
The founder merged the experiment (asgard#67) and closed #66 on 2026-12-14, accepting the three open
choices above as recorded there. A retrospective the same day costed the loop's time — implementers
62m, reviews 37m, fixes 38m, plan stages 13m — and found the test feedback loop, not the server, to
be the tax: every red/green cycle ran the whole tools shard. asgard#68 adds `SHARD=dm` (the design-md
block alone: 146 checks in 8.5s against the full shard's 91s; the full `SHARD=tools` run is unchanged,
312 ok with an identical check list).

## Lessons

- The loop earns its keep at the plan stage, before code exists: the reviewer's one blocker was a
  wrong contract the tests would otherwise have pinned. A reviewer that only reads code would have
  shipped it, as the factory's first commit effectively did.
- Same weights do not mean same judgement, provided the axis is narrow and the output must point at
  `file:line`. Our round-1 faults (traceback crash, broken YAML) were found by the local quality
  reviewer, not by the human. What same-model review cannot do is execute: its shell is denied, so
  closures rest on the parent running the shard — the loop needs a parent that runs checks.
- A bug class fixed in one place recurs in the next: escaping `name`/`description` left the colour
  and family interpolations raw, and only the closure round caught it. Fix rounds should re-audit the
  class, not the instance.
- The cost is wall time, not tokens: one slot means plan, two implementers, four reviews and two
  fixes ran strictly in sequence — 2h27m of model time for one M task against the factory's unknown
  but parallel time. The harness tuning (variants, compaction, output cap) was necessary but never
  sufficient; slicing and the review loop did the work.
- Keep the harness out of the repositories: global OpenCode config serves every project, leaves
  Claude Code untouched, and needs no per-repo `.opencode/`. The factory equivalent (B-471) should
  adopt only the settings this run proved — sequential reviewers, diff-sized packets, per-agent
  effort — when the interactive loop stops changing.
- A bug class caught independently in two implementations is a rule, not luck: hand-quoted YAML
  scalars and unvalidated numbers were found by both reviewers. The global quality reviewer now
  carries that rule explicitly (escape with `json.dumps`; validate finite numbers before formatting),
  and the reviewers read packet-first in slices instead of re-reading whole files — both added after
  the retrospective, verified in the agent list, no repository change.
