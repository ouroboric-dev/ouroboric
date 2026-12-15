---
title: The local Qwen loop, hardened and benched (plan)
status: draft
date: 2026-12-15
related: [../../6-journal/2026-12-14-local-qwen4-loop.md, ../../../scripts/testdata/b463/results.md]
style: procedure
---

# The local Qwen loop: retro fixes, freeze/replay, and the bench matrix

**Goal:** fold the B-463 experiment's retrospective into the interactive loop (`/qwen-loop` plus the
global planner/reviewer/retro agents), freeze its baselines so later benches replay inputs instead of
re-running upstream stages, and run the remaining bench cells (effort, structured findings, next
models) against those frozen inputs — each cell one variable, scored by the kit's acceptance script.

**Architecture:** three slices, in this order. Slice 1 freezes what already exists (no model time).
Slice 2 hardens the harness prompts and command (no model time; changes are operator-local config,
verified by listing agents). Slice 3 spends GPU time cell by cell on the single slot, ordered by
value per minute. Deferred or conditional items go to the Yggdrasil backlog (B-473 and below), not
into this plan's critical path.

**Spec:** none new. No factory behaviour changes: prompts and the bench command are operator tooling,
the kit is testdata, and the one product change (asgard Map inventory test) extends an existing check
pattern. If backlog B-471's all-local graph is ever adopted, that gets its own change proposal then.

## Slice 1 — freeze the baselines

- [ ] `scripts/testdata/b463/baselines/plan-p0/`: the original run's amended plan (gate block
  included), its plan-review extracted from the session log, and `manifest.json`. Acceptance:
  hashes in the manifest verify against the files; the plan is the one the merged asgard#67 was
  built from.
- [ ] `baselines/diff-orig/`, `diff-q4-rerun/`, `diff-38/`: `diff.patch` generated from each
  clone's git range plus a manifest (base/head commits, producer model and effort, source run,
  patch sha256). Acceptance: `acceptance.py` scores each diff's tree as recorded in `results.md`
  (26/26, 26/26, 24/26) when run against a checkout at its head commit. Provenance correction,
  found while freezing: the original run's implementer and parent turns requested the launcher
  default of the time (Qwen3.8-27B, preset `medium`); only the pinned planner/reviewers ran Qwen4.
  Server-log spawns alternate the two ids per dispatch (12 each in the T001/T002 window). The
  manifests record the actual producer per stage, and `results.md` + the journal carry the
  correction — the merged #67 was implemented by Qwen3.8 under Qwen4 planning/review.
- [ ] `results.md` gains a *Frozen baselines* section naming each artifact id and its provenance,
  including losses (the rerun's plan/review texts overwritten in `/tmp` before freezing existed).

## Slice 2 — retro fixes and freeze/replay in the harness

Operator-local files: `~/.config/opencode/commands/qwen-loop.md` and `~/.config/opencode/agents/*.md`.
No pull request; verification is `qwen-opencode.sh debug agents` plus one smoke run.

- [ ] A1 Empty returns auto-retry: re-ask the same session once, then fresh-dispatch ≤2 attempts,
  attempts logged in the packet timings; escalate to the user only after. (Receipts: 5 empty first
  returns in the baseline rerun, 3 in the 3.8 loop, one mid-loop human intervention.)
- [ ] A2 Captures authoritative: reviewer prompts treat packet check captures as execution evidence
  and cite them instead of listing commands for the parent to run.
- [ ] A3 Field-source pinning: Stage-0 packet and planner prompt name, for every field an output
  writes, its exact source path; for derived fields, source file plus extraction rule. (The
  weight/description trap recurred in five runs across two models and the factory.)
- [ ] A4 Fast-cycle discipline: targeted shard (`SHARD=dm` or repo equivalent) during TDD, full suite
  once at task end, output captured to a file and grepped for `FAIL`. (Both reruns overran into
  full-suite runs the contract didn't ask for.)
- [ ] A5 Exact pre-commit incantation in the packet: slug derived from `origin`, with
  `--repo <slug>` when origin is a local path (the check-standards failure recurred in both reruns'
  local clones).
- [ ] B2 Freeze-on-complete and replay: each stage's artifacts land in a per-run directory with a
  `manifest.json` entry (prompt hash, model+effort, input hashes, base commit, duration); the
  command accepts `--from=<baseline-dir>` to start from a frozen plan (skips Stages 1–2, still stops
  at the gate) or a frozen diff (starts at Stage 4). Acceptance: a `--from` smoke reaches the gate
  without dispatching planner or plan reviewer, and the run manifest lists the reused artifact by
  hash.

## Slice 3 — bench cells on frozen inputs (GPU-serial, value order)

Each cell appends its manifest, scorer/probe output and decision to
`scripts/testdata/b463/results.md`. A cell that fails its decision rule becomes a backlog item;
it does not get re-run with tweaked rules inside this plan.

- [ ] Reviewer matrix on `diff-q4-rerun`: Qwen4 `#low` and JSON-structured findings (same prompt
  otherwise). Adopt JSON only if parse@1 ≥80% and findings overlap ≥80% of the free-text union;
  adopt `#low` only if overlap ≥90% at ≥25% time saving. (Qwen4 `#high` free-text and Qwen3.8
  `medium` cells already recorded.)
- [ ] Planner cells from `packet.txt`: Inkling 2 Mini isolated cell (after the B-473 probe passes),
  scored against the trap list (chosen weight, description source, missing groups, values-asserted
  tests, guide naming, shard placement).
- [ ] Implementer cells from `plan-p0`: Qwen3.8 clean cell (its earlier loop used its own plan);
  Inkling 2 Mini only if its isolated cells pass. Scored by `acceptance.py` + probes + round-1
  findings from the frozen-diff reviewers.
- [ ] Reviewer steps cell: `steps` 12 vs 20 on one reviewer/diff pair (time, empty rate, findings).
  Adopt only on a measured empty-rate or completeness difference.
- [ ] Headless driver: build `scripts/ygg-b463-bench.sh` only if the matrix grows past four cells;
  otherwise the tmux/headless recipes in `results.md` stand.

## Not in this plan

- B-471 (all-local factory graph): gated on these benches; its adoption needs a change proposal.
- JSON findings, Inkling adoption, and the asgard Map inventory test: backlog B-474, B-473, B-475 in
  Yggdrasil. The Map test may land any time as its own asgard PR; it blocks nothing here.
- The empty-return root cause (steps exhaustion vs tool-only endings): the steps cell above is the
  probe; A1 is the mitigation either way.
