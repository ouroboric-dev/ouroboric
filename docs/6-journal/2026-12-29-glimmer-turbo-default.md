---
date: 2026-12-29
tags: [models, local, measurement, llama.cpp, context]
status: resolved
post-candidate: yes
evidence: ["https://github.com/ouroboric-dev/gleipnir/pull/115", "https://github.com/ouroboric-dev/ouroboric/pull/300", "https://github.com/ouroboric-dev/ouroboric/pull/303"]
---
## Challenge

Serve Muse Glimmer 1.5 from the patched llama.cpp of the glimmer-turbo-4090 fork (cell D of the
[research note](../5-research/2026-12-29-glimmer-turbo-eval.md)) as the default local model, behind the gleipnir
models image and the OpenCode launchers, at a 262,144-token window. Before this entry the default was Unsloth
`UD-Q4_K_XL` on stock llama.cpp `9835ebd` at 140,000 tokens.

## Context

**Machine.** One RTX 4090 (24 GB), native Linux, about 1 GB used by the desktop before the server starts.

**Builds.** The models image now builds llama.cpp `e922afc` with the eleven vendored fork patches
(assets/glimmer-turbo in gleipnir), the fork's flash-attention quant flags and its tree-drafting environment
defaults. The image builds on the pinned CUDA 12.9 bases, verified locally before the change was proposed.

**Models.** Meta INT4 `Q4_K` target, INT4 DFlash2 drafter and INT4 `mmproj`, all from
`meta-models/Muse-Glimmer-1.5-30B-GGUF` at the revision both turbo projects pin (SHA-256 checked).
KV cache `q8_0`, one slot, flash attention, context 262,144.

**Method.** The evaluation measured four entries by the method of 2026-12-20 and 2026-12-21 (rotated passes,
decode alone from a cached prompt, greedy logprobs over shared positions, perplexity, memory from `nvidia-smi`).
Context ceiling: filled the window to about 91% with the projector loaded and recalled a code hidden halfway,
at 262,144 and at 524,288; 786,432 loads with only about 0.5 GB spare.

## Options

1. Adopt the fork (D): 257 tok/s pooled decode, reads cold prompts 1.2 to 1.4 times faster than upstream turbo.
2. Adopt upstream glimmer-turbo (C): 243 tok/s, six patches instead of eleven.
3. Stay on stock with the Meta INT4 weights and tuned chain drafting (B): 141 tok/s, no patch to carry.
4. Keep the current production entry (A): 112 tok/s.

## Decision

Adopt option 1 at a single 262,144-token window for every role (after the simpler multi-window and 524,288
variants were considered and set aside), packaged as its own gleipnir change with the umbrella pin bump in the
usual order. Cell C stays the documented fallback if the fork's packaging or maintenance turns out to be trouble.

## Result

Through the production path (`ygg-models.sh setup`, router and gate, image `ff71f0460e31`): the server loads
`glimmer` at 262,144 tokens using 20,593 MiB. A code request decoded at 391 tok/s on a short prompt; a tool call
returned a well-formed `get_weather` call; a synthetic four-quadrant image was described correctly, number
included. OpenCode through `scripts/qwen-opencode.sh` answered and wrote code against the new server.

Greedy outputs through the production image are character-identical to the evaluated native build at matched
reasoning effort; the gap seen at first was the preset's `high` default against the evaluation's `xhigh`, not the
packaging. Quality numbers are in the research note: same-token agreement with the same-weights stock build
97.7% (fork) with mean top-5 divergence 0.0003 nats, perplexity 4.098 against 4.103 for the previous weights.

## Lessons

- **Tag the image you actually built.** The locally built image was retagged to the hash the new `ygg` computes,
  so setup found it in place instead of rebuilding with all cores (which risks running out of memory).
- **Match the reasoning effort before comparing outputs.** A first regression capture through the production
  preset disagreed with the evaluation capture on 29% of tokens; at the same effort the outputs are identical.
  The preset's effort is part of the model's observed behaviour.
- **A window that loads is not a window to keep.** 786,432 tokens loads and answers, with 0.5 GB to spare; the
  chosen 262,144 keeps about 4 GB.
