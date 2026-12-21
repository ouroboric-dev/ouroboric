---
date: 2026-12-21
tags: [models, local, measurement, llama.cpp, context]
status: resolved
post-candidate: yes
evidence: ["https://github.com/ouroboric-dev/gleipnir/pull/97", "https://github.com/ggml-org/llama.cpp/pull/33682"]
---
## Challenge

Upstream llama.cpp fixed a bug that made Qwen4 models decode more slowly as the context grew, when the
key-value cache was stored in `q8_0` on an NVIDIA card
([PR 33682](https://github.com/ggml-org/llama.cpp/pull/33682)). Every Qwen4 entry of our local model server
uses that cache. We wanted to fix it by moving the llama.cpp pin, with no change to models or settings.

We asked:

1. Does the bug affect our entries, and does the fix speed them up?
2. Should we pin the newest build, or add only the fix to the old one?
3. Does the new build change what the models say? If so, is it worse?
4. Which part of any change comes from the fix, and which from the other commits?
5. Does the upgrade help Muse Glimmer 1.5, the other local model?
6. Did this bug cause the slowness we saw earlier at a 512k window?

## Context

**Machine.** One RTX 4090 (24 GB) under WSL2, the local model server of `scripts/ygg-models.sh`, one slot.

**Builds.** Each is a container image of llama-server.

| Name | llama.cpp |
| --- | --- |
| Old | b12973 (`59b71652`), the pin at the time |
| Fix only | b12973 with the two-file patch of PR 33682 applied on top |
| New | b13552 (`a1b437e1`), 579 commits after the old pin |

The first plan took the upstream merge commit of the fix as "fix only". That commit sits 104 commits after the old
pin, so it would not have isolated the fix. The patch on the old pin does.

**Models.** The 320k entry of the ISTA IQ3_XXS quant of Qwen4-35B-A3B (`q8_0` cache) carried the main tests. It
has the deepest window in use and runs close to the card's limit. A first round also measured the Unsloth IQ4_XS
weights and the 100k ISTA entry. Muse Glimmer 1.5 ran with its DFlash draft model and an `f16` cache.

**Method.**

| What we measured | How |
| --- | --- |
| Speed | A prompt of real repo documents grown to about 7k, 90k, 168k and 282k tokens, 128 tokens out, greedy. Each prompt was sent twice; the second run, with the prompt cached, measures decode alone. |
| Memory | GPU memory from `nvidia-smi` after each step; host memory from `free`. |
| Noise floor | The old build against itself on 20 fixed prompts (`scripts/model-logprobs.py`, thinking on). |
| Change in outputs, coarse | The same 20 prompts, old against new: first token, 32-token text, and the divergence over the top five tokens. |
| Change in outputs, full | `llama-perplexity` on two chunks of 8,192 tokens: the old build saves every logit, the others report their divergence from it over the whole vocabulary. |
| Recall at depth | Four made-up access codes hidden in the documents, then one question for all four. 16 prompts per build: 9 raw and 4 chat-template prompts near 70k tokens, 3 raw prompts near 282k. A prompt passes only with all four. |
| Glimmer | Decode, draft acceptance, text and memory, old against new, in two alternating passes. |

**Reading rule, set before the runs.** If the old build differs from itself, small differences mean nothing. If it
does not and the new one does, look at recall. If recall drops, build "fix only" and find the cause.

## Options

1. Move the pin to the newest build.
2. Keep the old pin and carry the fix as a patch.
3. Set the cache to `f16`, which already took the fast path. That doubles the cache's memory, which the 24 GB
   card cannot spare at long windows.

## Decision

Move the pin to b13552 ([gleipnir PR 97](https://github.com/ouroboric-dev/gleipnir/pull/97), open when this entry
was written). Both option 1 and option 2 give the speed. Option 1 also saves memory and leaves no patch to carry.
Its price is a small change in outputs that comes from commits we have not identified.

## Result

**Speed and memory, 320k entry.** One sample per cell.

| Measure | Old | Fix only | New |
| --- | --- | --- | --- |
| Decode at 6.6k tokens (tok/s) | 164 | 144 | 148 |
| Decode at 90k (tok/s) | 120 | 139 | 205 [1] |
| Decode at 168k (tok/s) | 103 | 140 | 152 |
| Decode at 282k (tok/s) | 91 | 148 | 146 |
| GPU memory (MiB) | 23,200 | 23,280 | 21,980 |

[1] The draft model had 83 of 86 guesses accepted here against about 70 of 110 elsewhere, so this figure does not
compare.

**Outputs, against the old build.**

| Measure | Old again | Fix only | New |
| --- | --- | --- | --- |
| Same first token, of 20 | 20 | 20 | 18 |
| Same 32-token text, of 20 | 20 | 20 | 4 |
| Top-five divergence, first token (nats) | 0.000 | 0.000 | 0.183 |
| Full-vocabulary divergence, mean (nats) | 0.000 | 0.000 | 0.016 |
| Same most likely token | 100% | 100% | 94.6% |
| Perplexity | 4.296 | 4.296 | 4.285 (± 0.10) |
| Recall, prompts passed | 1 of 1 [2] | 15 of 16 | 15 of 16 |

[2] The second run of the old build had one recall prompt. The first run passed 15 of 16.

**The answers.**

1. **Yes.** At 282k tokens decode rose from 91 to about 147 tokens/s. At short contexts there is no gain. The
   first round showed the same shape on the Unsloth weights: no clear gain up to 26k, and at most about 1.3
   times near 90k.
2. **The newest build,** for the memory and to avoid a patch. "Fix only" is the choice if outputs must not move.
3. **It changes them; we found no sign that it is worse.** The old build repeats itself exactly, so the change is
   real. Perplexity and recall did not move beyond their noise.
4. **The fix changes no output.** "Fix only" matched the old build on every measure. The drift comes from the
   other commits.
5. **Barely.** Glimmer gave identical text and identical draft acceptance (841 of 1,671) on both builds, equal
   decode speed within noise, and used about 300 MiB less memory. Its drafter loads.
6. **No.** The [quant and window entry](2026-12-18-qwen4-quant-and-context-window.md) had already measured it:
   at 512k the memory stops growing at the card's limit and speed collapses, at any context depth. The new build
   saves about 1.2 GB at 320k; by our extrapolation that is still not enough for 512k, and we did not try it.

**Not answered, and the next step for each.**

| Question | Next step |
| --- | --- |
| Which commit changes the outputs? | Bisect between the pins, about 10 builds of 10 minutes. |
| Is the new build better or worse on real coding work? | Run one frozen task of the loop experiments on both builds. |
| Do 400k or 512k now fit? | Load each on the new build and fill the window. |
| Is prefill slower on the 100k entries? The first round saw 10 to 25% once. | Repeat that run with nothing else on the machine. The 320k entry showed no such gap. |

## Lessons

- **One prompt nearly gave the wrong verdict.** The first recall test was a single prompt, and the new build
  scored 0 of 4 where the old scored 4. A wider set showed the old build failing the same way on another prompt.
  Raw completion sometimes carries on the document instead of answering. Use several placements.
- **A top-five measure on the first token overstates drift.** It read 0.18 nats where the full vocabulary read
  0.016. Use `llama-perplexity` when the size of a change matters.
- **Measure the noise floor first.** Without the old-against-old run, "4 identical outputs of 20" meant nothing.
- **Test the patch, not the merge commit,** to isolate a fix.
- **Compiles beside a benchmark spoil its timings.** We repeated the speed runs after the builds finished.
- **Check the prompt fits.** The first deep recall prompt exceeded the window and returned an error on every
  build.
- **Two agent sessions shared one card** by telling each other before and after each run. Nothing enforced it.
