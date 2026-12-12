---
title: Impeccable records with their context (plan)
status: draft
date: 2026-12-12
related: [../../../1-company/design/2026-12-12-impeccable-records-context-design.md, ../../../../standards/urd/README.md]
style: procedure
---

# Impeccable records with their context: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** every Impeccable record carries a checked context sidecar and appears in a generated index; odin
generates named fixtures from templates; a judging folder makes blind judging one script; Urd's text says it all;
the ten existing records are backfilled.

**Architecture:** four slices, each merged before the next one that needs it.

1. **Slice 1** (`ouroboric`): the records tool. A new module `scripts/impeccable_context.py` reads, writes,
   validates and compares sidecars. `impeccable-record.py` uses it to write sidecars, check them and render the
   index. The compare scripts move in. Urd's text and the brief template.
2. **Slice 2** (`odin`): `cmd/impeccable-fixture` (`generate`, `capture`, `hold`), the fixture
   `waiting-contract-gate/1` with three states, and the first scope. Only new paths, so it may merge before
   odin#180.
3. **Slice 3** (`ouroboric`): `scripts/impeccable-judging.sh`, which makes a judging folder and its `serve.sh`.
   Needs slice 2 on odin main.
4. **Slice 4** (`odin`): the backfill of the ten records, their `judged/` tags and the index. Needs odin#180
   merged and slice 1 on ouroboric main.

**Tech Stack:** Python 3.11+ standard library only, run as `python3 -I` (the records tool and compare scripts);
bash with the `scripts/tests/*.test.sh` conventions; Go (odin's module `github.com/ouroboric-dev/odin`, its
`internal/ledger`, `internal/run`, `internal/lock`).

**Spec:** `docs/1-company/design/2026-12-12-impeccable-records-context-design.md` (approved by the founder on
2026-12-12). Section numbers below (§6, §7, ...) are the design's.

## Global Constraints

- Sidecar: `<record>.context.yaml` next to the record; `schema: impeccable.record-context/v1` (§6).
- Field names, exactly: `schema`, `build.tree`, `build.commit`, `subject.fixture`, `subject.fixture_source`,
  `subject.runs`, `subject.states.<name>.how`, `subject.states.<name>.since`, `subject.states.<name>.last_visit`,
  `scope`, `impeccable`, `judge_saw`, `compares_with`, `note`.
- `how` is one of `generated`, `faked-in-browser`, `live`. `judge_saw` is `[none]` or a list drawn from `memory`,
  `earlier-report`, `unknown`.
- Hashes (`build.tree`, `build.commit`, `subject.fixture_source`) are full 40-hex; a shorter one is refused.
  `build.tree` is required and may not be `unknown`; any other field may be `unknown`.
- Comparison fields that must be equal (§7): the kind, `subject.fixture`, `subject.runs`, `subject.states` (names,
  `how`, `since`, `last_visit`), `subject.fixture_source`, `scope`, `impeccable`. Absent on both sides is equal;
  `unknown` on either side fails. `judge_saw` and `build` are not compared.
- Tag: `judged/<first 12 hex of build.tree>` on the judged commit, pushed with `scripts/as-bot.sh <repo> git push`.
  The tool prints the command; it never pushes.
- Status words the tool prints: `recorded`, `kept`, `REFUSED`, `MISSING`, `NO CONTEXT`, `BAD CONTEXT`,
  `NOT COMPARABLE`, `STALE INDEX`, `UNTAGGED`, `TREE MISMATCH`, `TAG`.
- Never in a sidecar, `judging.yaml`, brief, fixture or index: a session id (a UUID,
  `[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}`), `claude.ai`, a scratchpad path (`/tmp/claude-`),
  a `Claude-Session` trailer, or the operator's name (`CHECK_REPOS_OPERATOR`, as `impeccable-record.py` finds it).
- A record is never rewritten, and neither is a sidecar (§6).
- Fixture names are `<id>/<version>`; a merged version never changes; its golden digest never changes (§9.1).
- Every time a fixture writes is UTC and derived from durations; "now" is the generator's clock (§9.2).
- The ledger is written only through `internal/ledger` (`Open`, `Append`); run state only through
  `internal/run` (`LoadState`, `Save`).
- Operator scripts serve any operator: no personal path or account in a committed file
  (`scripts/check-repos.sh --check operator`).
- Never read `huldra` or any hidden suite.
- Every change goes through a branch and a pull request: push with `scripts/as-bot.sh <repo> git push`, open with
  `scripts/pr-open.sh`, auto-merge off. Nothing touches odin#180's branch.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and carry no session link.
- Tasks that read session logs or the learning workspace (Tasks 9 and 14) are done by the main session, never
  by a subagent. Only the values they find go into files.

## Review Focus

1. **Two new reports, context flags, no `--report`.** A round makes a critique and an audit at once; flags meant
   for one must not land on both. Expected: `NO CONTEXT ... more than one new report: name one with --report`,
   nothing written. Test in Task 3.
2. **A comparison with `unknown` on one side.** The backfill has many `unknown` fields. Expected: `NOT COMPARABLE`
   naming the field, never a pass. Test in Task 2.
3. **A fresh clone that lacks the judged commit.** `--check` must not crash or fail on `TREE MISMATCH` when the
   commit does not resolve; it skips the tag and tree check for that record. Test in Task 4.
4. **A generator run under another time zone, or with `--since 0`.** Times must be UTC, and `--since 0` puts the
   last event at the generator's clock exactly. Test in Task 7.
5. **`serve.sh` run twice.** The URL keys change on each start; the brief must hold only the latest URLs, not both
   sets. Test in Task 12.

---

## Slice 1: the records tool, in `ouroboric`

### Task 1: the sidecar module

**Files:**

- Create: `scripts/impeccable_context.py`, `scripts/tests/impeccable-context.test.sh`

**Interfaces:**

- Produces, in `scripts/impeccable_context.py`:
  - `SCHEMA = "impeccable.record-context/v1"`, `HOWS = ("generated", "faked-in-browser", "live")`,
    `SAW = ("none", "memory", "earlier-report", "unknown")`.
  - `loads(text: str) -> dict` and `dumps(ctx: dict) -> str`: the YAML subset below. `loads` raises
    `ValueError("line N: ...")` on anything outside it.
  - `problems(ctx: dict, operator_names: list[str]) -> list[str]`: every rule of §6 and the forbidden content of
    the Global Constraints, one message each (`"build.tree: not a full 40-hex hash"`, `"holds a session id"`).
  - `context_path(record_path: str) -> str`: `<record>.context.yaml` (the record's name plus `.context.yaml`).
- The subset `dumps` writes and `loads` reads: block mappings indented by two spaces; flow lists of plain scalars
  (`[a, b]`); flow mappings of plain scalars (`{how: generated, since: 1d15h}`); plain scalars made of
  `[A-Za-z0-9._/:+-]`; double-quoted scalars with JSON escapes. `dumps` always double-quotes `note` and `scope`,
  and writes the keys in the order of the Global Constraints.

- [ ] **Step 1: Write the failing tests** (`impeccable-context.test.sh`, same conventions as
  `impeccable-record.test.sh`; cases call the module through `python3 -I -c`):
  - `c_roundtrip`: the design's §6 example (with real 40-hex values) gives back the same text through
    `dumps(loads(text))`.
  - `c_bad_yaml`: a tab indent, an anchor (`&a`) and a multi-line scalar each raise `ValueError` with a line number.
  - `c_short_hash`: `build.tree: 74c21c9` gives `"build.tree: not a full 40-hex hash"`.
  - `c_tree_unknown`: `build.tree: unknown` gives a problem; `impeccable: unknown` gives none.
  - `c_how`: a state with `how: mocked` gives `"subject.states.waiting.how: not one of generated, faked-in-browser, live"`.
  - `c_saw`: `judge_saw: [none, memory]` gives `"judge_saw: none stands alone"`.
  - `c_forbidden`: a `note` holding a UUID, `claude.ai/code`, `/tmp/claude-1000/x` or the operator `alice` gives
    one problem each.
- [ ] **Step 2: Run** `bash scripts/tests/impeccable-context.test.sh`. Expected: every case FAIL.
- [ ] **Step 3: Implement** the module. Standard library only.
- [ ] **Step 4: Run the tests.** Expected: every case ok.
- [ ] **Step 5: Commit** both files: "impeccable_context: read, write and check a record's context".

### Task 2: the comparison check

**Files:**

- Modify: `scripts/impeccable_context.py`, `scripts/tests/impeccable-context.test.sh`

**Interfaces:**

- Produces: `not_comparable(kind_a: str, a: dict, kind_b: str, b: dict) -> list[str]`: the dotted names of the
  fields that differ or are `unknown` on either side, in the order of §7's table (`["kind"]`, `["subject.runs"]`,
  `["subject.states.waiting.since", "scope"]`). Empty means comparable.

- [ ] **Step 1: Write the failing tests:**
  - `c_same`: two contexts differing only in `build` and `judge_saw` give `[]`.
  - `c_kind`: the same context as `critique` and `audit` gives `["kind"]`.
  - `c_runs`: the 24 → 26 case (§15's subjects for 22-09-03Z and 02-04-13Z) gives a list holding `subject.runs`.
  - `c_unknown`: `impeccable: unknown` on one side gives `["impeccable"]` (Review Focus 2).
  - `c_absent`: `since` absent on both sides of a live state gives `[]`; absent on one side gives the field.
  - `c_last_visit`: `last_visit: at-plan-gate` against `at-spec-gate` gives `["subject.states.waiting.last_visit"]`.
- [ ] **Step 2: Run the tests.** Expected: the new cases FAIL.
- [ ] **Step 3: Implement `not_comparable`.**
- [ ] **Step 4: Run the tests.** Expected: every case ok.
- [ ] **Step 5: Commit:** "impeccable_context: the comparison check (option B)".

### Task 3: recording with context

**Files:**

- Modify: `scripts/impeccable-record.py`, `scripts/tests/impeccable-record.test.sh`

**Interfaces:**

- Consumes: Task 1's `dumps`, `loads`, `problems`, `context_path`.
- Produces, on the command line of `impeccable-record.py`:
  - context flags: `--tree`, `--commit`, `--fixture`, `--fixture-source`, `--runs A,B`,
    `--state NAME=HOW[,since=D][,last_visit=V]` (repeatable), `--scope`, `--impeccable`, `--judge-saw A,B`,
    `--compares-with RECORD` (repeatable, a file name in the same kind's folder), `--note`;
  - `--report NAME` (a report's file name), `--judging DIR`, `--context-for RECORD` (a path under
    `.impeccable/records/`).
  - `--judging DIR` reads `DIR/judging.yaml` (Task 1's subset: `kind`, `build`, `subject`, `scope`, `brief`,
    `impeccable`, `judge_saw`) and the reports in `DIR/build/.impeccable/`, with `--from-root DIR/build`. Flags
    override its fields.
  - `--commit` alone sets `build.tree` from `git -C REPO rev-parse <commit>^{tree}`; a commit that does not
    resolve needs `--tree`.
  - After each recorded record whose commit is known: `TAG judged/<tree12> <commit>: scripts/as-bot.sh <repo> git
    push origin <commit>:refs/tags/judged/<tree12>`, where `<repo>` is the basename of `REPO`'s `origin` URL
    without `.git`.

- [ ] **Step 1: Write the failing tests** (extend `impeccable-record.test.sh`; the test repo is a `git init` with
  one commit, so `--commit HEAD` resolves):
  - `c_no_context`: a new report and no context gives `NO CONTEXT .impeccable/critique/x.md`, exit 1, nothing
    written.
  - `c_flags`: `--commit HEAD --runs r1 --state waiting=live --scope s --impeccable 4.13.8 --judge-saw unknown`
    writes the record and a sidecar whose `build.tree` is the commit's tree, and prints `recorded` then a `TAG`
    line.
  - `c_two_reports`: two new reports with flags and no `--report` give `NO CONTEXT ... more than one new report:
    name one with --report`, nothing written (Review Focus 1). With `--report`, only the named one is written.
  - `c_judging`: a folder with `judging.yaml` and two reports under `build/.impeccable/` records both, each with a
    sidecar from `judging.yaml`; `--note` adds a note to both.
  - `c_context_for`: an existing record without a sidecar gets one; run again, it prints `kept` and does not
    rewrite the sidecar.
  - `c_bad_flags`: `--state waiting=mocked` gives `BAD CONTEXT` with Task 1's message, nothing written.
  - `c_refuses_operator`: `--note 'seen by alice'` gives `REFUSED`, nothing written.
  - The existing cases pass context flags, and still pass.
- [ ] **Step 2: Run** `bash scripts/tests/impeccable-record.test.sh`. Expected: the new cases FAIL.
- [ ] **Step 3: Implement.** Keep the header comment's contract up to date with the new flags and words.
- [ ] **Step 4: Run the tests.** Expected: every case ok.
- [ ] **Step 5: Commit:** "impeccable-record.py: a record is written with its context sidecar".

### Task 4: the check and the index

**Files:**

- Modify: `scripts/impeccable-record.py`, `scripts/impeccable_context.py`, `scripts/tests/impeccable-record.test.sh`

**Interfaces:**

- Consumes: Task 2's `not_comparable`.
- Produces: `render_index(records_dir: str) -> str` in `impeccable_context.py`, and `--index` on the command line.
  The index is `.impeccable/records/README.md`, written after every run that records something, and by `--index`.
- The index is exactly the design's §8 layout: the generated-by comment, `# Impeccable records`, and the table
  with columns `Date | Kind | Score | Build (tree, commit) | Subject | States | Judge saw | Compares with`, rows
  sorted by the record's `timestamp`. A date links to the record (relative path). Score is
  `total_score/max_score`, `?` when either is missing. A judge that saw anything but `none` gets a space and `⚠` after its list. States with
  no `last_visit` end with `(last visit not controlled)`.

- [ ] **Step 1: Write the failing tests:**
  - `c_check_no_context`: a record without a sidecar gives `NO CONTEXT`, exit 1.
  - `c_check_bad`: a hand-edited sidecar with a short tree gives `BAD CONTEXT`, exit 1.
  - `c_check_compare`: a record that `compares_with` one of another run gives `NOT COMPARABLE <a> -> <b>:
    subject.runs differ`, exit 1.
  - `c_check_tree`: a sidecar whose commit resolves but whose tree is another gives `TREE MISMATCH`; with the
    right tree and no tag, `UNTAGGED`; with the tag, nothing.
  - `c_check_fresh_clone`: a sidecar whose commit does not resolve gives neither (Review Focus 3).
  - `c_index`: two records give the §8 rows in timestamp order; an audit without `max_score` shows `?`.
  - `c_stale`: a hand edit to `README.md` gives `STALE INDEX`, exit 1; `--index` fixes it.
- [ ] **Step 2: Run the tests.** Expected: the new cases FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests** (both test files). Expected: every case ok.
- [ ] **Step 5: Commit:** "impeccable-record.py: --check reads the context; a generated index".

### Task 5: the compare scripts move in

**Files:**

- Create: `scripts/compare-critiques.py`, `scripts/compare-audits.py` (from the learning workspace's `assets/`,
  copied by the main session), `scripts/tests/compare-records.test.sh`

**Interfaces:**

- Consumes: Task 1's `loads`, `context_path`; Task 2's `not_comparable`.
- Produces: `compare-critiques.py [--anyway] OLD.md NEW.md` and the same for audits. Without both sidecars, or
  when `not_comparable` is not empty, each prints `NOT COMPARABLE: <fields>` and exits 1. With `--anyway` it prints
  `WARNING: not comparable: <fields>` first, then the comparison as today.

- [ ] **Step 1: Write the failing tests:** two critique records with comparable sidecars print the scores side by
  side; with different runs, `NOT COMPARABLE: subject.runs` and exit 1; with `--anyway`, the warning line then the
  scores. The same three for audits.
- [ ] **Step 2: Run** `bash scripts/tests/compare-records.test.sh`. Expected: FAIL.
- [ ] **Step 3: Copy the scripts in, add the check** before the comparison, and check them with
  `scripts/check-repos.sh --check operator`.
- [ ] **Step 4: Run the tests.** Expected: ok.
- [ ] **Step 5: Commit:** "compare-critiques.py and compare-audits.py: compare only what compares".

### Task 6: Urd's text and the brief template

**Files:**

- Create: `standards/urd/impeccable.md`, `standards/urd/impeccable-brief.md`
- Modify: `standards/urd/README.md` (the section "Impeccable's reports")

- [ ] **Step 1: Write `standards/urd/impeccable.md`** (front matter `status: accepted`, `style: spec`), covering
  §6 to §13 for the reader who records a review: the sidecar and its fields, the comparison rule, the index,
  fixtures and states, the judging folder and the brief, the `judged/` tag, and how to record (judge in a folder,
  copy with `--judging`, push the tag, record in the pull request of the work it measured). Three rules, with
  `Tightens: none`:
  - `## OU-UR-02 (MUST) An Impeccable record has a context sidecar`
  - `## OU-UR-03 (MUST) An Impeccable judge is blind to earlier results`
  - `## OU-UR-04 (MUST) Two Impeccable scores are compared only when the comparison check passes`
- [ ] **Step 2: Write `standards/urd/impeccable-brief.md`** (front matter with `version: 1`). Placeholders, in
  `{{name}}` form: `{{kind}}`, `{{scope}}`, `{{build}}`, `{{states}}` (one line per state: name, URL, and the
  localStorage key and value to set before the first load), `{{fixture}}`. Fixed text: read nothing outside this
  folder (no memory, no `.impeccable/` history, no other checkout); the assessors set the scores; write the report
  in Impeccable's own format; do not open a Since Last Run comparison.
- [ ] **Step 3: Shorten the README section** to the place, the gitignore block and a link to `impeccable.md`. In
  `AGENTS.md`'s Scripts table, update the `impeccable-record.py` row (the context flags, `--judging`,
  `--context-for`, `--index`, the new status words) and add a row for the two compare scripts.
- [ ] **Step 4: Run** `pre-commit run --all-files`. Expected: check-standards passes and sees the three rules;
  markdownlint passes.
- [ ] **Step 5: Commit:** "Urd: Impeccable records keep their context; OU-UR-02 to OU-UR-04".

**Slice 1 ends:** push with `scripts/as-bot.sh ouroboric git push`, open the pull request with
`scripts/pr-open.sh`, and stop for the founder's review and merge.

---

## Slice 2: fixtures, in `odin`

### Task 7: the template format and `generate`

**Files:**

- Create: `cmd/impeccable-fixture/main.go`, `internal/fixture/template.go`, `internal/fixture/generate.go`,
  `internal/fixture/generate_test.go`, `internal/fixture/testdata/tiny/` (a two-event run, made by hand)

**Interfaces:**

- The template format (`fixture.yaml` plus `template/`):
  - `fixture.yaml`: `id`, `version`, `run` (the run id), `description`, `states` (a map of name to `{since,
    last_visit, adds}`, where `adds` is a ledger file under `states/` or empty), `last_visits` (a map of name to a
    duration from the run's start), `golden` (a SHA-256, Task 9).
  - In every text file of `template/`, `@@ROOT@@` stands for the output folder, and `@@T+<ms>@@` for the run's
    start plus `<ms>` milliseconds.
  - `template/proj/.factory/runs/<id>/ledger.jsonl` holds one event per line, without `schema`, `seq` or `prev`,
    with `"time":"@@T+<ms>@@"`.
  - `template/proj/.git` does not exist; `template/git.yaml` lists the project's commits (message, files) in order.
- Produces, in `internal/fixture`:
  - `type Template struct { ... }`, `Load(dir string) (*Template, error)`.
  - `Generate(t *Template, state string, since time.Duration, now time.Time, out string) error`. `since < 0` means
    the state's default. The run's start is `now - since - <the last event's offset>`; all times are UTC.
  - `Generate` writes `out/factory.yaml`, `out/store/`, `out/proj/` (a git repository built from `git.yaml` with
    `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE` fixed to `2026-01-01T00:00:00Z`), the ledger through
    `ledger.Open` and `Append` (each event keeps its own time), and `run.json` through `run.LoadState` and
    `Save` with its ledger anchor set to the ledger's `Head()`. It writes `out/visit.json`:
    `{"key": "ygg-graph-seen:<run id>", "value": {"ms": <unix ms>, "state": "<the run's state at that point>"}}`.
- Produces, on the command line: `impeccable-fixture generate <fixtures dir> <id>/<version> --state NAME
  [--since DURATION] --out DIR`. It prints `ygg graph --port <port> --project <DIR>/proj --run <id>` with the
  config flag that `ygg graph` takes for `DIR/factory.yaml`.

- [ ] **Step 1: Write the failing tests** on `testdata/tiny`:
  - `TestGenerateSameClock`: two generations with the same `now` are byte-identical, `.git` included.
  - `TestGenerateTwoClocks`: two clocks a day apart differ only in times and in the hashes that hold them.
  - `TestGenerateUTC`: with `TZ=America/Sao_Paulo` every written time ends in `Z` (Review Focus 4).
  - `TestSinceZero`: `--since 0` puts the last event's time at `now` exactly (Review Focus 4).
  - `TestLedgerVerifies`: `ledger.Verify` on the output passes with `run.json`'s anchor.
  - `TestNoPlaceholderLeft`: no `@@` remains in any output file.
- [ ] **Step 2: Run** `go test ./internal/fixture/`. Expected: FAIL.
- [ ] **Step 3: Implement** `Load`, `Generate` and the command.
- [ ] **Step 4: Run the tests**, and `go vet ./...`. Expected: PASS.
- [ ] **Step 5: Commit:** "impeccable-fixture: generate a run from a template".

### Task 8: `capture`

**Files:**

- Create: `internal/fixture/capture.go`, `internal/fixture/capture_test.go`
- Modify: `cmd/impeccable-fixture/main.go`

**Interfaces:**

- Produces: `Capture(project, runID, store string, out string) error` and `impeccable-fixture capture --project
  DIR --run ID --store DIR --out DIR`. It copies the run, the packs and realms it pinned, and the project's commits
  (as `git.yaml`); replaces every absolute path under the given folders with `@@ROOT@@/...`; replaces every
  RFC 3339 time inside the run's span with `@@T+<ms>@@`; strips `schema`, `seq` and `prev` from the ledger; and
  rewrites `graph_dir` and the realm dirs to point into the fixture's own store.
- Refuses (exit 1, nothing written) when, after the rewrite, any file still names a home folder, a session id or a
  scratchpad path; it prints each file and line.

- [ ] **Step 1: Write the failing tests:**
  - `TestCaptureRoundTrip`: `Capture` of a `Generate` output (from `tiny`) gives back `tiny`'s template.
  - `TestCaptureRefusesHome`: a transcript naming `/home/alice/x` that is not under the given folders is refused.
  - `TestCapturePackSame`: the captured pack's graph file has the run's `graph_sha256`.
- [ ] **Step 2: Run the tests.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit:** "impeccable-fixture: capture a run as a template".

### Task 9: `waiting-contract-gate/1` (main session)

**Files:**

- Create: `testdata/impeccable/fixtures/waiting-contract-gate/1/` (by `capture`),
  `testdata/impeccable/scopes/graph-editor-returning-operator/1.md`, `testdata/impeccable/states.yaml`,
  `internal/fixture/golden_test.go`

**Interfaces:**

- `testdata/impeccable/states.yaml`: the shared state names and what each means: `waiting`, `moved-on-gate`,
  `stalled-2h`, and the names the backfill uses, `done` and `running` (§15).
- The golden digest: SHA-256 over the sorted (path, bytes) pairs of `Generate(..., now = 2026-01-01T00:00:00Z)`
  for each state, stored in `fixture.yaml`'s `golden` per state.

- [ ] **Step 1: Capture** the practice fixture's run (`20261211-020655-265c40`) with Task 8's command, run by the
  main session. Drop the run files the viewer and `ygg doctor` do not read (transcripts, sandbox compose files,
  logs), keeping any file whose removal changes Step 4's result.
- [ ] **Step 2: Write the base state** `waiting` (`since: 1d15h`, `last_visit: at-plan-gate`, with
  `last_visits.at-plan-gate` the offset of the event where the run started waiting at `plan-gate`).
- [ ] **Step 3: Write the failing golden test** `TestGoldenWaitingContractGate1`: each state's digest equals
  `fixture.yaml`'s; then run it once to print the digests, and store them.
- [ ] **Step 4: Check by hand** that the generated fixture serves: `ygg doctor` against the generated project and
  `factory.yaml` (flags in `internal/cli/doctor.go`) reports no problem with the run; `ygg graph` serves it; the
  page shows the run waiting at `version-t001-contract-gate` for 1 d 15 h, and the pack as "same".
- [ ] **Step 5: Write the scope** `graph-editor-returning-operator/1.md`: "critique the graph editor page,
  internal/graphserve/page/page.html, in run mode and out of it (the returning operator)", with what the operator
  comes back for (the waiting gate, what changed since their last look).
- [ ] **Step 6: Run** `go test ./internal/fixture/` and `pre-commit run --all-files`. Expected: PASS. Then commit:
  "testdata: the fixture waiting-contract-gate/1 and the scope graph-editor-returning-operator/1".

### Task 10: the states `moved-on-gate` and `stalled-2h`, and `hold`

**Files:**

- Create: `testdata/impeccable/fixtures/waiting-contract-gate/1/states/moved-on-gate.jsonl`,
  `.../states/stalled-2h.jsonl`, `internal/fixture/hold.go`, `internal/fixture/states_test.go`
- Modify: `fixture.yaml` of the fixture, `cmd/impeccable-fixture/main.go`

**Interfaces:**

- A state's `adds` file holds events in the template's ledger form, appended after the base; it may hold one line
  `{"run": {...}}` first, a JSON merge into `run.json` (for `status`, `pending`, `pending_gate`).
- `moved-on-gate`: `version-t001-contract-gate` approved, then `version-t002`'s events up to its contract gate
  (start from `version-t001`'s, renamed), `pending: version-t002-contract-gate`. Default `since: 1d15h`.
- `stalled-2h`: `status: running`, no event added; default `since: 2h`.
- Produces: `impeccable-fixture hold <run dir>`: takes `lock.Take(<run dir>/lock)`, prints `holding <run dir>`, and
  keeps it until SIGTERM or SIGINT.

- [ ] **Step 1: Write the failing tests:**
  - `TestMovedOnGate`: the generated run's view (`internal/runview`) waits at `version-t002-contract-gate`.
  - `TestStalledHeld`: with `hold` running on the generated run, the view's state is `running`; without it,
    `interrupted`.
  - The golden test covers both states.
- [ ] **Step 2: Run the tests.** Expected: FAIL.
- [ ] **Step 3: Write the two `adds` files and `hold`**; store the new golden digests.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit:** "waiting-contract-gate/1: the states moved-on-gate and stalled-2h".

**Slice 2 ends:** push with `scripts/as-bot.sh odin git push`, open the pull request, and stop for the founder.

---

## Slice 3: the judging folder, in `ouroboric`

### Task 11: `impeccable-judging.sh`

**Files:**

- Create: `scripts/impeccable-judging.sh`, `scripts/tests/impeccable-judging.test.sh`

**Interfaces:**

- `impeccable-judging.sh --odin CHECKOUT --tree TREE-ISH --kind critique|audit --fixture ID/V --state NAME[,NAME]
  --scope ID/V [--since NAME=DURATION] [--fixture-from REF] [--out DIR]`. `--fixture-from` defaults to
  `origin/main`; `--out` to `mktemp -d` under `$TMPDIR`.
- It makes §10.1's folder: `build/` (`git -C CHECKOUT archive TREE-ISH`, then `.impeccable/` removed except
  `design.json` and `critique/ignore.md`), `bin/ygg` (`go build ./cmd/ygg` in `build/`), `bin/impeccable-fixture`
  and `fixtures/` (`go build ./cmd/impeccable-fixture` and `testdata/impeccable/` from `--fixture-from`, exported
  the same way), `brief.md` (Task 6's template filled, URLs left as `{{url:<state>}}`), and `judging.yaml`
  (Task 3's fields; `subject.fixture_source` is `--fixture-from`'s full commit; `impeccable` from the Impeccable
  skill's version as the `impeccable` script reports it; `judge_saw: [none]`).
- It prints the next steps: `cd <dir>/build`, run `../serve.sh`, start a fresh session there, give it `../brief.md`.

- [ ] **Step 1: Write the failing tests** with a fake `go` on `PATH` (it writes a stub binary) and a small git repo
  as the odin checkout:
  - `c_folder`: the folder holds the five parts; `build/.impeccable/records/` is absent; `design.json` is present.
  - `c_judging_yaml`: `judging.yaml` passes Task 1's `problems` and names the tree, commit and fixture source.
  - `c_no_dirty`: a tree-ish that is not a commit or tree is refused.
  - `c_clean`: nothing in the folder names the operator, a session id or a scratchpad path.
- [ ] **Step 2: Run** `bash scripts/tests/impeccable-judging.test.sh`. Expected: FAIL.
- [ ] **Step 3: Implement.** shellcheck clean.
- [ ] **Step 4: Run the tests.** Expected: ok.
- [ ] **Step 5: Commit:** "impeccable-judging.sh: a clean folder to judge a build blind".

### Task 12: `serve.sh`

**Files:**

- Modify: `scripts/impeccable-judging.sh` (it writes `serve.sh`), `scripts/tests/impeccable-judging.test.sh`

**Interfaces:**

- `serve.sh` (written into the folder): for each state, `bin/impeccable-fixture generate` into `fixture/<state>/`
  (removing an earlier one), `bin/impeccable-fixture hold` for `stalled-2h`, then `bin/ygg graph` on ports 8901
  upward, one per state, in the order given. It reads each URL from `ygg graph`'s output, and writes
  `brief.md` again from a kept `brief.template.md`, with the URLs and each state's `visit.json` filled in. On
  SIGINT it stops the servers and the holds.

- [ ] **Step 1: Write the failing tests** (fake `bin/ygg` prints a URL with a random key; fake
  `bin/impeccable-fixture` writes a `visit.json`):
  - `c_serve_brief`: after `serve.sh`, `brief.md` holds one URL per state and each state's localStorage key and
    value.
  - `c_serve_twice`: run twice, the brief holds only the second run's URLs (Review Focus 5).
  - `c_serve_hold`: `stalled-2h` starts a `hold`; SIGINT stops it.
- [ ] **Step 2: Run the tests.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests.** Expected: ok.
- [ ] **Step 5: Add a row** for `impeccable-judging.sh` to `AGENTS.md`'s Scripts table, and point Urd's
  `impeccable.md` at it. **Commit:** "impeccable-judging.sh: serve.sh generates the fixtures when serving starts".

### Task 13: one blind judging, end to end (main session, with the founder)

- [ ] **Step 1:** Make a folder for odin main's tree with `waiting-contract-gate/1`, all three states, scope
  `graph-editor-returning-operator/1`, kind `critique`.
- [ ] **Step 2:** The founder starts a fresh session in `<dir>/build`, runs `../serve.sh`, and gives it the brief.
- [ ] **Step 3:** Record the report in an odin branch with `impeccable-record.py --judging <dir>`; check the
  sidecar says `judge_saw: [none]` and the folder's fields. Check in the session's log, by the main session, that
  the judge read nothing outside the folder. Fix what the run shows in the script or the brief, in this slice.
- [ ] **Step 4:** Push slice 3 and open its pull request; the trial's record goes in the pull request of the work
  it measured, or is dropped if it measured none.

---

## Slice 4: the backfill, in `odin` (main session)

### Task 14: ten sidecars, their tags and the index

Starts when odin#180 has merged and slice 1 is on ouroboric main. Uses a new branch from odin main.

- [ ] **Step 1: Resolve the builds.** For each of c727824, acf7a57, 35d6cd3, cc3edd7, 017592a: find the commit in
  any local object store; if gone, the main commit with the same tree (pairs in `records-backfill.md`). Write down
  the full commit and tree hashes.
- [ ] **Step 2: Check the logs** of the older records' judging sessions for `judge_saw` (memory files, `.impeccable/`
  reports read before the report was written) and for the Impeccable version. Record `unknown` where nothing shows
  it. The 17-43-55Z and 18-14-53Z critiques are `[memory, earlier-report]` (already checked).
- [ ] **Step 3: Write each sidecar** with `impeccable-record.py --context-for <record>` and the values of design
  §15's table, the scope rule of §15 (the build clause dropped, said in `note`), and the four comparisons:
  14-40-44Z → 09-46-42Z, 18-14-53Z → 17-43-55Z (critiques), 18-10-08Z → 17-44-58Z (audits), and none for
  14-36-08Z, with its note.
- [ ] **Step 4: Run** `impeccable-record.py --check`. Expected: no output, exit 0, except `UNTAGGED` for each build.
- [ ] **Step 5: Push the five tags** with the commands the tool printed, then run `--check` again. Expected: exit 0.
- [ ] **Step 6: Commit** the sidecars and `README.md`: "The graph editor's Impeccable records say what they
  judged"; push with `scripts/as-bot.sh odin git push`; open the pull request; stop for the founder.
