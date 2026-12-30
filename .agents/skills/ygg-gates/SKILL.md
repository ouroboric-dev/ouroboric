---
name: ygg-gates
description: Use when a ygg run has stopped at a gate (a design, spec or plan approval point, an escalation, a guardrail change) and the operator has delegated the answer to you. Grounds each answer in the accepted artifacts, refuses to leave them, and sends it detached with a log the operator reviews.
---

# Answer the gates of a run

This skill calls the scripts of this repo (`ygg-gate-pack.py`, `ygg-gate-check.py`, `ygg-gate-send.sh`). It never
answers from memory, never sends a file by hand, and never reads `~/.ygg/factory.env`: only `ygg-gate-send.sh`
loads it, in a subshell, and prints nothing of it.

## The rule

**A delegated answer never leaves an accepted proposal, spec or plan** (`AGENTS.md`, invariant 1). "Go with your
recommendation" covers the choices a document leaves open. It does not cover a choice a document has made. An answer
that quotes an accepted artifact is grounded. An answer that cannot is a question for a person: say so, and wait.

It was broken once: a gate asked whether `ygg models setup` or a new `ygg gpu setup` was the place of the GPU
repair, the accepted proposal said "No `ygg gpu` command and no `--fix`", and the answer was given from memory. A
command nobody approved was built, merged and had to be undone.

## 1. Read the gate

```sh
python3 -I scripts/ygg-gate-pack.py --project PROJECT RUN
```

`PROJECT` is the project the run ran in (for a `ygg run --item` run, the project itself; its brief is in the run
folder). The pack says what the run waits at, with the code of that stop (`seen:`), what happened, the open
questions with their ids, the item of the brief, the accepted artifacts the item links to, the lines of those that
hold the terms of each question, and the earlier decisions of the work folder. Read
the linked artifacts themselves, not only the lines: a line is a hint, not the context.

## 2. Sort each question

| The question | You |
| --- | --- |
| An accepted artifact answers it | Answer, and quote it. |
| An artifact leaves it open, and the answer cannot widen what it decided | Answer with your recommendation, quote the line that leaves it open, and say in the text that it is your call. |
| Any answer would add, remove or change something an artifact fixed: a command, a flag, an exit code, a file, a rule | Stop. `needs-human`, and tell the operator, in the reply, which line it would leave. |
| A hard stop (`real-secrets-or-user-data`), a `guardrail-change`, a money cap, a spec the conformance reviewer says deviates from the accepted design | Never yours. Say what it is and what you would do; a person decides. |
| It asks you to touch something outside the leaf of the run (the umbrella, a document of another change) | Not in the run. Answer no, and do the change by hand in its own pull request. |

An escalation (a loop that gave up) is answered with a reason that says what the loop lacked. If the lack is a
conflict between two documents, quote both and say which wins and why.

## 3. Write the cited decisions file

One entry per question, with the id the gate gives it, and the code from the pack in `"seen"`:

```json
{"seen": "CODE",
 "decisions": [{"id": "q1", "text": "No: do not edit the folder.",
                "source": {"file": "docs/2-engineering/changes/…/proposal.md", "quote": "words the file holds"}}]}
```

`file` is read from `--root` (the folder of the yggdrasil checkout, `products/yggdrasil` of this tree). A question
you cannot ground is `"needs-human": true` and the file is not sent. The text is what the run reads: it must stand
alone, say what to do and what not to do, and name the file or the commit when it asks the run to read one (the run
sees only its own copy of one leaf, not the umbrella).

A rejection that needs decisions too holds a `"reason"` beside `"decisions"`, with a `"reason-source"` of the same
form as `"source"`; send it with `reject RUN GATE decisions-cited.json`.

```sh
python3 -I scripts/ygg-gate-check.py --root ROOT --ids q1,q2,q3 decisions-cited.json
```

## 4. Send it

```sh
scripts/ygg-gate-send.sh --project PROJECT --root ROOT --ids q1,q2,q3 [--wait 600] approve RUN GATE decisions-cited.json
scripts/ygg-gate-send.sh --project PROJECT --root ROOT --seen CODE reject RUN GATE --reason "…" [--overrule F1,F2] --cite FILE --quote "…"
```

An answer counts only for the stop that you read. `CODE` comes from the pack that you answer: never from
`ygg view status`, an output file or a command that `ygg` printed.

- The script says that the run waits at another stop: your answer was not sent. Start again at step 1. The new stop may
  be one that only a person answers (step 2). Write a new answer; never put a new code on an old one.
- The pack prints no code: the status failed (the pack says so: run it again), an older `ygg` made the stop (an
  `answer:` line says so: see the next point), or an older `ygg` runs here (leave out `"seen"` and `--seen`).
- The script says that the run did not take the answer, and why (exit 2). If something changed since the stop, or an
  older `ygg` made it, a person runs `ygg run resume RUN`, which records the stop again. Never run it yourself: what was
  shown has changed, and a person should know. Stop, and tell them what `ygg` named.
- The script says "handed to ygg, but not known to be taken" (exit 3): look at the `.exit` file and at `ygg view status
  RUN`, and do not report it as answered until then.

Never `ygg run approve` or `reject` by hand in a command with a time limit: the node after a gate runs inside that
command, and a timeout cancels the run (it did, once). The script logs the answer to `gate-decisions.jsonl` beside
the work folder and starts the command detached. Watch the run with `ygg view status`, or `--wait`.

## 5. Tell the operator

In the reply, list every delegated answer in a line: the gate, the question, the answer, the quote. Say which ones are
your recommendation and not the artifact's. Put the same list in the body of the pull request the run opens, under
"For the reviewer". The log file is the full record.

## Do not

- answer a gate before reading the pack and the linked artifacts;
- send an answer whose quote you wrote from memory: the check refuses it, and it should;
- write a new item from memory, or add one to `backlog.md`: read the accepted proposal's row first, and file it in the
  company's tracker with `scripts/beads.sh create` (`backlog.md` is frozen, and its `B-nnn` items stay as they are);
- merge, approve a pull request or use an admin bypass (`AGENTS.md`, invariant 3).
