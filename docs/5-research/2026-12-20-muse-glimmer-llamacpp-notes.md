---
title: Muse Glimmer 1.5 on a local RTX 4090 with llama.cpp, notes
status: draft
date: 2026-12-20
style: research
related: [2026-12-09-local-qwen4-notes.md, 2026-10-25-local-models-spike.md]
---

# Muse Glimmer 1.5 on a local RTX 4090 with llama.cpp, notes

On 2026-12-20, Muse Glimmer 1.5 (30B, dense) ran on the local model server and was measured at two quantisations,
with and without its DFlash-2 draft model. With the draft model, decode speed doubled to about 100 tokens/s on
the Q4 build. The Q4 build is the recommended default: Q5 is 16% slower and leaves 1.4 GB of the card free.

The operator asked which engine and settings suit a 100K-token context, one or two slots and a preference for
speed, with reasoning effort as the quality dial. This note holds the research that chose llama.cpp, the
measurements, and the open questions. Each cell was run once to three times at temperature 1.0, so differences
under about 10% are noise: Q4 with a draft depth of 4 measured 102.4 and 100.2 tokens/s in two sweeps.

## Setup

- **Machine.** One RTX 4090 (24 GB) under WSL2. The card held about 1.1 GB before each run.
- **Server.** The local model server of `scripts/ygg-models.sh`, with llama.cpp commit `59b7165`. That build
  accepts `--spec-type draft-dflash2`.
- **Models.** Unsloth `UD-Q4_K_XL` (15.7 GB) and `UD-Q5_K_M` (19.2 GB), and the Unsloth DFlash-2 draft file
  `dflash-Muse-Glimmer-1.5-30B-Q4_K_M.gguf` (1.9 GB), all from `unsloth/Muse-Glimmer-1.5-30B-GGUF`.
- **Shared settings.** A 102,400-token context, an `f16` cache, flash attention on, one slot, temperature 1.0,
  top-p 0.95, top-k 64 (the values Meta's model card and Unsloth give), reasoning effort `medium` unless stated.
  The vision projector was left out.
- **Prompts.** The server's own timings for each request. The prompts were the umbrella's documents cut to about
  2K, 32K and 90K tokens, each with one of three tasks: a JSON extraction, a prose summary and a reasoning
  question. Each request asked for 512 tokens out, and the prompt cache was off.

## Speed

| Variant | Decode, 2K / 32K / 90K (tokens/s) | Reading (tokens/s) | Card in use, peak |
| --- | --- | --- | --- |
| Q4, no draft model | 52 / 50 / 48 | 2.7K to 3.3K | 17.5 GB |
| Q4, draft depth 4 | 115 / 97 / 88 | 2.3K to 3.1K | 20.2 GB |
| Q4, draft depth 8 | 109 / 93 / 97 | 2.3K to 2.9K | 20.2 GB |
| Q4, draft depth 15 | 119 / 94 / 91 | 2.4K to 2.9K | 20.2 GB |
| Q5, no draft model | 44 / 43 / 41 | 2.4K to 3.2K | 20.5 GB |
| Q5, draft depth 4 | 96 / 78 / 79 | 1.9K to 3.0K | 23.2 GB |

- Across all depths, Q4 with the draft model averaged 100 tokens/s, against 50 without it. Q5 with the draft
  model averaged 84.
- The share of drafted tokens the model accepted fell with depth of context: 55% at 2K, 42% at 32K and 36% at
  90K (Q4, depth 4).
- Draft depths 4, 8 and 15 differed by less than the noise.
- Reading speed did not depend on the draft model or on the physical batch size. `-ub` 1024 and 2048 left it
  unchanged and used 0.8 GB and 2.3 GB more of the card.
- A 90K-token prompt took 30 to 37 seconds to read at about 2.9K tokens/s.

## Quality

The server gives the five likeliest tokens at each step. Where the Q4 and Q5 runs produced the same tokens, both
saw the same text, so their distributions can be compared directly. Over 785 such positions in 20 prompts of
`scripts/testdata/logprob-prompts.json` (64 tokens each, greedy):

- The two builds chose the same token at 772 positions (98.3%). Seven of the 20 outputs were identical to the end.
- The mean divergence over the shared top five was 0.0057 nats overall and 0.026 at the 153 positions where the
  chosen token had a probability under 0.9.
- The mean change in the chosen token's log-probability was 0.022 nats.

[ANALYSIS: the figures show how far Q4 and Q5 are from each other, not which is closer to the full-precision
model. No Q8_0 or BF16 reference was run. Only the first 64 tokens of each reply were compared, and every reply
starts with the model's thinking.]

## Reasoning effort

Reasoning effort changed the time a request took far more than the quantisation did. The runs used Q4 with draft
depth 4, a 2K-token prompt, three tasks per level and a limit of 8,000 tokens out.

| Effort | Mean tokens out | Mean wall time | Stopped at the limit |
| --- | --- | --- | --- |
| low | 849 | 10 s | 0 of 3 |
| medium | 1,899 | 18 s | 0 of 3 |
| high | 5,819 | 52 s | 1 of 3 |
| xhigh | 5,977 | 55 s | 2 of 3 |

Where a request stopped at the limit, the model was still thinking and had not begun its answer. Meta's model card
says the default is `xhigh` and that thinking cannot be turned off. This run measured cost only; it did not
score the answers at each level.

## Engines considered

The operator named Strata, PolyStrata and Basalt (with its Ada fork Adamant) as options. The pages below were read
on 2026-12-20; none of them reports a Glimmer 1.5 result on a 4090.

| Engine | Finding | Source |
| --- | --- | --- |
| llama.cpp | Runs Glimmer 1.5 GGUF files. Meta's guide uses `--spec-type draft-dflash2`. | [Meta's speculative-decoding page](https://dev.meta.ai/docs/muse-glimmer/spec-decode) |
| Basalt | Lists Glimmer 1.5, but requires a Blackwell card (compute capability 12.0 or 12.1). | [Basalt README](https://github.com/jesdga95/basalt) |
| Adamant | Targets Ada cards, but its README names only Qwen3.8-Flash-Next. | [Adamant README](https://github.com/nixcat-dev/adamant) |
| Strata | Lists RTX 40 cards, but names no Glimmer model. It is built for mixture-of-experts models. | [Strata README](https://github.com/Niko1221/Strata) |
| PolyStrata | Names no Glimmer model or dense-model path in the part of the README that was read (about 40,000 of 54,569 characters). | [PolyStrata README](https://github.com/simplexai-labs/PolyStrata) |
| ik_llama.cpp | Glimmer support merged in August as "semi-functional"; the Glimmer 1.5 text change was still an open pull request on 2026-12-19. | [PR 2293](https://github.com/ikawrakow/ik_llama.cpp/pull/2293) |
| ExLlamaV3 | Has Glimmer and DFlash-2 code on its `dev` branch. Community reports on 24 GB RTX 3090 cards, and no 4090 figures. | [issue 805](https://github.com/turboderp-org/exllamav3/issues/805) |
| SGLang | Glimmer 1.5 work is merged to a feature branch, with NVFP4 only and Blackwell labels. | [PR 59492](https://github.com/sgl-project/sglang/pull/59492) |

[ANALYSIS: Glimmer is dense, with 13 of its 52 layers using full-length attention and 2 key-value heads, so its
cache is small: about 1.3 GB at 100K tokens in `f16` by arithmetic from Meta's configuration. That is why this
run kept the cache at `f16`. The mixture-of-experts engines gain mostly from moving experts to system memory,
which a dense model does not have.]

## Decision

Use `UD-Q4_K_XL` with the DFlash-2 draft model at depth 4, the default batch size, and reasoning effort `low` or
`medium` unless a task needs more.

- It decodes at about 100 tokens/s and uses 20.2 GB at the peak, leaving about 4 GB for a longer context.
- `UD-Q5_K_M` is the choice if answers from Q4 prove worse in use. It decodes at about 84 tokens/s, peaks at
  23.2 GB and leaves no room for a longer context or a second slot.
- Without the draft model, Q4 decodes at about 50 tokens/s. That is the fallback if the draft model misbehaves.

## Open questions

- **Quality against a reference.** No run compared either build with Q8_0 or BF16, and no run scored answers on
  tasks with known solutions.
- **Warm turns.** Every request ran with the prompt cache off. An agent loop that reuses a long prefix was not
  measured.
- **Two slots.** Only one slot was run. Whether the draft model works with two slots is untested.
- **Cache precision.** Only `f16` was tried; `q8_0` would save about 0.7 GB at 100K tokens, at an unmeasured cost
  in quality.
- **Benchmark claims.** The speed figures in the engines' own READMEs and in blog posts were not reproduced and
  are not used here.
- **Tooling.** `scripts/model-logprobs.py` sent no `model` field, so the router-mode server refused it with
  HTTP 400. The run used a temporary patched copy. Its first-token comparison is also uninformative for Glimmer,
  because every reply begins with the same thinking token.
