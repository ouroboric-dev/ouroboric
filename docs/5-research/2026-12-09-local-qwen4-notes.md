---
title: Local Qwen4-35B-A3B against Qwen 3.8 27B, notes
status: draft
date: 2026-12-09
style: research
related: [2026-10-19-local-qwen-notes.md, 2026-10-25-local-models-spike.md]
---

# Local Qwen4-35B-A3B against Qwen 3.8 27B, notes

On 2026-12-09, Qwen4-35B-A3B ran on the local model server and was measured against Qwen 3.8 27B on the same
build and settings. Qwen4 was 1.4 to 2.2 times faster at the server, and both coding runs finished sooner with a
correct, tested fix.

The founder asked for the comparison, to decide whether Qwen4 is an upgrade for the local setup. Each coding
configuration ran once, so the task figures are single samples.

## Setup

- **Machine.** One RTX 4090 (24 GB) under WSL2, with a 20 GB memory limit for WSL. Windows held about 2.2 GB of
  the card.
- **Server.** The local model server of `scripts/ygg-models.sh`, on an image built from gleipnir#53: llama.cpp
  tag `b12973` (commit `59b7165`). The earlier pin, `4c3c581`, predates Qwen4.
- **Models.**
  - Qwen 3.8 27B: Unsloth `UD-Q4_K_M` (16.5 GB) with its separate MTP draft file, as in the October notes.
  - Qwen4-35B-A3B: Unsloth `UD-IQ4_XS`, revision `252c8a4`. The weights file is 20.5 GB. A second file of
    11.5 GB holds the model's n-gram lookup table, which llama.cpp reads from disk on demand
    (`load-mode: mmap`, `lazy-mode: "on"`, `override-tensor: per_layer_token_embd=CPU`). The MTP head is
    inside the weights file; Unsloth's guide recommends a draft depth of 2.
- **Shared settings.** A 102,400-token context, a `q8_0` cache, MTP on, flash attention on, reasoning effort
  `low` (as in the October comparison), one slot.

The comparison used a model list of its own, beside the operator's list, so the operator's server stayed as it
was.

## Speed

The figures are the server's own timings for each request, from `scripts/qwen-measure.py`. The short prompt asked
for a Go duration parser with table-driven tests, with 512 tokens out. The long prompt was about 92K tokens of
odin's Go source and a question.

| Measurement | Qwen 3.8 27B | Qwen4-35B-A3B |
| --- | --- | --- |
| Short prompt, decode (median of 3) | 109.4 tokens/s | 154.1 tokens/s |
| 92K prompt, reading | 1,986 tokens/s (56 s wall) | 4,291 tokens/s (25 s wall) |
| 92K prompt, decode | 52.2 tokens/s | 105.3 tokens/s |
| Load time | 47 s | 30 s |
| Card in use, Windows included | 23.2 GB | 23.9 GB |

- Both models tokenized the long prompt to the same count (91,843 and 91,842 tokens).
- Qwen4's server process held 0.8 GB of system memory after loading; the lookup table stayed on disk.
- Qwen 3.8 decoded faster on this build than in October (109 against 84 tokens/s), with a different short
  prompt. [ANALYSIS: the newer llama.cpp is a likely part of it; not isolated.]

## Coding task

The task was the October one: backlog item B-071 in odin, from commit `bc973e3`, with the same prompt. Each run
used `scripts/qwen-compare.sh` headless: OpenCode with `run --auto`, and Claude Code with `acceptEdits` and the
Go allowlist. The figures under "Model requests" and below are from the server's log of each run.

| Run | Wall time | Model requests | Prompt tokens read | Tokens generated | Decode over the task | Largest context |
| --- | --- | --- | --- | --- | --- | --- |
| Qwen 3.8 + OpenCode | 394 s | 44 | 114,809 | 17,165 | 79 tokens/s | 91,159 |
| Qwen4 + OpenCode | 257 s | 41 | 63,748 | 15,253 | 143 tokens/s | 78,002 |
| Qwen 3.8 + Claude Code | 530 s | 41 (54 turns) | 113,460 | 25,156 | 72 tokens/s | 72,384 |
| Qwen4 + Claude Code | 381 s | 55 (81 turns) | 107,626 | 37,711 | 152 tokens/s | 78,018 |

**How the results were checked.** In each worktree, after the runs:

- `go vet ./...` reported nothing.
- `GOWORK=off go test ./internal/engine/` passed (91 to 103 seconds).
- Each new test was then run against the original `engine.go`. All four failed with the bug's symptom
  (`Status:done`, where the test wants a failed run).

**The four fixes.** All four added a `default` case that returns a `nodeFailure`, the engine's existing path to a
failed run.

- Both Qwen4 fixes used the `gungnir.GradeBadManifest` constant. Both Qwen 3.8 fixes wrote `bad_manifest` as a
  string, as the Qwen 3.8 runs of October did.
- Qwen4 with OpenCode also added a helper that logs a `node_failed` event. Its test checks that the error names
  the node once and that the grader never ran. Hosted Sonnet's October fix also logged the event.
- Qwen4 with Claude Code took more turns (81 against 54) and generated 50% more tokens than Qwen 3.8, and
  finished 28% sooner.

**Noise.** A factory run on remote models used the same machine during all four runs, with a load average between
2 and 10. [ANALYSIS: the wall times include `go test` runs that compete for the CPU, so they are noisy; the
server's token timings are on the GPU and are not affected.]

## Context size

Qwen4's cache costs more per token than the model's main cache alone suggests. The server's saved state for a
255K-token prompt was 4.2 GB, about 16.6 KB per token. [ANALYSIS: the MTP draft's own cache and the model's
recurrent state are the likely rest; not measured apart.]

One quant step down, Unsloth `UD-Q3_K_XL` (19.4 GB, 1.1 GB less), was tried at two context sizes. Its table file
has the same checksum as the `UD-IQ4_XS` one, so one copy served both.

| `UD-Q3_K_XL` at | 262,144 tokens | 196,608 tokens |
| --- | --- | --- |
| Card in use after loading | 24.1 GB of 24.6 | 23.6 GB of 24.6 |
| 92K prompt: reading, decode | 1,720 and 66.7 tokens/s | 4,383 and 106.9 tokens/s |
| Largest prompt tried | 255,336 tokens: read at 1,429 tokens/s (3 minutes), decode 43.2 tokens/s | 192,275 tokens: read at 4,604 tokens/s (42 s), decode 85.6 tokens/s |

- At 196,608 tokens, the 3-bit file ran as fast as the 4-bit file at 102,400.
- At 262,144 tokens it loaded, but every request ran at less than half that speed. [ANALYSIS: the card was
  nearly full, and the Windows driver by default moves GPU memory to system memory when the card runs out; not
  confirmed.]
- Unsloth's own benchmark mix scores the two quants close together: 95.2% for `UD-IQ4_XS` and 94.0% for
  `UD-Q3_K_XL`, against 95.3% for the full model (Unsloth's Qwen4 guide, 2026-12-08).

## Reviewer bench

The reviewer roles of the proof and UI run configurations use Qwen 3.8 27B on OpenRouter at the effort `medium`.
To compare at no cost, `scripts/ygg-reviewer-bench.sh` gained a local mode (`--model local/NAME`): each session
gets the engine's configuration for a local reviewer and talks to the model server.

Each configuration ran 5 sessions on each of the bench's five leaves: P0 has no known fault, and P1 to P4 have one
planted fault each. The models were served from the local server, as above. Qwen4 refuses `medium`, so it ran at
`high` and at `low`.

| | Qwen 3.8, `medium` | Qwen4, `high` | Qwen4, `low` |
| --- | --- | --- | --- |
| Valid reports | 25 of 25 | 25 of 25 | 25 of 25 |
| Claims on P0 (no known fault) | 0 | 0 | 0 |
| Planted faults found (P1 to P4) | 20 of 20 | 19 of 20 | 20 of 20 |
| Other claims on P1 to P4 | 0 | 0 | 1 (minor) |
| Tokens out per session, mean of the leaves | 1.8k | 1.4k | 1.0k |
| Tokens in per session, mean of the leaves | 23.0k | 24.0k | 21.0k |
| Wall time, 25 sessions | 11 min 40 s | 9 min 52 s | 6 min 26 s |

- **The miss.** In one P3 session, Qwen4 at `high` read `server.js`, which holds the fault, and answered
  `{"findings": []}`.
- **The other claim.** On P4, one Qwen4 `low` session added a minor finding: logout answers 204 without a valid
  session. The brief says both "a missing or wrong session answers 401" and, for logout, "204". [ANALYSIS: an
  arguable reading of the brief, not an invented fault.]
- **The October baseline.** Hosted Qwen 3.8 found every planted fault and made no claim on P0 in the October bench
  (the journal entry of 2026-10-20 on choosing the reviewer model). Local Qwen 3.8 matched it here.

[ANALYSIS] The bench is at its ceiling: every configuration found nearly every fault, so 5 sessions a leaf cannot
separate them. It shows that Qwen4 at `low` reviews these leaves as well as Qwen 3.8 at `medium`, with about 45%
fewer tokens out. It does not show how Qwen4 reviews in a full run, where the October smoke runs saw hosted
Qwen 3.8 miss faults that the bench caught.

## Findings for the setup

- **The new llama.cpp build serves Qwen 3.8 unchanged.** Every preset key of its entry is in the new build, and
  it loaded and answered.
- **Qwen4 needs no chat-template fix.** It answered a request with a system message in mid-conversation, which
  Claude Code sends and Qwen 3.8's template refuses. The Anthropic Messages endpoint answered with a `thinking`
  block and a `text` block.
- **Qwen4 refuses the effort `medium`.** Its template accepts `xhigh`, `high`, `low` and `off`, and raises an
  error for any other level. A Qwen4 entry cannot copy a Qwen 3.8 entry that sets `medium`.
- **The measurement script named a model the router does not know.** `qwen-measure.py` sent `"model": "q"`,
  which the host server of October accepted and the router refuses. It now sends `QWEN_ALIAS` (default
  `qwen3.8-27b`).
- **The engine cannot pin cores.** It is rootless and has no cpuset control, so `podman build --cpuset-cpus`
  failed at the first step. The Containerfile's new `BUILD_JOBS` argument capped the build at 6 compile jobs; it
  took about 10 minutes.
- **The GPU setup was missing on the engine's machine.** `scripts/ygg-gpu.sh setup` installed the pinned toolkit
  and wrote the device spec; `check` then reported the card.

## Lessons

- [ANALYSIS] Qwen4-35B-A3B is an upgrade for the local coding setup on this evidence: faster at every measured
  size, faster on the task with both tools, and a slightly better fix. The evidence is one task with one run per
  configuration.
- [ANALYSIS] Context, not speed, is now the limit. At the 4-bit quant only about 0.7 GB of the card is free at
  102,400 tokens. The 3-bit quant reaches about 192K tokens at full speed; 262K tokens also needs the 2.2 GB that
  Windows holds on the card.
- [ANALYSIS] As a reviewer, Qwen4 at `low` matched Qwen 3.8 at `medium` on the bench, with fewer tokens. A role
  that switches must also change its effort, because Qwen4 refuses `medium`. On OpenRouter, Qwen4's output costs
  $0.36 per million tokens against $1.96 for Qwen 3.8 (OpenRouter's model list, 2026-12-09). The hosted Qwen4 is
  not the local quant, and was not benched.
- [ANALYSIS] The planner and designer roles were not compared.

## Sources

- Unsloth, [Qwen4 guide](https://unsloth.ai/docs/models/qwen4) and the
  [Qwen4-35B-A3B GGUF card](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) (both read 2026-12-09).
- llama.cpp, tag [`b12973`](https://github.com/ggml-org/llama.cpp/tree/b12973) (`common/arg.cpp` for the preset
  keys).
- The October notes: [2026-10-19-local-qwen-notes.md](2026-10-19-local-qwen-notes.md).
