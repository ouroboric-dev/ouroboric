---
title: One way in, piece 1, the principle and the standards (plan)
status: draft
date: 2026-12-13
related: [../../../1-company/design/2026-12-12-one-way-in-design.md, ../../../../standards/README.md]
style: procedure
---

# One way in: piece 1, the principle and the standards implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the charter's eighth principle, the company standard `standards/one-way-in.md` with OU-WI-01 to
OU-WI-09, `.ouroboric/**` in the guarded baseline, and three reporting checks in `scripts/check-repos.sh` for
OU-WI-01 to OU-WI-03.

**Architecture:** three pull requests, in this order.

1. `yggdrasil` guards `.ouroboric/**` in its own baseline (Task 1). It must merge first: a lower baseline holds
   every entry of the one above, and `check-standards` reads `ouroboric`'s `main`, so the company entry would fail
   `yggdrasil`'s lint the moment it merged.
2. `ouroboric`: the charter amendment, the standard and the company baseline (Task 2).
3. `ouroboric`: the checks `make`, `compose` and `ci` in `check-repos.sh` (Tasks 3 to 5). They are not default
   checks: they report until piece 6 makes every repo pass, and piece 6 adds them to the defaults.

Start after ouroboric#133 (the design and this plan) merges.

**Tech Stack:** Markdown and YAML (the standards), bash (`check-repos.sh` and its tests), GNU make 4.3 (probed
with `make -n` and `make -pn`), Python 3.11+ with PyYAML 6.0.4 (one helper that reads workflow files).

**Spec:** `docs/1-company/design/2026-12-12-one-way-in-design.md`, §5, §6, §7.5 and §10 piece 1.

## Global Constraints

- A rule heading is exactly `## <ID> (MUST|SHOULD|MAY) <title>`, followed by `Tightens: none` as its first non-blank
  line (`standards/README.md`). IDs: OU-WI-01 to OU-WI-08 are MUST, OU-WI-09 is SHOULD. Area code `WI`.
- The shared targets are exactly `help`, `check`, `test`, `lint`; the run targets exactly `up`, `down`, `logs`,
  `ps`. The files are exactly `Makefile` and `compose.yaml` at the repo's root. `make` with no target runs `help`.
- A check prints `PASS <repo> <check>[: <note>]` or `FAIL <repo> <check>: <rule ID> <reason>`, through the script's
  `ok` and `bad` functions. Check names: `make` (OU-WI-01), `compose` (OU-WI-02), `ci` (OU-WI-03).
- The new checks read local clones only (through `local_path`, as `reuse` and `agents` do), never GitHub, and are
  not in the default list.
- A `make` probe runs under `timeout 20`.
- Every `run:` step of a workflow is `make` with targets and nothing else: no `&&`, `;`, `|`, second command or
  extra line. `uses:` steps are free (design OU-WI-03: CI sets up, then runs `make`).
- Docs name no operator (invariant 9) and no company. New docs follow the docs standard's front matter;
  `standards/one-way-in.md` has `style: spec`.
- Each pull request goes out through `scripts/as-bot.sh <repo> git push` and `scripts/pr-open.sh`.

## Review Focus

1. **A repo with no local clone** passes nothing: each new check fails with `no local clone at <path>`, as `reuse`
   does. Tests in Tasks 3, 4 and 5.
2. **A Makefile whose parsing hangs** (a `$(shell ...)` that waits on a container engine) fails after 20 seconds
   with `make did not answer in 20 s`, and the script goes on to the next repo. Test in Task 3.
3. **A CI step that mixes `make` with anything else** (`make lint && npm test`, a second line, a pipe) fails and
   names the file and the step. Test in Task 5.
4. **A near-miss file name** (`makefile`, `GNUmakefile`, `compose.yml`, `docker-compose.yml`) fails and names the
   expected file. Tests in Tasks 3 and 4.
5. **A workflow file that is not valid YAML** fails with its name; the helper never crashes or passes it. Test in
   Task 5.

---

### Task 1: `yggdrasil` guards `.ouroboric/**`

**Files:**

- Modify: `yggdrasil/standards/hvergelmir/baseline.yaml` (the `guarded` list)

**Interfaces:**

- Produces: `yggdrasil`'s baseline holds `.ouroboric/**`, so Task 2's company entry merges without breaking its lint.

- [ ] **Step 1: Branch** `standards/guard-ouroboric-folder` in a `yggdrasil` worktree from `origin/main`.
- [ ] **Step 2: Add `.ouroboric/**`** to the end of `guarded`. Keep the other entries and their order.
- [ ] **Step 3: Verify:** `pre-commit run --all-files` passes in `yggdrasil` (check-standards against today's
  `ouroboric` main: a lower list may hold more).
- [ ] **Step 4: Commit, push, open the pull request** ("Guard .ouroboric/** ahead of the company baseline"), naming
  ouroboric#133 and this plan. Do not start Task 2's pull request before this one merges.

### Task 2: The principle, the standard and the company baseline

**Files:**

- Modify: `docs/1-company/charter.md` (`## Principles`)
- Create: `standards/one-way-in.md`
- Modify: `standards/README.md` (`## What this level adds`)
- Modify: `standards/hvergelmir/baseline.yaml` (`guarded`)
- Modify: `AGENTS.md` (the `## Map` line on standards)

**Interfaces:**

- Consumes: Task 1 merged.
- Produces: rule IDs OU-WI-01 to OU-WI-09, which Tasks 3 to 5 print in their failures.

- [ ] **Step 1: Branch** `standards/one-way-in` in an `ouroboric` worktree from `origin/main`.
- [ ] **Step 2: The charter.** Append principle 8 to `## Principles`, after "Narrow first.", with this text, and an
  amendment marker in the house form (`**Amended on YYYY-MM-DD:**`, the merge date) on the line before it:

  ```markdown
  8. **One way in.** People, agents and the factory build, run, test and use software through the same entry
     points, in the same environment. A tool may wrap them, never replace them.
  ```

- [ ] **Step 3: The standard.** Create `standards/one-way-in.md`: front matter (`title: One way in`, `status:
  accepted`, `date`, `related` to the charter and the design, `style: spec`); a short opening that quotes principle
  8 and links the design; then OU-WI-01 to OU-WI-09 with the titles and bodies of design §6, as rules. Fold in the
  design's decided and proposed paragraphs under each rule (the compose program in OU-WI-02; the leaf, umbrella and
  inputs in OU-WI-06; the guarded `.ouroboric/**` exception in OU-WI-07; `make engine-check` in OU-WI-04 from §8).
  Drop the design's **Decided**/**Proposed** markers, reasons and piece numbers. Requirement sentences follow
  ASD-STE100 (the `spec` style). Each rule ends with its `Check:` line.
- [ ] **Step 4: The listings.** Add `.ouroboric/**` to `standards/hvergelmir/baseline.yaml`'s `guarded`. Add a
  bullet to `standards/README.md`'s `## What this level adds`: "The [one-way-in standard](one-way-in.md): how
  people, agents and the factory use software, `OU-WI-01` to `OU-WI-09`." Add "one way in" to `AGENTS.md`'s
  standards line in `## Map`.
- [ ] **Step 5: Verify:** `pre-commit run --all-files` passes (check-standards, markdownlint, reuse), and
  `scripts/check-repos.sh --check operator ouroboric` prints `PASS`. Commit "Principle 8, one way in, and its
  standard".
- [ ] **Step 6: Prove the order, red then green.** Make a local "GitHub" folder (`<tmp>/ouroboric-dev/ouroboric`
  and `<tmp>/ouroboric-dev/yggdrasil`, bare clones whose `main` you set): `ouroboric` at Step 5's commit, `yggdrasil`
  at the `main` before Task 1. Run `python3 scripts/check_standards.py --root ouroboric-dev/ouroboric --repo
  ouroboric-dev/yggdrasil --github file://<tmp>/ <a yggdrasil checkout at that main>`. Expected: exit 1, the
  baseline's missing `.ouroboric/**` named. Again with `yggdrasil` at Task 1's commit: exit 0.
- [ ] **Step 7: Push and open the pull request**, with Step 6's two outputs as evidence.

### Task 3: The `make` check (OU-WI-01)

**Files:**

- Modify: `scripts/check-repos.sh` (header usage line, `check_make`)
- Test: `scripts/tests/check-repos.test.sh`

**Interfaces:**

- Produces: `check_make <repo>`; `make_has <dir> <target>` (exit 0 when `timeout 20 make -C <dir> -n <target>`
  exits 0; exit 124 on the timeout), reused by Task 4.

- [ ] **Step 0: Branch** `check-repos/one-way-in` in an `ouroboric` worktree from `origin/main`. Tasks 3 to 5 share
  it and one pull request.
- [ ] **Step 1: Write the failing tests.** A fixture root (`CHECK_REPOS_ROOT`) with one repo per case, each with a
  `Makefile` written by the test. Assert the first word of `check-repos.sh --check make <repo>`:
  - all four targets, default goal `help`: `PASS`;
  - `lint` missing: `FAIL`, and the line holds `OU-WI-01` and `lint`;
  - default goal `all` (the first rule is not `help`): `FAIL`, the line holds `default goal`;
  - no Makefile, but a `makefile`: `FAIL`, the line holds `Makefile`;
  - a `GNUmakefile` only: `FAIL`, the line holds `Makefile`;
  - no clone: `FAIL`, the line holds `no local clone`;
  - a Makefile with `X := $(shell sleep 30)`, run with the timeout overridden to 2 s through
    `CHECK_REPOS_MAKE_TIMEOUT=2`: `FAIL`, the line holds `did not answer`, in under 10 s.
- [ ] **Step 2: Run** `bash scripts/tests/check-repos.test.sh`. Expected: the new cases print `FAIL`; `unknown
  check: make`.
- [ ] **Step 3: Implement `check_make <repo>`** in `check-repos.sh`. The default goal comes from `make -pn`'s
  `.DEFAULT_GOAL := <name>` line. The timeout is `${CHECK_REPOS_MAKE_TIMEOUT:-20}`. Add `make` to the header's
  `--check` list, marked as not a default.
- [ ] **Step 4: Run** the test file. Expected: every case `ok`, and the existing cases still `ok`.
- [ ] **Step 5: Commit** "check-repos: the make check (OU-WI-01), reporting only".

### Task 4: The `compose` check (OU-WI-02)

**Files:**

- Modify: `scripts/check-repos.sh` (`RUNS`, `check_compose`)
- Test: `scripts/tests/check-repos.test.sh`

**Interfaces:**

- Consumes: `make_has <dir> <target>` (Task 3).
- Produces: `check_compose <repo>`; `RUNS=" "`, the Ouroboric repos that run software, empty until piece 6.

- [ ] **Step 1: Write the failing tests.** Cases and expected first word:
  - no `compose.yaml`, no `umbrella.yaml` with `runtime:`, not in `RUNS`: `PASS`, note `nothing to run`;
  - `compose.yaml` and a Makefile with `up`, `down`, `logs`, `ps`: `PASS`;
  - `compose.yaml`, `ps` missing: `FAIL`, the line holds `OU-WI-02` and `ps`;
  - `umbrella.yaml` with `runtime: niflheim-local` and no `compose.yaml`: `FAIL`, the line holds `compose.yaml`;
  - a repo in `RUNS` (set through `CHECK_REPOS_RUNS`) with no `compose.yaml`: `FAIL`;
  - only `compose.yml`, or only `docker-compose.yml`, in a runnable repo: `FAIL`, the line holds `compose.yaml`;
  - no clone: `FAIL`, `no local clone`.
- [ ] **Step 2: Run** the test file. Expected: the new cases fail; `unknown check: compose`.
- [ ] **Step 3: Implement `check_compose <repo>`.** Runnable means: a root `compose.yaml`, or a root
  `umbrella.yaml` with a top-level `runtime:` key, or the repo in `${CHECK_REPOS_RUNS:-$RUNS}`. A runnable repo
  needs `compose.yaml` and the four run targets. Add `compose` to the header's list.
- [ ] **Step 4: Run** the test file. Expected: all `ok`.
- [ ] **Step 5: Commit** "check-repos: the compose check (OU-WI-02), reporting only".

### Task 5: The `ci` check (OU-WI-03), and the first report

**Files:**

- Create: `scripts/ci_make.py`
- Modify: `scripts/check-repos.sh` (`check_ci`), `AGENTS.md` (the `check-repos.sh` row of `## Scripts`)
- Test: `scripts/tests/check-repos.test.sh`

**Interfaces:**

- Produces: `python3 -I scripts/ci_make.py <workflows dir>`: one line per offending step,
  `<file>: job <job id>, step <n>: <first line of run>`; exit 0 none, 1 some, 2 a file that does not parse (its
  name printed). Files: `*.yml` and `*.yaml`. `check_ci <repo>` runs it through `uv run --no-project --quiet --with
  PyYAML==6.0.4 python -I`.

- [ ] **Step 1: Write the failing tests.** Workflow fixtures under `.github/workflows/` and expected first word of
  `--check ci`:
  - only `uses:` steps and `run: make lint`: `PASS`;
  - `run: make lint test`: `PASS`;
  - `run: pre-commit run --all-files`: `FAIL`, the line holds `OU-WI-03` and the file name;
  - `run: make lint && npm test`: `FAIL`;
  - a `run: |` block of `make lint` then `npm test`: `FAIL`;
  - a `.yaml` workflow with a non-make step: `FAIL` (both extensions read);
  - a file that is not YAML: `FAIL`, the line holds the file name;
  - no `.github/workflows`: `PASS`, note `no CI`;
  - no clone: `FAIL`, `no local clone`.
- [ ] **Step 2: Run** the test file. Expected: the new cases fail; `unknown check: ci`.
- [ ] **Step 3: Implement `scripts/ci_make.py`** with `yaml.safe_load`, and `check_ci <repo>`. A run line passes
  when it matches `^make( [A-Za-z0-9_.=/-]+)+$` after trimming; blank lines and `#` comments are ignored. Add `ci`
  to the header's list and the three checks to the `check-repos.sh` row of `AGENTS.md`'s scripts table, as not
  defaults.
- [ ] **Step 4: Run** the test file and `bash -n scripts/check-repos.sh` and `shellcheck scripts/check-repos.sh`.
  Expected: all `ok`, no findings.
- [ ] **Step 5: The first report.** Run `scripts/as-bot.sh --read all scripts/check-repos.sh --check make --check
  compose --check ci`. Expected: mostly `FAIL` (no repo has these files yet). Paste the counts per check into the
  pull request as piece 6's starting line.
- [ ] **Step 6: Commit, push, open the pull request** ("check-repos: report OU-WI-01 to OU-WI-03") against `main`.
  It does not depend on Task 2's pull request; the rule IDs it prints are fixed by this plan.
