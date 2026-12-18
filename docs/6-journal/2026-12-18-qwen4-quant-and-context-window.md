---
date: 2026-12-18
tags: [models, local, measurement, context, quantization]
status: resolved
post-candidate: yes
evidence: ["https://github.com/ouroboric-dev/mimir/pull/19", "https://github.com/ouroboric-dev/mimir/pull/14", "https://github.com/ouroboric-dev/ouroboric/pull/200"]
---
## Challenge

The local Qwen4 35B-A3B implements tasks in the `software` graph's task loop. Which quant, which n-gram table
and which context window make that loop faster and cheaper without losing quality, on one RTX 4090 with 24 GB?
Earlier runs gave one number per setup and no way to tell a difference from noise.

## Context

The loop experiments run one frozen task (a slotbook task whose loop compacts at 100k) in cells: one cell is one
run of the implementer loop, with the reviewers replayed from hosted Claude on the operator's subscription and the
planner replayed from the freeze. Fast mode screens, full mode concludes (baseline six cells, other arms three).
Every KPI is labelled against the baseline, and quality gates the score. The model server is one llama-server in
router mode with one slot, so a second session on the same model corrupts the timings. The context window is
allocated at load time, so GPU memory should grow linearly with it.

## Options

1. Keep the Unsloth UD-IQ4_XS weights with its own IQ4_NL n-gram table and a 100k window (the baseline).
2. The same weights with the shared Q8_0 n-gram table (higher quality, Unsloth reports lower KLD).
3. The ISTA GSQ-RCO IQ3_XXS quant (smaller) with the Q8_0 table, at a 100k, 256k, 320k, 400k or 512k window.

## Decision

Use the ISTA IQ3_XXS quant with the Q8_0 table at a **320k** window (`qwen4-ista-iq3-320k`). Treat 400k as the
hard limit of this card and never go above it. The quant and table choice rests on a weak result: see Lessons.

## Result

**Experiment 2** (full mode, 18 cells, all passed): no KPI separated a quant or window from the baseline except
two. At 256k and 512k the loop compacted 0 times against the baseline's median of 2 (labelled clear-better), and
the 256k arm used fewer input tokens (clear-better). Everything else, including time, turns, cost and attempts,
was labelled inconclusive at three cells per arm; the spread inside one arm (baseline active time 10 to 38
minutes) is larger than any difference between arms. The 512k arm looked slow (median 32 min against 21).

**Probes on the model server**, with nobody else on the slot:

| Window | GPU memory after load | Predicted by the 100k to 256k line | Prefill (101k prompt) | Decode (101k prompt) |
| --- | --- | --- | --- | --- |
| 100k | 17,531 MiB | | 4,264 tok/s | 141 tok/s |
| 256k | 20,939 MiB | | 4,664 tok/s | 147 tok/s |
| 320k | 22,133 MiB | 22,337 MiB | 4,115 tok/s | 144 tok/s |
| 400k | 23,854 MiB | 24,084 MiB | 4,634 tok/s | 152 tok/s |
| 512k | 23,819 MiB | 26,531 MiB | 839 tok/s | 50 tok/s |

Memory grows about 0.0213 MiB per token up to 400k and then stops growing at the card's limit, while speed falls
by five times at prefill and three at decode. That fits the cache spilling past dedicated GPU memory. The
Windows shared-memory counter was not read, so this is strong evidence and not proof.

**Filled-window stress** (a prompt that fills most of the window, then 200 tokens):

| Window | Prompt | Prefill | Decode | Peak memory | Free at peak |
| --- | --- | --- | --- | --- | --- |
| 256k | 233k | 4,243 tok/s | 103 tok/s | 20,875 MiB | 3.7 GB |
| 320k | 303k | 3,973 tok/s | 64 tok/s | 22,232 MiB | 2.3 GB |
| 400k | 381k | 3,767 tok/s | 71 tok/s | 23,966 MiB | 0.6 GB |

Depth slows decode in every arm (attention cost); 400k holds, with 0.6 GB spare. 320k performs the same and keeps
2.3 GB free, hence the pick.

**N-gram table** (20 prompts, greedy, 32 tokens, top-5 logprobs; the same setup twice gives exactly zero
difference): the baseline weights with the Q8_0 table against the IQ4_NL table agree on the first token in 17 of
20 prompts, give identical text in 4 of 20, and have a first-token KL of 0.146 nats. The table changes the
output. This probe does not say which is better; the vendor's published KLD favours Q8_0.

## Lessons

- The decision on the window is the strong one: memory and speed were measured directly, twice, and a filled
  window was run on three arms. The decision on the quant is weak: 18 cells cannot separate the arms, so the
  choice of IQ3_XXS rests on size and the compaction count, not on a proven speed or quality gain.
- 400k fits but is one background GPU user away from the 512k collapse. Keep headroom of at least 2 GB.
- None of the frozen tasks needs more than about 70% of 100k, so a window above 256k helps no measured task yet.
  A bigger window can only matter on a task that needs it.
- Untested: a real agent loop at depth (the probes were single large prompts), recall at 300k and above, a long
  soak, and the Windows shared-memory counter at 512k.
- The first logprob tool never ran against a real server. Its first real run found two faults (a router needs a
  `model` field; a per-request `enable_thinking=false` conflicts with the server's preset reasoning effort),
  fixed test-first afterwards. Its original tests were written after the code, and its fake server did not need
  either.
- A second session on the single-slot server produced flaky cells and failed probes before it was found. Check
  the slot before a run.
- Compaction fires at 35 to 52k prompt tokens in a 100k window, probably because the output limit is 32,768 and
  OpenCode reserves a buffer; the adapter writes no compaction setting (backlog B-480).
