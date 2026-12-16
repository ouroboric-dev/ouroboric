---
description: Drive the plan-review-implement-review loop with local Qwen subagents (stops for your approval after the plan)
agent: build
subagent: false
---

Drive the loop below for this goal: $ARGUMENTS

You are the parent session on the local model. The planner and reviewers are your
`planner`, `reviewer-spec` and `reviewer-quality` subagents; implementation slices
go to fresh `general` subagents (they inherit your model and can edit). Work
through the stages in order, waiting for each background subagent's report before
continuing. If a subagent returns empty: re-ask the same session once; if still
empty, dispatch a fresh subagent with the same packet (up to 2 fresh attempts);
log every attempt in the packet timings; only then tell the user and stop. On a provider dispatch error (e.g. only `"auto"` is supported for `tool_choice`), re-ask the same session once, then dispatch a fresh session once, then stop and report; log each attempt with its duration and result (error|ok) in the manifest entry. At
Stage 0 create your run dir `/tmp/opencode/qwen-loop-runs/<yyyyMMdd-HHmm>-<slug>/`
and keep every packet, plan, review and capture there (below: "run dir"); those
files are your working memory between stages and the frozen record of this run —
you may write there, nowhere else outside a dispatched task. Never reuse another
run's dir.

**Stage 0 — packet.** Restate the goal in 2–3 sentences. Record the base ref
(`git rev-parse HEAD`) and your start time (`date +%s`). Find this repo's check
commands (its AGENTS.md, Makefile, CI config — read the headers, grep first). Your
own Stage-0 exploration is checks and base only: grep first, read slices
(offset/limit about 200 lines), never whole files. Deep repo exploration belongs
to the planner subagent, which gets pointers, not your findings — duplicating
its reading in your context is the parent-bloat failure this rule exists to
prevent (measured: 73K parent tokens before Gate 1 on the clean run). If
the goal or the checks are unclear, ask the user one question with your proposed
default, then continue. At every stage transition, append that stage's elapsed
seconds to the packet's timings section — Stage 7's evidence comes from it.
Record in the packet: field sources — for every field the output writes, its
exact source path in tokens/config; for derived fields, source file plus
extraction rule. And the exact pre-commit incantation: derive the repo slug
from origin (github.com/OWNER/REPO); when origin is a local path, append
`--repo OWNER/REPO`; write the full command into the checks list. Before the
first suite run, bootstrap the test venv from ci.yml's exact pins (read the CI
workflow; install those versions, nothing custom) and record it in the packet.
Capture every suite run in the one form: three stamp lines first — `pwd=...`,
the `git rev-parse HEAD` line, and `git status --porcelain` output — then the
command, its output, and `exit=<code>` (`cmd >file 2>&1; echo exit=$? >>file`
after the stamp); grep `FAIL` from the capture; never re-run blind. The same
three stamp lines go at the top of every capture a subagent writes.
Classify the run by scope × risk and record both in the packet: scope s/m/l from
the expected diff and task count; risk high when the work touches a contract or
exact text, generated formats, input parsing/validation, security/auth/data,
migrations, concurrency, or ambiguous acceptance criteria, else low. Start from
the scope tier, then bump for high risk (s→m, m→l). If unsure, scope m. The
effective tier drives the skips below; say it in the Stage 6 report.
Replay: if the goal starts with `--from=<dir>`, that dir is a frozen baseline
(manifest.json + artifacts). Read its manifest first and record a replay entry
in your run manifest. If it holds plan.md, skip Stages 1–2: use its plan (gate
block included) and plan-review.md, and go to Gate 1 presenting the frozen gate
decisions for the user's approval. If it holds diff.patch, skip Stages 1–3:
take base/head from its manifest, acceptance criteria from the plan its
manifest references, and start at Stage 4 with the frozen diff as the change
under review.
Freeze: at every stage completion, append one entry to `<run-dir>/manifest.json`
(a JSON array; use python3 to append safely): {stage, agent, model, effort,
attempts, inputs with sha256 (via sha256sum), outputs with sha256, duration_s,
base_commit}. `attempts` is the dispatch count for the stage (1 when no retry
happened). `duration_s` is required on every entry: compute it from the
epoch timestamps in your packet before appending; leave it null only when no
timestamps exist for that stage. A harness-check entry (precheck, fix-round
precheck) also records `checks`: {fast|guide|tools: {dur_s, exit}} — each
check's measured duration and exit — so a later retro can attribute stage time
to checks vs. work. Entries are append-only; a frozen artifact is
never edited — a correction is a new run.

**Stage 1 — plan.** Dispatch `planner` with the packet: goal, constraints, check
commands, scope limits. Write its plan verbatim to `/tmp/opencode/qwen-loop-runs/<run-id>/plan.md`.

**Stage 2 — plan review.** Skip only on effective tier S (small scope, low risk);
record the skip in the manifest. Otherwise derive a requirements checklist from
the goal (one line per requirement). Dispatch `reviewer-spec` with that checklist
and the plan file. Write its report to `/tmp/opencode/qwen-loop-runs/<run-id>/plan-review.md`.

**Gate 1 — human approval.** Present: the plan, the review findings, and your
proposed resolution for each blocker/major. Then STOP and wait for the user's
go / changes / no-go. Apply any gate amendments to `plan.md` (add a short
"Gate decisions" block at the top and edit superseded sentences in the task bodies to match it;
the implementers read the whole file).

**Stage 3 — implement, one task at a time.** For each task in plan order, dispatch
a fresh `general` subagent whose prompt is: the gate block, that one task section
verbatim, and these rules — test first (write the named test, run it, see it fail),
then implement; run the targeted shard (SHARD=dm or the repo equivalent, covering
the cumulative touched area) for the TDD cycle — never the full suite inside an
implementer dispatch — captured to a file with the three stamp lines (pwd, HEAD,
`git status --porcelain`) on top, grepping `FAIL` with context from the
capture; a guide check only when the task names it;
read files in slices (grep first, offset/limit about 200 lines); commit only the
files the task names, with a clear message; do not open a pull request. After each
dispatch returns, verify the commit exists (`git log --oneline -1`) and the tree is
clean before the next task. For any task output outside the worktree, copy the artifact into the run dir at task completion and list it in the manifest outputs and Stage-4 packet inputs. Your own between-task verification is the targeted
shard + guide only; the harness runs the full suite once per candidate tree at
Stage 4 and again after a fix commit, before closures.

**Stage 4 — reviews.** Write the diff to `/tmp/opencode/qwen-loop-runs/<run-id>/diff.patch`
(`git diff <base>..HEAD`) — required packet input: Stage 4 does not start without it in the
run dir, listed in both reviewer manifest entries. Precheck (parent, before dispatching): record HEAD; run the fast
shard, the guide check, and the full tools suite against exactly this HEAD, captured to
`/tmp/opencode/qwen-loop-runs/<run-id>/precheck.log` and every per-check capture stamped
with pwd, the HEAD hash and `git status --porcelain` — fast shard
first (SHARD=dm or repo equivalent), then guide, then the full tools suite once for this
candidate, plus grep that every test the plan names exists in the
test files and that the diff's file list matches the plan's Files lists. Include precheck.log
in both reviewer packets as current execution evidence, and tell reviewers shell is denied
except their allowlist: cite the capture, never attempt other shell. If criteria extraction
is empty, name the plan as the criteria source in the spec packet instead of passing an empty
file. Dispatch `reviewer-spec` (packet: every task's
acceptance criteria + the diff file; state that where the gate block/wider plan and a task
section disagree the gate block wins and refusal classes it names are criteria, not extras),
wait, then `reviewer-quality` (packet: the
diff file + repo rules) unless effective tier S, where quality is skipped and the skip is
recorded. Write both reports under `/tmp/opencode/qwen-loop-runs/<run-id>/`.

**Stage 5 — fix rounds, at most two.** For each round: dispatch a fresh `general`
subagent with the open findings verbatim (ids included), the run's requirements
anchor verbatim — the packet in a full run, the frozen plan in a plan replay, the
frozen diff in a diff replay — and the same test-first / targeted-shard-only rules
(no full suite in the dispatch); a fix that satisfies a finding but contradicts
the anchor is wrong. List the anchor in the round's manifest inputs. Order the
red before the source: write the final test text before the red capture; do not
edit source before the red is captured on the current HEAD; if test text changes
after the red, re-capture the red. Every capture carries the three stamp lines
(pwd, HEAD, `git status --porcelain`). Commit. Then you recapture
fast + guide + full tools at the new HEAD into `fix-round<N>-precheck.log` (stamped) and
include it in the closure packet. Then re-dispatch the same-axis reviewer with the
prior ids — a finding closes only with proof it cites. Closure is that filed
reviewer verdict per axis: your own green check runs are precheck evidence and
never substitute for the closure dispatch. Stop early when no blocker
or major is open; after round two, stop regardless and list what remains.

**Stage 6 — report.** First check your manifest: a closure entry per axis,
diff.patch present, duration_s filled (or honestly null with the packet epochs
absent). Verify the latest harness check capture is stamped with final HEAD and
name its fast/guide/tools exits; a stale or missing capture, a tier skip, or a
failing tools check is a residual/deviation — do not pass silently. Then: diff stat against the base, checks you ran and their
results, a findings table (id, severity, status: closed/open), residual risks and
the three open choices if any, the run dir path, and the exact next step you
suggest (usually: review the diff, then push and open a PR). Do not push or open a PR unless the
user told you to in this session. Then continue straight to the Stage 7 decision — do not
wait for the user between the report and that decision.

**Stage 7 — retro (report-only, tier-gated).** Run the retro when effective tier is L, when
the user asked for it, or on tier M when an anomaly occurred (any retry/empty/invalid return,
an open blocker/major residual, a failing or stale tools check, or a waived closure). On
tier S run it only when the user asked. When skipped, record a `7-retro` manifest entry with
verdict `skipped-tier-<tier>` and say so in the report. When run, assemble `/tmp/opencode/qwen-loop-runs/<run-id>/retro-input.md`:
the goal, base ref, diff stat and files changed, the stage timings from your
packet, the Stage 6 check results, and the findings table. When the retro runs, dispatch the `retro`
subagent on that packet (it reads the plan and review reports too), write its
report verbatim to `/tmp/opencode/qwen-loop-runs/<run-id>/retro.md`, and present its candidates
to the user. Then STOP. Hard rule: never implement a retro candidate in this
session — the retro is the user's decision input, and an accepted candidate
starts afterwards as its own new loop or task. If the user tells you to do one
now, confirm its scope as a new goal first.
