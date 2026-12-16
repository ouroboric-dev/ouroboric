---
title: Impeccable records with their context
status: draft
date: 2026-12-12
related: [2026-12-11-tree-and-standards-design.md, ../../../standards/urd/README.md, ../../../scripts/impeccable-record.py]
style: direction
---

# Impeccable records with their context

| | |
| --- | --- |
| **Author** | the founder, with Claude Code (Opus 5.5), from a brainstorming session held 2026-12-12 |
| **Within** | Urd, the record and the council ([tree design §7](2026-12-11-tree-and-standards-design.md)); the records rule of ouroboric#125 |
| **Repos** | `ouroboric` (the records tool, the judging folder, Urd's text) and `odin` (fixtures, scopes, the backfill) |
| **Plan** | `docs/2-engineering/plans/2026-12-12-impeccable-records-context/plan.md`, in slices (§14) |

Each choice below is marked. **Decided** is the founder's, said in the session or agreed with the
teach-impeccable session before it. **Proposed** is the author's call, with its reason, for review with this
document.

## 1. Summary

A record of an Impeccable critique or audit says what the judge wrote and nothing more. It does not say which build
was judged, what was served, what was faked, what the judge could see, or which record it compares with. Without
that, scores mislead. This design adds the context and makes it checked:

- **A sidecar per record**, `<record>.context.yaml`, written by `impeccable-record.py` from what is stated, never
  guessed from HEAD. It names the build by its tree hash and its commit.
- **A comparison is checked.** A record may name another it compares with. `--check` fails when the two differ in
  subject, states, wait, scope or kind. A different build is the point of comparing, so it is allowed.
- **A generated index**, `.impeccable/records/README.md`: one row per record. Never edited by hand.
- **Named, versioned fixtures in odin**, kept as templates: times are durations, and a Go generator in odin turns
  them into a real run at the time it runs. A fixture carries the states judges used to fake in their browser.
- **Blind judging.** A script makes a clean judging folder (the build from its tree, the fixture, a fixed brief,
  no `.impeccable/` history, no project memory). The sidecar says what the judge could see.
- **Urd's standard text** explains all of it, in a new `standards/urd/impeccable.md`.

## 2. Why

On 2026-12-12 the graph editor's critiques read 24 → 26 → 27 → 28, then 24. They looked like a trend and a
regression. They were neither:

- **24 → 26 → 27 judged different things.** The 24 judged a finished run on the live `ygg` built from main. The 26
  judged a copied waiting run and a live toy run, on a scratchpad build. The 27 judged the finished run again, on
  the practice build, with waiting and running states faked in the browser.
- **27 → 24 on round 017592a was judge variance.** The round changed `page.css`'s ring rule and nothing in
  `page.html`. The before (27, cc3edd7) and after (24, 017592a) judged the same run with the same two faked
  states, yet the critique fell 3 points in code the round did not touch.
- **A commit hash can vanish.** 017592a was reworded to cb959f1 before odin#180 (to drop a session-link
  trailer), and odin squash-merges. The records name 017592a. Its tree, 74c21c9, stays.
- **The judges were not blind.** In both of the last two critiques, the main session that briefs the assessors,
  merges findings and sets severities first read three odin memory files that list the founder's decisions and
  which findings were built. The 27 also read the 24's scores before briefing its assessors; the 24 read the
  28's scores and findings before writing its report. The assessors set the totals and were told not to read
  `.impeccable/`, so the scores held. The severities and wording came from a session that had read the past.
- **The fixture is fragile.** The waiting fixture (run 20261211-020655-265c40) sits in the founder's learning
  workspace. Its `run.json` points its pack at another worktree, and its files hold absolute paths under the
  operator's home folder. Its waiting age grows by the hour.

Two scores compare only with the same subject, the same states, the same wait, the same scope and the same
method. Today nothing records those, and nothing checks them.

## 3. Goals, non-goals and anti-goals

**Goals:**

- Every record says what was judged and what the judge could see, in a form a script can read.
- A comparison that `--check` allows is a fair one; one it refuses names the field that differs.
- Anyone can serve the same fixture, in the same state, with the same ages, on any machine, from odin alone.
- A judge can be run blind with one script and one brief.

**Non-goals:**

- **Changing Impeccable.** Its critique and audit stay as they are. Since Last Run stays: it is added after
  scoring and never changes it.
- **Running `--check` in odin's CI.** The operator runs it, as today. CI can come later, pinned like
  `check-standards`.
- **Rescoring the old records.** The backfill states what they judged; it does not judge again.
- **Starting the judge's session.** The script prepares the folder; the operator starts a fresh session there.

**Anti-goals:**

- **Context guessed from HEAD.** A sidecar that names the checkout's HEAD instead of the build that was served
  is worse than none: it looks right.
- **A fixture that depends on anything outside odin**, or on the day it was captured.
- **A judge that can see earlier scores or findings**, through memory, an old report or the brief.
- **A comparison that quietly compares unlike things.**
- **Session ids, claude.ai links or scratchpad paths** in any sidecar, brief, fixture or index.

## 4. What exists today

- **`scripts/impeccable-record.py`** (ouroboric) copies each report in `.impeccable/critique/` or
  `.impeccable/audit/` to `.impeccable/records/<kind>/`, under the same name. It makes the repo's paths relative,
  writes other home paths as `~/`, drops `closed: true`, never rewrites a record ("kept"), refuses a record that
  names the operator ("REFUSED"), and `--check` fails while a report has no record ("MISSING"). `--from` reads the
  reports from another checkout. Its test is `scripts/tests/impeccable-record.test.sh`.
- **`standards/urd/README.md`** says where records live and the rule: record a review in the pull request of the
  work it measured. `.impeccable/records/**` is in markdownlint's `ignores`.
- **odin** has four records on main (three critiques, one audit) and six more on odin#180 (open). A critique's
  front matter has `total_score`, `max_score`, `target` (the scope words), `target_fingerprint` (SHA-256 of
  `page.html`) and `timestamp`. An audit's has `total_score` and `max_score` (out of 20), `target` and
  `timestamp`.
- **The viewer** (`ygg graph --project DIR --run ID`) reads the run's folder. It requires `graph_dir` to be an
  absolute path, and compares the pack's graph file with the run's `graph_sha256` ("changed" when they differ).
  It does not verify the ledger's hash chain; `ygg doctor` and metrics do (`internal/ledger`). The page takes
  "now" from the browser's clock (`Date.now()`) and keeps "since your last visit" in localStorage.
- **The waiting fixture** (2.2 MB, 272 files): `factory.yaml`, `store/` (realms and graph packs, the `software`
  pack among them) and `proj/` with a nested `.git` and `.factory/runs/20261211-020655-265c40/`. Its ledger has
  105 lines, each with a `time` and the hash of the line before (`prev`); `run.json` pins the last hash, the
  created and updated times, and absolute paths. The plan has two tasks, `version-T001` and `version-T002`. The
  run waits at `version-t001-contract-gate`.
- **compare-critiques.py and compare-audits.py** live in the learning workspace's `assets/`. They parse two
  reports and print the differences in scores and findings. They know nothing of context.

## 5. Approaches

### 5.1 The fixture: a frozen copy, or a template

- **A frozen copy** in odin's testdata, paths rewritten. Simple, but its ages grow every hour (a waiting gate
  "23 h old" one day is "2 d old" the next), so two judges a day apart do not see the same page.
- **A template, generated at the time of use. Decided.** Times are stored as durations from the run's start; the
  generator turns them into real times from its own clock. Every judge sees the same durations.

### 5.2 Where "now" falls

- **(A)** The last event happens at the moment of generation: the run has been waiting 0 minutes.
- **(B)** The template also stores the time since the last event, so the waiting age is part of the fixture.
  **Decided: (B) by default, configurable with a parameter named `--since`.**

### 5.3 The generator's home and language

- **Go in odin. Decided.** It writes the ledger and `run.json` through odin's own `internal/ledger` and run-state
  code, so a change to their format breaks the generator's test in the same pull request.
- **Python in odin's scripts.** Turned down: it would copy the hash-chain rule, and the copy would drift.
- **Python in ouroboric's scripts, next to `impeccable-record.py`.** Turned down: the same drift, across two repos.

### 5.4 A comparison: stored, or checked

- **Stored.** The sidecar names the record it compares with, and the index shows it. The 24 → 26 → 27 mistake would
  still pass.
- **Checked. Decided (option B).** `--check` refuses a comparison whose two records differ in what makes scores
  comparable (§7).

## 6. The sidecar

**Decided:** one sidecar per record, `<record>.context.yaml`, next to the record in
`.impeccable/records/<kind>/`. `impeccable-record.py` writes it from flags or from a judging folder; it never
reads HEAD. `--check` validates it. It holds no session id, claude.ai link or scratchpad path.

**Proposed** (the fields and their names), with an example for a record made in a judging folder:

```yaml
schema: impeccable.record-context/v1
build:
  tree: 74c21c9f0e...            # full 40-hex tree hash: required
  commit: 017592a3b1...          # full 40-hex commit hash, when the build was a commit: optional
subject:
  fixture: waiting-contract-gate/1   # the fixture's id and version; absent when a live run was judged
  fixture_source: 9f3c1d2e7a...      # the full odin commit the generator was built from (§9.1)
  runs: [20261211-020655-265c40]     # the run or runs the judge opened
  states:                            # each state the judge saw, how it reached the page, and its since:
    waiting: {how: generated, since: 1d15h, last_visit: at-plan-gate}  # how: generated | faked-in-browser | live
    moved-on-gate: {how: generated, since: 1d15h, last_visit: at-plan-gate}  # since: last event to generation
    stalled-2h: {how: generated, since: 2h, last_visit: at-plan-gate}  # last_visit: the operator's last look (§9.3)
scope: graph-editor-returning-operator/1   # a scope's id and version, or the scope words for an old record
impeccable: 4.13.8                   # the Impeccable version that judged
judge_saw: [none]                    # none, or a list of: memory, earlier-report, unknown
compares_with: [2026-12-12T18-14-53Z__internal-graphserve-page-page-html.md]
note: The round's after; its before is 18-14-53Z.
```

Rules for the fields:

- **The build is a tree.** A build that is not a committed tree (a dirty worktree) is not judged. The tree survives
  rewords and squashes; the commit, when given, helps a reader find it. Short hashes are refused: a short one can
  become ambiguous later.
- **A judged build stays fetchable. Decided.** A squash merge leaves a branch's commits reachable from no ref, so a
  fresh clone loses them (74c21c9 after odin#180 merges). When a record is made, the bot pushes a tag
  `judged/<the tree's first 12 hex>` on the judged commit to the repo. `--check` verifies that the sidecar's tree
  is its commit's tree, and that the tag exists, whenever the commit resolves. **Proposed:** pushing stays out of
  `impeccable-record.py`, which writes only files: it prints the `scripts/as-bot.sh <repo> git push` command, and
  Urd's how-to lists it as a step. These are not release tags, which stay the founder's.
- **`unknown`** is allowed as the value of any field except `schema` and `build.tree`, for the backfill. A field
  that is `unknown` cannot take part in a comparison.
- **`states`** use a shared list of names, defined by the fixtures (§9.3), and say for each how it reached the
  page: `generated` by a fixture, `faked-in-browser` by the judge, or `live` on a real run. An old record that
  faked a state by hand uses the same name, with `faked-in-browser`.
- **`since`** is per state, set for a generated state and absent otherwise. Absent on both sides of a comparison
  counts as equal; `unknown` does not.
- **`last_visit`** is per state: the name of the last visit the judge's browser was given (§9.3). It is absent on
  records made before this design, which did not control it; the index shows those as "last visit not
  controlled".
- **`judge_saw: [none]`** means the judge ran in a judging folder from the fixed brief. Anything else is stated by
  the operator, from what they know or from the session's logs. When nothing shows it: `[unknown]`. Never a
  guess.
- **`compares_with`** names records of the same kind, by file name. A record names only earlier ones, since a
  sidecar is not rewritten.
- **`note`** is one or two sentences: what the judge could not reach, why a comparison is partial.
- **Write once.** The tool never rewrites a sidecar, as it never rewrites a record. **Proposed:** a correction is a
  hand edit in a reviewed pull request, with the reason in `note`; `--check` validates it like any other.

## 7. The comparison check

**Decided (option B):** `--check` fails when a record names in `compares_with` a record it cannot fairly compare
with. **Proposed**, the fields that must be equal:

| Field | Why |
| --- | --- |
| the kind (the folder) | a critique's 40 and an audit's 20 measure different things |
| `subject.fixture`, `subject.runs` | different runs show different pages |
| `subject.states` (names and how) | a faked state is not the same page as a generated one |
| each state's `since` | a gate waiting 0 minutes reads differently from one waiting a day and a half |
| each state's `last_visit` | the page shows what changed since the operator's last look |
| `subject.fixture_source` | the generator's commit; a different one may write a different run (§9.1) |
| `scope` | the scope words steer what the judge looks at |
| `impeccable` | a new version may score differently (the 2026-12-12 audits added axe-core between two runs) |

The build may differ; it is what a comparison measures. A field that is `unknown` on either side fails the check.

Each failure names the field and both values:
`NOT COMPARABLE critique/2026-12-12T02-04-13Z... -> critique/2026-12-11T22-09-03Z...: subject.runs differ`.

**Proposed:** `judge_saw` is not compared. Two judges that both saw the past can still be compared (the 24 and the
27 of the round). The index marks any record whose judge saw something other than `none`, so a reader weighs it.

## 8. The index

**Decided:** `.impeccable/records/README.md`, one row per record, regenerated and never edited by hand.

**Proposed:** the tool rewrites it each time it records something, and `--index` rewrites it alone. `--check` fails
when the file differs from what the tool would write. The rows are sorted by the record's timestamp, oldest first:

```markdown
<!-- Generated by scripts/impeccable-record.py from the records and their sidecars. Do not edit. -->
# Impeccable records

| Date | Kind | Score | Build (tree, commit) | Subject | States | Judge saw | Compares with |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-12 17:43Z | critique | 24/40 | 74c21c9 (017592a) | run 20261211-020655-265c40 | waiting (live); moved-on-gate, stalled-2h (faked) | memory, earlier-report ⚠ | |
| 2026-12-12 18:14Z | critique | 27/40 | a9923c0 (cc3edd7) | run 20261211-020655-265c40 | waiting (live); moved-on-gate, stalled-2h (faked) | memory, earlier-report ⚠ | 17:43Z |
```

Each date links to its record. The build column shows 7 characters; the sidecar keeps the full hashes. The score
comes from the record's front matter (`total_score`/`max_score`). A fixture's states read
`waiting 1d15h, moved-on-gate 1d15h, stalled-2h 2h (generated)`.

## 9. Fixtures

### 9.1 What a fixture is

**Decided:** a named, versioned fixture, self-contained in odin, kept as a template and generated at the time of
use. **Proposed:** its name is `<id>/<version>`, as in `waiting-contract-gate/1`. A version never changes once
merged; a change is a new version, so a sidecar's fixture name always means the same thing.

**Proposed, the version rule:** a golden test generates each version with a fixed clock and compares the output
with a checked-in digest. The generator writes through odin's current ledger and run code, so a change to the
run format fails that test. The fix is a new version, never a new digest for an old one. An older version is
then generated from an odin commit that still has it (`--fixture-from <commit>`, §10.1), and the sidecar records
that commit as `subject.fixture_source`. A comparison across a run-format change fails §7, as it should: the two
judges did not see the same run.

**Proposed** layout, in odin:

```text
testdata/impeccable/
  fixtures/waiting-contract-gate/1/
    fixture.yaml        # id, version, run id, a description, its states and each state's default since
    template/           # the project, the store and the run, with times as durations and paths as placeholders
    states/             # what each state adds to or changes in the base
  scopes/graph-editor-returning-operator/1.md   # the scope part of a brief (§10.2)
cmd/impeccable-fixture/  # the generator (§9.2)
```

### 9.2 The generator

**Decided:** a Go program in odin. **Proposed:** `go run ./cmd/impeccable-fixture`, with two commands:

- **`generate <id>/<version> --state <name> [--since <duration>] --out <dir>`** writes a real project, store and
  `factory.yaml` into `<dir>`, and prints the `ygg graph` command that serves it. `--since` overrides the state's
  default.
- **`capture <run folder> --id <id> --version <n> --out <dir>`** turns a real run into a template: times become
  durations from the run's start, and paths become placeholders. The first fixture is captured this way from the
  practice fixture, and later ones the same way, never by hand.

What the generator must make consistent, found in the session:

| Field | What the generator does |
| --- | --- |
| every time (ledger `time`, `run.json` `created`/`updated`, the gate files' times, others the builder finds) | the last event's time is now minus `since`; every other time keeps its duration from the run's start |
| absolute paths (`graph_dir`, realm dirs, `config_path`, `brief`, `root`, `factory.yaml`, files under the run) | the template holds a placeholder; the generator writes the output folder's absolute path |
| the ledger's hash chain (`prev` on each line) and the head hash pinned in `run.json` | recomputed through `internal/ledger`, so `ygg doctor` accepts the run |
| hashes of files whose text holds a path (`config_sha256` and others the builder finds) | recomputed after the paths are written, where odin checks them |
| the pack and its `graph_sha256` | copied byte for byte; a test fails if the pack's hash drifts from the pinned one |
| the run id (`20261211-020655-265c40`) | **Proposed:** kept as it is. Records, URLs and branch names use it; it is a name, not a time |
| the project's git repository | built at generation time with fixed author and commit dates, so its hashes never change |

**Proposed:** the template keeps only the files the viewer and `ygg doctor` read (transcripts, sandbox compose
files and logs may go), as long as the served page is the same. The test decides it (below).

Tests for the generator, **proposed**:

- With a fixed clock, two generations are byte-identical.
- With two different clocks, the outputs differ only in times and in the hashes that depend on them.
- The generated run passes `ygg doctor`'s ledger check, and the viewer reports the pack as "same".
- No file in the template names a home folder, a session id or a scratchpad path.
- `capture` of a generated run gives back the template.

### 9.3 States

**Decided:** the fixture carries the states judges faked by hand, so a judge never needs an old report to learn
how. **Proposed:** each state is the base run plus the events that lead to it, written by the same generator, so
the whole stack is judged and the browser fakes nothing. `waiting-contract-gate/1` has three:

| State | The run | Default `since` |
| --- | --- | --- |
| `waiting` | waits at `version-t001-contract-gate` | 1d15h |
| `moved-on-gate` | `version-t001` passed its contract gate; `version-t002` ran to its own contract gate and waits there | 1d15h |
| `stalled-2h` | running, no event for 2 hours | 2h |

The state names form a shared list; a later fixture adds names to it. `stalled-2h`'s two hours are counted back
from the moment of generation, as every other time is.

**Decided: a fixed last visit per state.** The page keeps "since your last visit" in the browser's localStorage
(`page.js`, the run's key under `SEEN_KEY`: the time and the run's state at that look). The scope is the
returning operator, so every judge starts from the same last look. **Proposed:** a state names its last visit as a
point in the run (`at-plan-gate`: the operator last looked when the run waited at the plan gate), stored as a
duration from the run's start like every other time. `serve.sh` turns it into the exact localStorage value for
each served run and writes it into the brief, and the brief has the judge's browser set it before the first load.
The sidecar records the name.

**Proposed:** the viewer shows a run as `running` only while a process holds the run's lock
(`internal/runview/view.go`, `runState`); with the lock free it shows `interrupted`. So `serve.sh` holds the lock of
a `stalled-2h` run for as long as it serves it, and a test checks that the served run reads `running`. Without the
lock, the state would be a different one, and it would need its own name.

### 9.4 The practice fixture moves

The fixture in the learning workspace stays as it is. **Proposed:** odin's `waiting-contract-gate/1` is captured
from it, its `graph_dir` placeholder pointing at the pack inside the fixture's own store. The `software` pack in
the template must have the same graph file as the one the run pinned.

## 10. Blind judging

**Decided:** the judge must be blind to earlier results, and the record says what it could see.

### 10.1 The judging folder

**Proposed:** `scripts/impeccable-judging.sh` in ouroboric, with a test, makes a fresh folder outside every
project folder (by default under `$TMPDIR`, with `mktemp -d`):

```text
<dir>/
  build/          # git archive of the stated tree; .impeccable/ removed except design.json and critique/ignore.md
  bin/ygg         # built from build/
  bin/impeccable-fixture   # the generator, built from the fixture's source (below)
  serve.sh        # generates one fixture per state, then serves each with ygg graph
  brief.md        # the fixed brief, with the URLs left to serve.sh (§10.2)
  judging.yaml    # what the sidecar will say (§10.3)
```

- **"Now" is when serving starts.** `serve.sh` generates the fixtures (into `<dir>/fixture/<state>/`) just before
  it starts the servers, with the generator built into `bin/`, so no Go is needed then. A folder made in the
  morning and served at night shows the same ages as one served at once. `ygg graph` gives each start a new URL
  key, so `serve.sh` writes the URLs into `brief.md`.

- **The build** is the stated tree, from any odin checkout that has it (`--odin <checkout> --tree <tree-ish>`).
  `design.json` and `critique/ignore.md` stay because Impeccable reads them; `ignore.md` is the only prior-run
  input its scoring takes, by its own design. The records and any other report are left out.
- **The fixture and the scope** come from odin main (`--fixture-from`, default `origin/main`), never from the
  build being judged: a "before" build such as cc3edd7 does not hold the fixture.
- **No project memory.** The folder is new, so a session started in it has none. The brief tells the judge to
  read nothing outside the folder.
- The operator starts a fresh session in `<dir>/build`, runs `serve.sh`, and gives the brief. The report lands in
  `<dir>/build/.impeccable/<kind>/`.

### 10.2 The brief

**Decided:** a fixed brief, kept in a file. **Proposed:** two parts.

- **The template**, `standards/urd/impeccable-brief.md`, with a version in its front matter. It says what is
  served and where, that the judge reads nothing outside the folder (no memory, no `.impeccable/` history, no
  other checkout), that the assessors set the scores, and that the report follows Impeccable's own format, is written in
  `build/.impeccable/<kind>/` and names no absolute path.
- **The scope**, `testdata/impeccable/scopes/<id>/<version>.md` in odin: the page, the operator it serves, and
  what to look at, in fixed words. The first is `graph-editor-returning-operator/1`, from the scope words of the
  last critiques ("the graph editor page, in run mode and out of it, the returning operator").

The script fills the template with the scope, the build, the URLs and the states.

### 10.3 `judging.yaml` and the record

**Proposed:** the script writes what it knows: the kind, the tree and commit, the fixture and the commit its
generator was built from (`fixture_source`), each state with `how: generated` and its `since`, the scope, the
brief's version, the Impeccable version, and `judge_saw: [none]`.

`impeccable-record.py --judging <dir> <repo>` records the reports from `<dir>/build` (as `--from` does today) and
writes each sidecar from `judging.yaml`, plus `--compares-with` and `--note`. A flag overrides a field, for
example `--judge-saw memory` when the operator knows the brief was not followed.

## 11. `impeccable-record.py`

**Proposed** changes, keeping everything it does today:

- **A record is written with its sidecar or not at all.** Without `--judging` or context flags, a new report is
  refused (`NO CONTEXT`). The context flags are `--tree`, `--commit`, `--fixture`, `--runs`, `--states`,
  `--since`, `--how`, `--scope`, `--impeccable`, `--judge-saw`, `--compares-with`, `--note`. `--commit` alone is
  enough when the commit resolves in the repo: the tool asks git for its tree (`<commit>^{tree}`), which is
  stated, not guessed.
- **One report at a time with flags.** When context flags are given and more than one report is new, `--report
  <name>` picks one. `--judging` may record several: they share the folder's context.
- **`--context-for <record>`** writes the sidecar of a record that has none, for the backfill.
- **`--check`** also fails on: a record without a sidecar (`NO CONTEXT`), a sidecar that does not parse or breaks a
  rule of §6 (`BAD CONTEXT`), a sidecar that holds a session id, a claude.ai link, a scratchpad path or the
  operator's name (`REFUSED`), a comparison §7 refuses (`NOT COMPARABLE`), and an index that is out of date
  (`STALE INDEX`).
- **`--index`** rewrites `README.md` alone.
- **The `judged/` tag.** After recording, it prints the push command for each new build's tag (§6). `--check`
  fails with `UNTAGGED` when a resolvable commit has no tag, and `TREE MISMATCH` when its tree is not the
  sidecar's.
- It stays standard-library Python, run as `python3 -I`. **Proposed:** the sidecar is written and read as a small
  fixed YAML subset (mappings, lists of scalars, plain scalars) that the tool emits itself, so PyYAML is not needed.

## 12. Comparing

**Proposed:** `compare-critiques.py` and `compare-audits.py` move into `ouroboric/scripts`, with tests. They take
two records, read both sidecars, and run §7's check first. When it fails, they stop and print why; `--anyway` prints
the comparison under a warning line naming the differing fields. Comparison stays outside the judge: the judge
never runs them.

## 13. Urd's text

**Decided:** Urd holds the record standards, so the documentation lives in `standards/urd/`, and the design sits
next to the tree design. The existing rule stays: record a review in the pull request of the work it measured.

**Proposed:**

- **`standards/urd/impeccable.md`**, the records standard in full: the record and its sidecar, the fields, the
  index, the comparison rule, fixtures and states, blind judging and the brief, and how to record. Three rules
  with IDs, so `check-standards` sees them:
  - `OU-UR-02 (MUST) An Impeccable record has a context sidecar`.
  - `OU-UR-03 (MUST) An Impeccable judge is blind to earlier results`.
  - `OU-UR-04 (MUST) Two Impeccable scores are compared only when the comparison check passes`.
- **`standards/urd/README.md`**: the section "Impeccable's reports" keeps the place and the gitignore block, and
  points to `impeccable.md` for the rest.
- **`standards/urd/impeccable-brief.md`**: the brief template (§10.2).

## 14. Order of work

1. **This design and its plan** (ouroboric), for the founder's review.
2. **The records tool** (ouroboric): sidecars, the check, the index, `--judging`, `--context-for`; the compare
   scripts moved in; Urd's text and the brief template. `--judging` is tested against a folder the test makes.
3. **Fixtures** (odin): `cmd/impeccable-fixture`, `waiting-contract-gate/1` captured from the practice fixture,
   its three states, the first scope. It touches only new paths, so it can go before odin#180 merges.
4. **The judging folder** (ouroboric): `scripts/impeccable-judging.sh`, once step 3 is on odin main.
5. **The backfill** (odin), once odin#180 has merged and step 2 is on ouroboric main: ten sidecars with
   `--context-for`, and the index. Nothing touches odin#180's branch.

## 15. The backfill

**Decided:** the sidecars of the ten existing records come from `records-backfill.md` in the learning workspace,
the records' own text and the session logs, without session ids or paths. **Proposed** values for the fields that
decide comparisons:

| Record | Build (commit) | Subject | States | Judge saw | Compares with |
| --- | --- | --- | --- | --- | --- |
| critique 2026-12-11T22-09-03Z | c727824 | run 20261209-014714-8f75c8 | done (live); waiting (faked) | unknown | |
| critique 2026-12-12T02-04-13Z | acf7a57 | runs 20261211-020655-265c40, 20261212-015000-350025, 20261209-014714-8f75c8 | waiting, done (live) | unknown | |
| audit 2026-12-12T09-36-34Z | 35d6cd3 | run 20261209-014714-8f75c8 | done (live) | unknown | |
| critique 2026-12-12T09-46-42Z | 35d6cd3 | run 20261209-014714-8f75c8 | done (live); waiting, running (faked) | unknown | |
| audit 2026-12-12T14-36-08Z | cc3edd7 | run 20261209-014714-8f75c8 | done (live); waiting, running (faked) | unknown | none: its states and method differ from 09-36-34Z (note) |
| critique 2026-12-12T14-40-44Z | cc3edd7 | run 20261209-014714-8f75c8 | done (live); waiting, running (faked) | unknown | 09-46-42Z |
| critique 2026-12-12T17-43-55Z | 017592a | run 20261211-020655-265c40 | waiting (live); moved-on-gate, stalled-2h (faked) | memory, earlier-report | |
| audit 2026-12-12T17-44-58Z | 017592a | run 20261211-020655-265c40 | waiting (live) | unknown | |
| audit 2026-12-12T18-10-08Z | cc3edd7 | run 20261211-020655-265c40 | waiting (live) | unknown | 17-44-58Z |
| critique 2026-12-12T18-14-53Z | cc3edd7 | run 20261211-020655-265c40 | waiting (live); moved-on-gate, stalled-2h (faked) | memory, earlier-report | 17-43-55Z |

"(faked)" is `faked-in-browser`. The `impeccable` field of these records is `unknown` unless the logs show the
version, and §7 fails a comparison on `unknown`. **Proposed:** the backfill states 4.13.8 for every record made
after 2026-12-11, when that version was installed in both configurations, and the builder checks it against the
logs.

- The builder resolves each commit's tree, from any object store that still has it or from the main commit
  whose tree is the same (the stack's pairs in `records-backfill.md`), and checks the two trees are equal before
  writing one.
- `judge_saw` for the 17-43-55Z and 18-14-53Z critiques was checked in the session's logs. The others stay
  `unknown` unless the old worktree's logs show what their judges read.
- **Scope of the old records (proposed):** the target words, minus any clause naming the build ("served build
  cc3edd7"), stated by the backfill, not cut by the tool. The critiques 09-46-42Z, 14-40-44Z, 17-43-55Z and
  18-14-53Z then share one scope: "critique the graph editor page, internal/graphserve/page/page.html, in run mode
  and out of it (the returning operator)". `note` says when a clause was dropped.
- **Who reads the logs (proposed):** the steps that read session logs or the learning workspace (the `judge_saw`
  and `impeccable` values, `records-backfill.md`, the practice fixture for `capture`) are done by the main
  session that holds the plan, not by a subagent. Nothing it reads there goes into a sidecar except the values.
- The backfill pushes a `judged/` tag for each of the five builds (c727824, acf7a57, 35d6cd3, cc3edd7,
  017592a). A learning-branch commit that no longer resolves anywhere is tagged at the main commit with the same
  tree, and the sidecar names that commit.
- The two pairs judged "after" before "before" (the before of round 017592a was judged later). `note` says so.
- The 26 has no compare: it judged three runs, two of them nowhere else.

## 16. Left to the builder

- The template's format for durations and placeholders, and the exact list of time and path fields (the test of
  §9.2 decides whether the list is complete).
- Which run files the template can drop.
- How `moved-on-gate`'s events for `version-t002` are written (copied from `version-t001`'s, renamed, is a fair
  start).
- The ports `serve.sh` uses, and how it stops the servers.
- The shared list of state names: where it lives in odin, and its format.
- How the script learns the Impeccable version.

## 17. Success criteria

- `impeccable-record.py --check` passes on odin main after the backfill, and fails on a sidecar that names the
  operator, on a stale index, and on the 24 → 26 comparison if anyone writes it.
- Two people who generate `waiting-contract-gate/1` a week apart serve pages with the same ages.
- A judge run from a judging folder produces a record whose sidecar says `judge_saw: [none]`, and the session's
  logs show it read nothing outside the folder.
- Nothing in the sidecars, briefs, fixtures or index names a session, a claude.ai link, a scratchpad path or the
  operator.
