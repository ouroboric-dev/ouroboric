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
  authors claim, and D shows no measurable drift from its 8-bit prefill path on these short prompts.
- Against A the divergence is a weights difference, and it is about ten times smaller than the Q4-versus-Q5
  divergence adopted on 2026-12-20 (0.0057 nats). By the rule set before the runs, every cell passes.
- A tool-call request on D returned a well-formed `get_weather` call. Long-prompt answers in the speed passes were
  not scored; the logprob prompts are short, so a quality effect that only appears when a long prompt is read in
  large batches (the fork's prefill path) would not show here. [ANALYSIS: the 90K speed prompts produced coherent
  task-shaped output in all cells, but nobody read it against a key.]

## Vetting

Both patch stacks were read before building: neither contains network, socket or process-spawning code. Upstream
turbo is 6 patches (about 11,000 lines) by one author; the fork is 11 patches (about 18,000 further lines) adding
sm_89 kernel schedules, an `O_DIRECT` loader (not used here), a no-think generation-prompt tweak, support for the
Unsloth weights (not measured, a possible follow-up), and an always-on 8-bit-activation prefill kernel. The fork
builds from source the same way; its prebuilt release binary was not used.

Upstream llama.cpp has no tree verification for DFlash2 as of 2026-12-29: the tree PRs in flight (#35095 to
#35098) are LiteTree for Nemotron-H and need a different drafter head. What upstream does have — and cell B uses —
is probabilistic DFlash2 drafting with the candidate selector and `--spec-draft-p-min`.

## Decision

Adopt **cell C's configuration as the candidate**: Meta INT4 weights with upstream glimmer-turbo, packaged into the
gleipnir models image as its own change (test first, per the usual rules). It is 2.2x the current production entry
on decode alone, reads faster, uses less card, and its patch is the smaller and better-attested of the two. Cell B
is the no-patch fallback at 1.26x if the patch or its container packaging turns out to be trouble. Cell D is not
adopted on this evidence: its decode residual over C is inside the noise rule, and its real edge — prompt reading —
comes with the larger patch stack and the one numerics change this run could not fully probe.

## Open questions

- **Container packaging.** Cells C and D ran as native binaries. Whether the patches build and run identically in
  the gleipnir image (sm_89, digest-pinned bases, router mode) is adoption work.
- **Warm agent turns.** Second sends here reuse a cached prompt on one slot; a multi-turn agent loop with tool
  calls at 140K was not measured. Multi-slot trees in C need a unified KV cache and share the 32-node budget.
- **The fork on Unsloth weights.** D's patch set includes `Q4_U` support for `UD-Q4_K_XL`; whether D with the
  current production weights keeps any of its speed is unmeasured.
- **Long-prompt quality of D's prefill path.** Needs same-weights logprobs after a long prompt, which the 64-token
  captures do not give.
- **Two slots.** Only one slot was run, as in production. Whether the draft tree holds its speed under the factory's
  concurrent runs is untested.
