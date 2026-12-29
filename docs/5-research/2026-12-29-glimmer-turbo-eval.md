---
title: Muse Glimmer 1.5 engines on a local RTX 4090, glimmer-turbo evaluated
status: draft
date: 2026-12-29
style: research
related: [2026-12-20-muse-glimmer-llamacpp-notes.md, ../6-journal/2026-12-21-llama-cpp-pin-and-the-q8-kv-decode.md]
---

# Muse Glimmer 1.5 engines on a local RTX 4090, glimmer-turbo evaluated

On 2026-12-29, four ways of serving Muse Glimmer 1.5 were measured on the local RTX 4090, following the method of
the [2026-12-20 notes](2026-12-20-muse-glimmer-llamacpp-notes.md) and the
[2026-12-21 journal entry](../6-journal/2026-12-21-llama-cpp-pin-and-the-q8-kv-decode.md). Upstream glimmer-turbo
and its sm_89 fork decode at 243 and 257 tokens/s pooled, against 141 for the best tuned upstream chain and 112 for
the current production entry. Their outputs stay within the quality band of the earlier Q4-versus-Q5 comparison, and
perplexity does not move. The patch residual over the best upstream setting is real (1.7x); the fork's residual over
upstream turbo is inside the noise band on decode, though it reads prompts faster.

## Setup

- **Machine.** One RTX 4090 (24 GB) under native Linux (the host no longer runs WSL2), idle at about 1.0 GB before
  each run, nothing else on the card, no builds during timing.
- **Cells.** All at a 140,000-token context, `q8_0` KV cache, flash attention, one slot, and Meta's sampling
  (temperature 1.0, top-p 0.95, top-k 64) with reasoning effort `medium`. No vision projector in any cell.

  | Cell | Engine | Weights | Drafting |
  | --- | --- | --- | --- |
  | A | llama.cpp `9835ebd` (the gleipnir pin) | Unsloth `UD-Q4_K_XL` + DFlash `Q4_K_M` | chain `draft-dflash2`, n-max 4 |
  | B | llama.cpp `9835ebd` | Meta INT4 `Q4_K` + INT4 drafter | chain `draft-dflash2`, probabilistic, n-max 7 |
  | C | glimmer-turbo `109555b` (6 patches) on `e922afc` | Meta INT4 (same files as B) | draft tree, 32 nodes |
  | D | glimmer-turbo-4090 fork `77aa2ca` (11 patches) on `e922afc` | Meta INT4 (same files as B) | draft tree, 32 nodes, sm_89 schedules |

  Cell B's settings came from a pre-pass sweeping n-max 4/7/15 and `--spec-draft-p-min 0.1` at 2K tokens:
  probabilistic n-max 7 was best. The turbo cells keep each project's own tree-growth defaults. Cell A follows the
  production preset except for reasoning effort (`medium` here, `high` in production) and the missing projector.

- **Builds.** Source builds for sm_89 with the host CUDA toolkit, run directly (not in the gleipnir container
  image). Packaging into `Containerfile.models` is adoption work, not measured here. Two parallel builds were
  killed by the memory limit and the first download filled the `/tmp` tmpfs; both were recovered (sequential
  builds, weights on the home filesystem) and no timing ran while a build was alive.
- **Prompts.** This umbrella's documents, cut to about 2K, 32K and 90K tokens, each with a JSON-extraction, a prose
  summary and a reasoning task; 512 tokens out. Each prompt was sent twice: the first send measures prompt reading
  plus decode, the second (cached prefix) measures decode alone. Cells ran in rotated order (A,B,C,D then
  D,C,B,A). The two passes agreed to within 0.2% pooled, so the differences below are far above this run's noise;
  the 10% reading rule from 2026-12-20 is kept anyway against single-run variance.
- **Weights.** Meta's INT4 target and drafter from `meta-models/Muse-Glimmer-1.5-30B-GGUF`, SHA-256 verified
  against the pins in both turbo projects (identical files for B, C and D).

[ANALYSIS: the host is native Linux now, so the upstream projects' "WSL untested" warning does not apply here; the
container deployment path (podman, CDI, sm_89 image) remains unmeasured.]

## Speed

Decode alone (second send, cached prompt), pooled over three tasks and two passes:

| Cell | 2K | 32K | 90K | All sizes |
| --- | --- | --- | --- | --- |
| A production | 127 | 114 | 100 | 112 |
| B upstream tuned | 167 | 149 | 118 | 141 |
| C upstream turbo | 317 | 226 | 212 | 243 |
| D sm_89 fork | 284 | 266 | 228 | 257 |

Reading (first send), pooled tok/s at 2K / 32K / 90K: A 2754/3319/2874;
B 2701/3323/2875; C 3527/4094/3543; D 4286/5611/4521.

- **B over A is 1.26x decode** at equal reading speed. The gain is the Meta INT4 weights with `q8_0` KV and
  probabilistic chain drafting at n-max 7, on the engine already pinned. No patch is needed for this part.
- **C over B is 1.72x decode** (1.5x at 32K, 1.8x at 90K) and reads 1.2x faster, using 1.3 GB less card
  (17,820 MiB peak against 19,108). This is the patch residual: tree verification of 16 to 32 draft nodes in one
  pass plus the `Q4_U` INT4 kernels. Card use settles at load; it does not grow with prompt length at 140K context.
- **D over C is 1.05x decode pooled** (0.90x at 2K, 1.18x at 32K, 1.07x at 90K) and reads 1.2 to 1.4x faster,
  at 17,690 MiB. Inside the 10% reading rule on decode; the reading gain is the fork's 8-bit-activation prefill
  path (below).
- Draft acceptance percentages are not comparable between chain and tree cells: the tree cells count every tree
  node as drafted (D accepted 21 to 28 percent of its nodes), while emitting more tokens per step. The chain cells
  accepted 34 to 60 percent by size, falling with context as on 2026-12-20.

## Quality

Greedy logprobs of the 20 fixed prompts (`scripts/testdata/logprob-prompts.json`, 64 tokens each, thinking on),
compared over positions where both builds chose the same token (1,280 positions):

| Pair | Same token | Identical outputs | Mean top-5 KL (nats) | Mean change in chosen log-prob |
| --- | --- | --- | --- | --- |
| B vs A | 90.2% | 15/20 | 0.0002 | 0.0046 |
| C vs A | 90.9% | 15/20 | 0.0005 | 0.0038 |
| D vs A | 91.5% | 15/20 | 0.0004 | 0.0043 |
| C vs B | 96.6% | 15/20 | 0.0004 | 0.0042 |
| D vs B | 97.7% | 17/20 | 0.0003 | 0.0042 |

Perplexity on 120,000 characters of these documents (three 8,192-token chunks): Unsloth `UD-Q4_K_XL` 4.1031,
Meta INT4 4.0980, both ±0.079 — no measurable move.

- The same-weights pairs (C vs B, D vs B) are the accuracy test of the patches: both stay near-lossless, as their
  authors claim. Split by B's confidence in its chosen token, C matches B at 98.1% of positions where B is at
  least 0.9 sure (mean KL 0.0000 over 908 positions), 94.1% between 0.5 and 0.9, and 89.8% below 0.5; D matches
  at 98.6%, 96.2% and 93.2% on the same bands. The flips are near-ties in the model's thinking text: on the worst
  prompt (`py-explain`), B writes "Probably exactly one sentence. Must be careful" where A, C and D write
  "Probably need to be careful", and the answers converge again from there.
- Against A the divergence is a weights difference, and it is about ten times smaller than the Q4-versus-Q5
  divergence adopted on 2026-12-20 (0.0057 nats). By the rule set before the runs, every cell passes. The largest
  A-versus-rest gap is `unicode-names` (6 of 64 positions by index): A begins its thinking with "We need to greet
  each of these people" where B, C and D begin "We need to respond. Greet each of these people" — one early flip,
  equivalent text after it. Per-index counts after a flip understate agreement, because the continuations are
  offset from there; the identical-output counts (15 of 20 even across the weights change) are the cleaner signal.
- The same comparison after a long prompt: greedy continuations of 64 tokens after 32K- and 90K-token prompts are
  token-identical between B and C, and between B and D, at both depths (mean top-5 KL 0.0000, mean change in the
  chosen log-probability at most 0.0007 nats). D's 8-bit-activation prefill path therefore shows no measurable
  drift at depth on this probe. [ANALYSIS: both long prompts share one document segment, so this is one text at
  two depths, not two independent texts.]
- A tool-call request on D returned a well-formed `get_weather` call. Long-prompt answers in the speed passes were
  not scored against a key.

## Context ceiling

Cell D with the INT4 projector loaded and offloaded, filled to about 91% of its window (the answer — a hidden
access code placed halfway through the document — was recalled at every size):

| Window | Card after load | Fill | Reading | Decode at depth |
| --- | --- | --- | --- | --- |
| 262,144 | 20,594 MiB | 239,357 tokens | 2,827 tok/s | 149 to 172 tok/s |
| 524,288 | 22,361 MiB | 489,261 tokens | 1,885 tok/s | 92 to 101 tok/s |
| 786,432 | 24,074 MiB | short prompt only | — | 137 tok/s (short prompt) |

The card holds 24,564 MiB and about 1 GB is taken by the desktop before the server starts. At 524,288 tokens the
free margin after a full fill is about 2.1 GB; at 786,432 it is about 0.5 GB, which load excesses, image tokens or
a desktop spike would exceed. The operator chose a single window of 262,144 tokens (256K, the power-of-two step above 250,000) for all roles on 2026-12-29 —
up from today's 140,000, at the size measured above, with the same few-GB margin. Orchestrator and
subagents run sequentially against that one window, so no per-role server windows are configured; decode speed
follows the tokens actually present, and at 489K tokens of depth it has fallen to roughly 100 tok/s, which the
262,144 window avoids paying for.

## Vision

The 2026-12-20 run left the projector out. This run loaded Meta's INT4 `mmproj` (1.7 GB, same repository as the
INT4 weights) on B, C and D and sent one synthetic image — four coloured quadrants with "4090" in a white circle —
with the question to name the quadrant colours and read the number. All three answered correctly and in full:
red top-left, blue top-right, green bottom-left, yellow bottom-right, circle reading 4090. Vision input therefore
works on both turbo variants at smoke level, with the projector offloaded to the GPU by default. Real photographs,
screenshots and video were not tested.

## Engines considered

| Engine | Finding | Source |
| --- | --- | --- |
| llama.cpp upstream | Runs Glimmer 1.5 INT4 with `draft-dflash2` (probabilistic drafting, candidate selector, `--spec-draft-p-min`). No tree verification for DFlash2. | `docs/speculative.md` in ggml-org/llama.cpp master |
| upstream tree PRs | #35095 to #35098 (LiteTree, December 2026) are open and target Nemotron-H with a different drafter head; no Glimmer draft exists for them. | ggml-org/llama.cpp pull requests |
| DSpark / LiliCorr / EAGLE-3 | In upstream, but their draft checkpoints are Qwen-backbone models; none exists for Glimmer. | `docs/speculative.md` in ggml-org/llama.cpp master |
| glimmer-turbo (C) | Patch set on llama.cpp `e922afc`: `Q4_U` INT4 kernels, DFlash2 tree verification, fused `q8_0` attention. Measured. | NevermindNilas/glimmer-turbo `109555b` |
| glimmer-turbo-4090 (D) | Fork of C plus sm_89 schedules, an 8-bit prefill path and more; measured. | shan-mx/glimmer-turbo-4090 `77aa2ca` |

Both patch stacks were read before building: neither contains network, socket or process-spawning code. Upstream
turbo is 6 patches (about 11,000 lines) by one author; the fork is 11 patches (about 18,000 further lines) adding
sm_89 kernel schedules, an `O_DIRECT` loader (not used here), a no-think generation-prompt tweak, support for the
Unsloth weights (not measured, a possible follow-up), and an always-on 8-bit-activation prefill kernel. The fork
builds from source the same way; its prebuilt release binary was not used.

Upstream llama.cpp has no tree verification for DFlash2 as of 2026-12-29: the tree PRs in flight (numbers 35095
to 35098) are LiteTree for Nemotron-H and need a different drafter head. What upstream does have — and cell B uses —
is probabilistic DFlash2 drafting with the candidate selector and `--spec-draft-p-min`.

## Decision

The two turbo cells side by side (the quality rows are against B, the same weights):

| | C upstream turbo | D sm_89 fork |
| --- | --- | --- |
| Decode, pooled / 32K / 90K | 243 / 226 / 212 tok/s | 257 / 266 / 228 tok/s |
| Reading, 32K cold | 4,094 tok/s | 5,611 tok/s |
| Same greedy token as B; mean KL | 96.6%; 0.0004 nats | 97.7%; 0.0003 nats |
| After 32K/90K prompt | 64/64 identical | 64/64 identical |
| Image input | works (smoke) | works (smoke) |
| Card, peak | 17,820 MiB | 17,690 MiB |
| Patch stack | 6 patches, upstream author | 11 patches, one fork author, partly inherited from a Windows fork |

[ANALYSIS: on measured quality the two are indistinguishable, and D's prefill edge is real. The choice between them
is therefore a weighing of cold reading speed against patch-stack size and provenance, not of speed or quality
alone. The operator chose D on 2026-12-29, weighing the reading speed above its larger patch stack.]

Adopt **cell D's configuration as the candidate**: Meta INT4 weights with the sm_89 fork at the single 262,144-token
window above, packaged into the gleipnir models image as its own change (test first, per the usual rules; the
OpenCode context default moves with it, not before). It is 2.3x the current production entry on decode
alone and reads cold prompts 1.4x faster than upstream turbo, at equal measured quality. Cell C is the fallback if
the fork's packaging or maintenance turns out to be trouble (same weights, 2.2x production), and cell B is the
no-patch fallback at 1.26x.

## Open questions

- **Container packaging.** Cells C and D ran as native binaries. Whether the patches build and run identically in
  the gleipnir image (sm_89, digest-pinned bases, router mode) is adoption work.
- **Warm agent turns.** Second sends here reuse a cached prompt on one slot; a multi-turn agent loop with tool
  calls at 140K was not measured. Multi-slot trees in C need a unified KV cache and share the 32-node budget.
- **The fork on Unsloth weights.** D's patch set includes `Q4_U` support for `UD-Q4_K_XL`; whether D with the
  current production weights keeps any of its speed is unmeasured.
- **Scored quality.** No cell was scored on tasks with known solutions. The logprob and perplexity probes show the
  entries behave alike; whether Meta INT4 answers as well as Unsloth `UD-Q4_K_XL` on real coding work is untested.
- **Vision beyond the smoke test.** One synthetic image reads correctly on B, C and D. Photographs, screenshots
  and video, and the projector's card cost at 140K context, are unmeasured.
- **Two slots.** Only one slot was run, as in production. Whether the draft tree holds its speed under the factory's
  concurrent runs is untested.
