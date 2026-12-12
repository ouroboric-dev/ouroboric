---
title: The tree and its standards, steps 1, 3 and 4 (plan)
status: draft
date: 2026-12-11
related: [../../../1-company/design/2026-12-11-tree-and-standards-design.md]
style: procedure
---

# The tree and its standards: steps 1, 3 and 4 implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** write the standard down (step 1), group `yggdrasil`'s leaves into `engine/`, `libraries/` and `realms/`
(step 3), and give the tree its `umbrella.yaml` and `guardrails.yaml` files with their `gungnir` schema (step 4).

**Architecture:** four slices, each merged before the next starts. Slice 1 is words only. Slice 2 makes every
script and test find a leaf through `yggdrasil`'s `.gitmodules`, so they work in both layouts and merge before any
folder moves. Slice 3 adds the guardrail schema, its matcher and a map tool, and the first `guardrails.yaml` files.
Slice 4 is the move itself, in a window agreed with the other working session, then the two `umbrella.yaml` files.

**Tech Stack:** Markdown, YAML, JSON Schema (draft 2020-12), Go 1.26.12 (stdlib only in `gungnir`), bash (the
`ouroboric/scripts` conventions and their `scripts/tests/*.test.sh`).

**Spec:** `docs/1-company/design/2026-12-11-tree-and-standards-design.md` (merged as ouroboric#111). Its §12 lists
the edits to other documents; its §13 orders the work. Step 2 (`check-standards`), step 5 (Mimir's submodule),
step 6 (Asgard's move) and step 7 (Asgard's template) are not in this plan.

## Global Constraints

- One line divides docs and standards: "If it binds every node below and can be checked, it is a standard.
  Otherwise it is a doc." (design §8)
- A rule heading has the form `## <ID> (MUST|SHOULD|MAY) <title>`, with an optional `Tightens: <ID>` line under it,
  and only in `standards/**/*.md` (design §9.1). Existing IDs keep their names: RR-13 stays RR-13.
- A lower standard may add or tighten, never loosen (design §9).
- `standards/` exists in umbrellas only: `ouroboric/standards/` and `yggdrasil/standards/`. A leaf has none.
- The grouped layout (design §6), with the submodule **names** unchanged (the other session's worktrees hang off
  `.git/modules/<name>`):
  `engine/gungnir`, `engine/odin`, `engine/gleipnir`, `engine/jormungandr`, `libraries/voluspa`,
  `libraries/havamal`, `realms/helheim-go`, `realms/midgard-react`, `realms/niflheim-local`.
- No leaf has a `replace` line in its `go.mod`, and none is added.
- `guardrails.yaml` sits at a repo's root; its schema is in `gungnir/schema/` (design §10). Globs match paths
  relative to the repo's root.
- `mimir` and `huldra` are never listed in any `umbrella.yaml`. Never read `huldra` or any hidden suite.
- Operator scripts serve any operator: no personal path, account or setting in a committed file
  (`scripts/check-repos.sh --check operator`).
- Every change goes through a branch and a pull request pushed with `scripts/as-bot.sh <repo> git push` and opened
  with `scripts/pr-open.sh`. A commit that edits `.github/workflows/**` goes first and alone, for the founder to push.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and no session link.
- Before Task 6 starts, tell the other working session (`yggdrasil-9e`) that the `gungnir` schema task is starting.
  Slice 4 starts only when that session names the window.

## Review Focus

1. **A script run against an old flat checkout** (the founder's `~/ygg-it` umbrellas, the other session's shadow
   umbrella) must still find every leaf: `ygg_leaf` falls back to `<umbrella>/<name>`. Test in Task 4.
2. **A `.gitmodules` whose submodule name differs from its last path segment**, or a name that is a prefix of
   another (`odin` vs `odin-x`), must resolve to the right path. Tests in Task 4 and Task 5.
3. **A guarded glob that matches nothing** because of a typo or a path that moved must be reported, not passed
   silently. Test in Task 7, and every file of Task 8 and Task 11 checked with the map tool.
4. **A submodule path in `guardrails.yaml`** (`products/yggdrasil`) must match the submodule itself, which
   `git ls-files` lists as one entry, not files under it. Test in Task 6 and Task 7.
5. **Links to the moved docs standard** (eleven files in `ouroboric`, eleven in `yggdrasil`, one in `asgard`, some as
   GitHub URLs) must keep working: the old path stays as a pointer. Check in Task 1.

---

## Slice 1: the standard, in words (design §13 step 1)

### Task 1: `ouroboric/standards/`

**Files:**

- Create: `standards/README.md`, `standards/urd/README.md`, `standards/hvergelmir/README.md`,
  `standards/hvergelmir/baseline.yaml`
- Move: `docs/4-ways-of-working/docs-standard.md` → `standards/docs.md`;
  `docs/4-ways-of-working/writing-styles.md` → `standards/writing.md` (with `git mv`)
- Create (pointers at the old paths): `docs/4-ways-of-working/docs-standard.md`,
  `docs/4-ways-of-working/writing-styles.md`
- Modify: `standards/docs.md` (design §12's row), `docs/1-company/repos.md` (the tree of design §6, Mimir as an
  unlisted submodule), the company map `ouroboric-map.d2` (find it with `git ls-files '*ouroboric-map.d2'`; Mimir
  beside Yggdrasil, with Urd and Hvergelmir), `docs/README.md` (the map gains `standards/`), `AGENTS.md` (the Map
  section names `standards/`)

**Interfaces:**

- Produces: the rule IDs `OU-HV-01` and `OU-HV-02`, and `OU-UR-01`, which Task 2 cites in `Tightens:` lines.

- [ ] **Step 1: Write `standards/README.md`.** It states the line of design §8 (the table included), the rule of
  §9 (add or tighten, never loosen; a loosening is only an exception recorded by the level that owns the rule), the
  rule-heading form of §9.1, and the three wells with one line each and a link to each well's page. Mímir's link
  goes to the `mimir` repo's README until step 5 adds the submodule. It ends with "What this level adds": the
  rules of `urd/`, `hvergelmir/`, `docs.md` and `writing.md`.
- [ ] **Step 2: Write `standards/urd/README.md`:** the places table of design §7.1 and these rules:

  ```markdown
  ## OU-UR-01 (MUST) An exception is a record with an owner and an end
  ```

  Its body: an exception lives in `standards/urd/exceptions.yaml` at the level that owns the rule, with the fields
  `id`, `rule`, `scope`, `what`, `why`, `approved_by`, `date` and `expires` (design §9.3), and an exception at a
  lower level can't excuse a rule from a higher one.
- [ ] **Step 3: Write `standards/hvergelmir/README.md`:** what a guardrail is, the places table of design §7.3,
  the eight rules of design §10 in words, the first lists table of design §10, and these rules:

  ```markdown
  ## OU-HV-01 (MUST) Each repo names its guarded paths in guardrails.yaml

  ## OU-HV-02 (MUST) Every repo guards its CI
  ```

  OU-HV-02's body names `.github/workflows/**`.
- [ ] **Step 4: Write `standards/hvergelmir/baseline.yaml`** exactly:

  ```yaml
  # The guarded paths every repo below this level guards (design §9.2). A lower baseline holds every entry.
  guarded: [.github/workflows/**, guardrails.yaml, standards/**]
  ```

- [ ] **Step 5: Move the two standards** with `git mv`, then write a pointer at each old path:

  ```markdown
  ---
  title: Docs standard (moved)
  status: superseded
  date: 2026-12-11
  style: reference
  ---

  # Docs standard (moved)

  This standard moved to [standards/docs.md](../../standards/docs.md).
  ```

  (and the same for `writing-styles.md` → `standards/writing.md`). Fix the moved files' own relative links.
- [ ] **Step 6: Apply design §12's rows for `ouroboric`:** the docs standard's table drops
  "`4-ways-of-working/` (the standards)" and gains `standards/` for company umbrellas (product umbrellas may have
  one); `repos.md` draws the tree of §6; the map moves Mimir; `AGENTS.md` and `docs/README.md` name `standards/`.
- [ ] **Step 7: Add the pull request template's question** for a change under `standards/` (design §9.4): "Does
  this loosen any rule above?". It goes in the template the organisation's repos use: find it with
  `scripts/as-bot.sh ouroboric gh api repos/ouroboric-dev/.github/contents` and the repo's own `.github/`; if
  neither has a template, create `.github/pull_request_template.md` in `ouroboric` and `yggdrasil` (the two repos
  with a `standards/`), in a separate commit of Task 1's and Task 2's PRs. Not under `.github/workflows/`, so the
  bot may push it.
- [ ] **Step 8: In `mimir`, add a short "Mímir's well" section** to `README.md` (design §7.2): the benchmarks the
  factory is measured against, never a node of any tree, pinned by L0 so each release names the benchmark version
  it was measured on. Its own PR (`mimir`, branch `tree-standards-well`).
- [ ] **Step 9: Verify.**
  Run: `npx --no-install markdownlint-cli2 'standards/**/*.md' 'docs/**/*.md' AGENTS.md` → 0 issues.
  Run: `scripts/check-repos.sh --check operator` → passes.
  Run: `scripts/diagrams.sh` on the changed map → renders.
  Run: `git grep -n 'docs-standard.md\|writing-styles.md'` → every hit is a link that still resolves (the pointer).
- [ ] **Step 10: Commit, push as the bot, open the PR** (`ouroboric`, branch `tree-standards-1-ouroboric`).

### Task 2: `yggdrasil/standards/` and the v0 spec edits

**Files:**

- Create: `standards/README.md`, `standards/realms.md`, `standards/interfaces.md`, `standards/urd/README.md`,
  `standards/hvergelmir/README.md`, `standards/hvergelmir/baseline.yaml`
- Modify: `docs/1-product/design/2026-10-18-ginnungagap-design.md` (the RR table becomes a pointer),
  `docs/2-engineering/specs/2026-10-11-yggdrasil-v0-spec.md` (§1, §3.1, §11, §15.4 per design §12)

**Interfaces:**

- Consumes: `OU-HV-02` (Task 1).
- Produces: `YG-RE-01`, `YG-HV-01`, `YG-IF-01`, and `RR-01` to `RR-22` as rules, which step 2's exception
  `EX-2026-001` will name (rule `RR-13`).

- [ ] **Step 1: Write `standards/README.md`:** what Yggdrasil adds to Ouroboric's standards, with a link up to
  `https://github.com/ouroboric-dev/ouroboric/blob/main/standards/README.md`.
- [ ] **Step 2: Write `standards/realms.md`.** First `YG-RE-01`, from B-319's fix:

  ```markdown
  ## YG-RE-01 (MUST) A check names its result after the check the pack names
  ```

  Then RR-01 to RR-22 from the Ginnungagap design's table (lines 188–209 today), one heading each, the question
  turned into a statement, keeping the ID and keeping the scope (`all`, `build`, `document`) and the check (`auto`,
  `human`, `auto + human`) as two lines under it. RR-13 reads:

  ```markdown
  ## RR-13 (MUST) Every base image and service is pinned by digest and at least two weeks old

  Scope: build. Checked: auto.
  ```

  Every RR rule is MUST. The paragraph after the table ("Auto items that need GitHub ...") moves with it.
- [ ] **Step 3: Write `standards/interfaces.md`:**

  ```markdown
  ## YG-IF-01 (MUST) Interfaces live only in gungnir
  ```

  Its body: the contract types and schemas shared by two or more leaves are defined in `gungnir`, and nowhere else.
- [ ] **Step 4: Write `standards/hvergelmir/README.md`** with:

  ```markdown
  ## YG-HV-01 (MUST) Every realm guards devcontainer/checks/**
  Tightens: OU-HV-02
  ```

  and `standards/hvergelmir/baseline.yaml` exactly:

  ```yaml
  # Yggdrasil's baseline: Ouroboric's, plus every realm's checks (YG-HV-01) and the image age of RR-13.
  guarded: [.github/workflows/**, guardrails.yaml, standards/**, devcontainer/checks/**]
  images: {min_age_days: 14}   # RR-13
  ```

- [ ] **Step 5: Write `standards/urd/README.md`:** Yggdrasil's places of Urd: `docs/2-engineering/changes/`,
  `.factory/runs/<id>/`, and the `exceptions.yaml` that step 2 adds here.
- [ ] **Step 6: Replace the RR table** in the Ginnungagap design with one sentence linking to
  `standards/realms.md`.
- [ ] **Step 7: Edit the v0 spec** per design §12's three rows: an L0 may be public; the L0 layout is `standards/`
  and `products/<name>/`; an unlisted submodule is not a node; `yggdrasil`'s leaves are grouped; hidden suites
  live in a private repo the operator's config points to, never in a public repo; `ouroboric` is the L0 of stage
  1, moving its pin of `yggdrasil` is a release, and `guardrail-change` reads `guardrails.yaml`.
- [ ] **Step 8: Verify.** `npx --no-install markdownlint-cli2` on the changed files → 0 issues;
  `git grep -nE '^## [A-Z]+-[A-Z0-9-]+ ' -- 'standards/*.md' 'standards/**/*.md' | grep -vE '^[^:]+:[0-9]+:## [A-Z][A-Z0-9-]* (MUST|SHOULD|MAY) '`
  → no output (every rule heading parses); `git grep -c '^## RR-' standards/realms.md` → 22.
- [ ] **Step 9: Commit, push as the bot, open the PR** (`yggdrasil`, branch `tree-standards-1-yggdrasil`).

### Task 3: the chain of standards in every `AGENTS.md`

**Files:**

- Modify: `AGENTS.md` in `ouroboric`, `yggdrasil`, and each of the nine leaves (`gungnir`, `odin`, `gleipnir`,
  `jormungandr`, `voluspa`, `havamal`, `helheim-go`, `midgard-react`, `niflheim-local`)

**Interfaces:**

- Consumes: the two `standards/README.md` of Tasks 1 and 2, merged (the links must resolve).
- Produces: the section step 2's `check-standards` will parse, in exactly this shape.

- [ ] **Step 1: Add the section** after the file's invariants (or after its first section if it has none). In a
  leaf of `yggdrasil` and in `yggdrasil` itself:

  ```markdown
  ## Standards

  This repo obeys these standards, merged from the top down. A lower one may add or tighten, never loosen.

  1. [Ouroboric](https://github.com/ouroboric-dev/ouroboric/blob/main/standards/README.md)
  2. [Yggdrasil](https://github.com/ouroboric-dev/yggdrasil/blob/main/standards/README.md)
  ```

  In `ouroboric`, the list holds item 1 only, as a relative link `standards/README.md`.
- [ ] **Step 2: Verify** each file with `npx --no-install markdownlint-cli2 AGENTS.md` → 0 issues.
- [ ] **Step 3: Commit, push as the bot, open one PR per repo** (branch `tree-standards-chain`), then a pointer PR
  in `yggdrasil` moving the nine submodules to their merged mains.

---

## Slice 2: find a leaf through `.gitmodules` (design §13 step 3, before the move)

### Task 4: `ygg_leaf` in `ouroboric/scripts`

**Files:**

- Create: `scripts/lib/ygg-leaf.sh`, `scripts/tests/ygg-leaf.test.sh`
- Modify: every script that names a leaf under the umbrella folder. Build the list first with
  `git grep -nE '(\$\{?[A-Za-z_]*(ygg|YGG)[A-Za-z_]*\}?|yggdrasil)/(gungnir|odin|gleipnir|jormungandr|voluspa|havamal|helheim-go|midgard-react|niflheim-local)\b' -- scripts`
  and with a read of each `for` loop over leaf names (as in `scripts/ygg-build.sh`). The grep finds 16 files today,
  tests included: `ygg-build.sh`, `ygg-evidence.sh`, `ygg-probe-services.sh`, `ygg-reviewer-bench.sh`, and every
  `ygg-smoke-*.sh`.

**Interfaces:**

- Produces: `ygg_leaf UMBRELLA NAME`, printing the leaf's folder as `UMBRELLA/<path>` with the path `.gitmodules`
  gives the submodule named NAME, else `UMBRELLA/NAME`. Exit 0 in both cases. Sourced as
  `. "$(dirname "$0")/lib/ygg-leaf.sh"`.

- [ ] **Step 1: Write the failing test** `scripts/tests/ygg-leaf.test.sh`, in the style of the other
  `*.test.sh` files, with these cases on fixture folders in a fresh `mktemp -d`:

  ```text
  .gitmodules [submodule "odin"] path = engine/odin          ygg_leaf U odin    -> U/engine/odin
  no .gitmodules                                               ygg_leaf U odin    -> U/odin
  .gitmodules without odin                                     ygg_leaf U odin    -> U/odin
  [submodule "odin-x"] path = x/odin-x and [submodule "odin"] path = engine/odin
                                                               ygg_leaf U odin    -> U/engine/odin
  [submodule "voluspa"] path = libraries/voluspa, tab-indented ygg_leaf U voluspa -> U/libraries/voluspa
  ```

- [ ] **Step 2: Run** `bash scripts/tests/ygg-leaf.test.sh` → FAIL (`ygg-leaf.sh` missing).
- [ ] **Step 3: Implement `ygg_leaf`** with `git config --file "$1/.gitmodules" --get "submodule.$2.path"`, which
  reads the name exactly and needs no repository.
- [ ] **Step 4: Run** the test → PASS.
- [ ] **Step 5: Replace each hit** with a call: `"$ygg/odin"` becomes `"$(ygg_leaf "$ygg" odin)"`, set once per
  leaf near the top of the script where the script uses it more than once. In `ygg-build.sh`, the `go.work` check
  compares against `./<path>` from `ygg_leaf`, relative to the umbrella. Test fixtures with a flat layout stay
  flat: the fallback covers them. Correction: every script that sets `realms.dir` derives it from
  `dirname "$(ygg_leaf "$ygg" midgard-react)"`, not from a fixed `$ygg/<name>`.
- [ ] **Step 6: Run every changed script's test** (`bash scripts/tests/<script>.test.sh` for each), and
  `shellcheck` on the changed files → all pass. Then run `scripts/ygg-build.sh --out <scratch>/ygg --beside-path`
  against today's umbrella → builds, as before.
- [ ] **Step 7: Commit, push as the bot, open the PR** (`ouroboric`, branch `tree-standards-ygg-leaf`).

### Task 5: siblings through `.gitmodules` in `odin`'s tests

**Files:**

- Create: `internal/umbrellatest/umbrellatest.go`, `internal/umbrellatest/umbrellatest_test.go`
- Modify: `internal/cli/realms_content_test.go` (`copyBesideOdin`), `internal/cli/example_roles_test.go:20`,
  `internal/cli/smoke_content_test.go:133` and `:268`, `internal/cli/process_proof_test.go` (its `copyBesideOdin`
  callers need no change), `internal/task/task_test.go:227`, `internal/uimeasure/rules_test.go:49`; and any other
  hit of `git grep -nE '"\.\.", "\.\.", "\.\."' -- '*_test.go'` that names a leaf or a repo beside the umbrella

**Interfaces:**

- Produces:
  - `func Leaf(name string) (string, bool)`: the absolute folder of the umbrella's submodule named `name`, from
    the `.gitmodules` of the umbrella that holds `odin`; false when `odin` is not in an umbrella or the folder is
    missing.
  - `func Beside(name string) (string, bool)`: the absolute folder `<umbrella>/../name` (`ouroboric`, `mimir`);
    false when missing.
  - Both find `odin`'s root by walking up from the working directory to the `go.mod` whose module is
    `github.com/ouroboric-dev/odin`, then the umbrella by walking up from there to the first folder whose
    `.gitmodules` has a submodule whose path is `odin`'s path relative to that folder.

- [ ] **Step 1: Write the failing tests** on fixture trees in `t.TempDir()` (an umbrella folder with a
  `.gitmodules`, an `odin` folder with that `go.mod`), with the working directory set inside `odin`:
  - `TestLeafFlat`: `.gitmodules` with `odin` at `odin` and `voluspa` at `voluspa` → `Leaf("voluspa")` is
    `<u>/voluspa`, true.
  - `TestLeafGrouped`: `odin` at `engine/odin`, `voluspa` at `libraries/voluspa` → `<u>/libraries/voluspa`, true.
  - `TestLeafMissingFolder`: listed but not on disk → false.
  - `TestLeafNoUmbrella`: no `.gitmodules` above `odin` → false.
  - `TestLeafNamePrefix`: `odin-x` listed before `odin` → `Leaf("odin")` is `odin`'s folder.
  - `TestBeside`: `<u>/../mimir` exists → its path, true; missing → false.
- [ ] **Step 2: Run** `GOWORK=off go test ./internal/umbrellatest/` → FAIL (package missing).
- [ ] **Step 3: Implement** with a small parser of `.gitmodules` (sections `[submodule "<name>"]`, keys `path`),
  stdlib only, no `git` process.
- [ ] **Step 4: Run** the tests → PASS.
- [ ] **Step 5: Change the callers** to `umbrellatest.Leaf` or `umbrellatest.Beside`, keeping each caller's
  behaviour when the folder is missing (the skips keep their messages, with "in the yggdrasil umbrella" kept).
- [ ] **Step 6: Run** `go test ./internal/cli/ ./internal/task/ ./internal/uimeasure/` inside today's umbrella →
  the same tests pass and skip as on `main` (compare `go test -json` counts of pass and skip with `main`'s), and
  `GOWORK=off go test ./...` in a lone clone of `odin` → passes, with the sibling tests skipped.
- [ ] **Step 7: Commit, push as the bot, open the PR** (`odin`, branch `tree-standards-umbrellatest`).

---

## Slice 3: guardrails (design §13 step 4, the part that needs no move)

### Task 6: the guardrail and baseline schemas in `gungnir`

Tell the other working session first (Global Constraints).

**Files:**

- Create: `schema/guardrails.schema.json`, `schema/baseline.schema.json`, `schema/guardrails.go`,
  `schema/guardrails_test.go`, `schema/testdata/guardrails/` (valid and invalid examples)

**Interfaces:**

- Produces:

  ```go
  type Guardrails struct {
      Version int            `yaml:"version"`         // 1
      Guarded []GuardedPath  `yaml:"guarded"`
      Suite   []SuiteEntry   `yaml:"suite,omitempty"`
  }
  type GuardedPath struct{ Path, Why string }          // yaml: path, why; both required
  type SuiteEntry struct{ Path, Tests string }         // yaml: path, tests; tests is a Go regexp
  type Baseline struct {
      Guarded []string          `yaml:"guarded"`
      Images  *ImageRule        `yaml:"images,omitempty"`
  }
  type ImageRule struct{ MinAgeDays int `yaml:"min_age_days"` }

  func LoadGuardrails(dir string) (*Guardrails, error) // dir/guardrails.yaml; fs.ErrNotExist (wrapped) when absent
  func LoadBaseline(path string) (*Baseline, error)
  func ValidGlob(pattern string) error
  func MatchGlob(pattern, path string) bool
  func (g *Guardrails) Match(path string) (GuardedPath, bool) // the first entry whose glob matches
  ```

- The glob dialect, written into both schemas' descriptions: segments split on `/`; `*`, `?` and `[...]` match
  within one segment as `path.Match` does; a segment that is exactly `**` matches zero or more segments;
  `{a,b,c}` inside a segment means any of the alternatives, not nested. No leading `/`, no `./`, no `..`, no empty
  segment. A pattern with no wildcard matches that exact path, which may be a submodule.

- [ ] **Step 1: Write the failing tests:**
  - `TestMatchGlob`, table-driven:

    ```text
    internal/{gate,ledger}/**   internal/gate/store.go        true
    internal/{gate,ledger}/**   internal/gates.go             false
    .github/workflows/**        .github/workflows/ci.yml      true
    **/graph.yaml               graph.yaml                    true
    **/graph.yaml               graphs/software/graph.yaml    true
    sandbox*.go                 sandbox_test.go               true
    sandbox*.go                 x/sandbox.go                  false
    products/yggdrasil          products/yggdrasil            true
    products/yggdrasil          products/yggdrasil/odin       false
    internal/engine/*_test.go   internal/engine/a/b_test.go   false
    ```

  - `TestValidGlob`: refuses `/abs`, `./x`, `a/../b`, `a//b`, `a/{b`, `{a,{b}}`, `[`; accepts every pattern of
    design §10's table.
  - `TestLoadGuardrails`: the odin example of design §10 loads; a missing file gives `errors.Is(err,
    fs.ErrNotExist)`; `version: 2`, an entry with no `why`, an unknown field, a bad glob and a `tests` that is no
    regexp are each refused with an error naming the entry.
  - `TestLoadBaseline`: both baselines of design §9.2 load; `min_age_days: 0` and an unknown field are refused.
  - `TestGuardrailsMatch`: returns the entry with its `why`.
  - `TestSchemasValidateExamples`: every file under `schema/testdata/guardrails/valid/` passes the JSON schema
    and every one under `invalid/` fails, in the way the other schema tests of `gungnir` check their schemas.
- [ ] **Step 2: Run** `GOWORK=off go test ./schema/ -run 'Glob|Guardrails|Baseline|SchemasValidateExamples'` →
  FAIL.
- [ ] **Step 3: Implement** in `schema/guardrails.go` and the two JSON schemas, following `umbrella.go`'s loading
  and strict decoding (unknown fields refused).
- [ ] **Step 4: Run** the tests → PASS; `GOWORK=off go test ./...` and `go vet ./...` → pass.
- [ ] **Step 5: Commit, push as the bot, open the PR** (`gungnir`, branch `tree-standards-guardrails`).

### Task 7: the map tool

**Files:**

- Create: `gungnir/cmd/guardrails/main.go`, `gungnir/cmd/guardrails/main_test.go`;
  `ouroboric/scripts/guardrails-map.sh`, `ouroboric/scripts/tests/guardrails-map.test.sh`
- Modify: `ouroboric/AGENTS.md` (one row of the scripts table)

**Interfaces:**

- Consumes: `LoadGuardrails`, `MatchGlob`, `ValidGlob` (Task 6), `ygg_leaf` (Task 4).
- Produces: `guardrails check DIR...`: for each repo DIR, loads `guardrails.yaml`, lists the repo's tracked paths
  (`git -C DIR ls-files`, where a submodule is one entry), prints one line per entry
  `DIR<TAB>PATTERN<TAB>N files<TAB>WHY`, and prints `DIR: guards nothing` when the file is absent. Exit 0 when
  every file is valid and every pattern matches at least one path; exit 1 when any pattern matches nothing (the
  line ends `UNMATCHED`) or a file is invalid; exit 2 on usage. `scripts/guardrails-map.sh [--yggdrasil DIR]
  REPO_DIR...` runs it from the umbrella's `gungnir` with `GOWORK=off go run ./cmd/guardrails check`.

- [ ] **Step 1: Write the failing Go test** `TestCheck` on fixture repos made with `git init` in `t.TempDir()`:
  one with a valid file whose patterns all match (exit 0, one line per entry); one with a pattern that matches
  nothing (exit 1, `UNMATCHED`); one with a submodule-like path entry recorded with `git update-index --add
  --cacheinfo 160000,<sha>,products/yggdrasil` matched by `products/yggdrasil` (exit 0); one with no file
  (`guards nothing`, exit 0); one with an invalid file (exit 1).
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS.
- [ ] **Step 5: Write `scripts/tests/guardrails-map.test.sh`**: it runs the script on a fixture umbrella whose
  `gungnir` is a link to the real one, and on a fixture repo with an unmatched pattern → exit 1. Run → FAIL, write
  the script, run → PASS. `shellcheck` passes.
- [ ] **Step 6: Commit and open the two PRs** (`gungnir` first; the `ouroboric` PR after it merges, with the
  `AGENTS.md` row).

### Task 8: the first `guardrails.yaml` files

**Files (one PR per repo, branch `tree-standards-guardrails-files`):**

- Create `guardrails.yaml` in `ouroboric`, `gungnir`, `odin`, `gleipnir`, `voluspa`, `helheim-go` and
  `midgard-react`. `jormungandr`, `havamal` and `niflheim-local` get none: the baseline only (`niflheim-local` has
  no `devcontainer/`).

The entries, each with its `why` (version 1 in each file):

| Repo | `path` | `why` |
| --- | --- | --- |
| `ouroboric` | `standards/**` | the company's standards |
| | `products/yggdrasil` | the release that runs: moving this pin is a release |
| `gungnir` | `gate.go` | the approval points and their kinds |
| | `sandbox*.go` | what a sandbox may do |
| | `schema/**` | every contract and file format |
| `odin` | the four entries of design §10's example, without `suite:` | as written there |
| `gleipnir` | `sandbox/**` | the sandbox itself |
| | `checks/**` | how checks run and report |
| | `scan/**` | the secret scan |
| `voluspa` | `**/graph.yaml` | every graph is guarded whole; a change adds a new graph |
| `helheim-go`, `midgard-react` | `devcontainer/checks/**` | the realm's checks (YG-HV-01) |
| | `devcontainer/Containerfile` | the realm's image |

- [ ] **Step 1: Write the files.**
- [ ] **Step 2: Verify** with `scripts/guardrails-map.sh <each repo>` → exit 0, no `UNMATCHED`.
- [ ] **Step 3: Commit, push as the bot, open one PR per repo**, then a pointer PR in `yggdrasil` for the six
  leaves (with Task 3's pointers if those are still open).

---

## Slice 4: the move (design §13 steps 3 and 4), in the agreed window

Start only when the other working session names the window. Tell it when the move merges.

### Task 9: `odin`'s example configs name the grouped paths

**Files:**

- Modify: `testdata/smoke-content/factory.example.yaml`, `testdata/smoke-realms/factory.example.yaml`,
  `internal/cli/smoke_content_test.go:100`, `internal/cli/smoke_realms_test.go:99`, and every other hit of
  `git grep -n '/home/OPERATOR/yggdrasil/'`

- [ ] **Step 1: Change the expected strings in the two tests** to the grouped paths
  (`/home/OPERATOR/yggdrasil/libraries/voluspa`, `/home/OPERATOR/yggdrasil/engine/odin/testdata/...`). Run
  `go test ./internal/cli/ -run 'SmokeContent|SmokeRealms|TestTheContentSmokeFilesLoad'` → FAIL.
- [ ] **Step 2: Change the examples** (`engine/odin`, `engine/jormungandr`, `libraries/voluspa`). Run → PASS.
- [ ] **Step 3: Commit, push as the bot, open the PR** (`odin`, branch `tree-standards-grouped-examples`). It
  merges in the window, just before Task 10's PR.

### Task 10: `yggdrasil`'s grouped folders

**Files:**

- Modify: `.gitmodules` and the gitlinks (by `git mv`), `go.work`, `README.md`, `AGENTS.md`, `REPOS.md` if it
  names paths, and every link that `git grep -nE '\]\((\.\./)*(\./)?(gungnir|odin|gleipnir|jormungandr|voluspa|havamal|helheim-go|midgard-react|niflheim-local)/'`
  finds in `yggdrasil`'s own files

- [ ] **Step 1: Move** each submodule with `git mv <name> <group>/<name>` (the nine of Global Constraints).
  `git config --file .gitmodules --get-regexp '^submodule\..*\.path$'` then shows the nine names unchanged and the
  grouped paths.
- [ ] **Step 2: Rewrite `go.work`'s `use` block** with the nine grouped paths, sorted.
- [ ] **Step 3: Fix the links** the grep finds, and the folder map in `README.md` and `AGENTS.md`.
- [ ] **Step 4: Move `odin`'s pointer** to the merge of Task 9.
- [ ] **Step 5: Verify** in a fresh clone of the branch with `git submodule update --init`:
  `scripts/ygg-build.sh --yggdrasil <clone> --out <scratch>/ygg --beside-path` → builds;
  `cd <clone>/engine/odin && go test ./internal/cli/ -run 'SmokeContent|TestTheContentSmokeFilesLoad|RealmsContent'` → passes,
  not skipped; `scripts/ygg-smoke-content.sh --yggdrasil <clone>` → `smoke-content: PASS` (no money: scripted
  agents).
- [ ] **Step 6: Commit, push as the bot, open the PR** (`yggdrasil`, branch `tree-standards-grouped`).
- [ ] **Step 7: After the founder merges it,** send the founder the zsh commands to update a local umbrella
  (`scripts/ygg-regroup.sh --dry-run <umbrella>`, then the same without `--dry-run`) and to fix each `~/ygg-it` config that names a
  flat path (`grep -rn 'yggdrasil/\(odin\|voluspa\|jormungandr\|gungnir\|gleipnir\)' ~/ygg-it/*.yaml`), and tell
  the other working session.

### Task 11: the two `umbrella.yaml` files, and `yggdrasil`'s `guardrails.yaml`

**Files:**

- Create: `ouroboric/umbrella.yaml`; `yggdrasil/umbrella.yaml`; `yggdrasil/guardrails.yaml`

- [ ] **Step 1: Write `ouroboric/umbrella.yaml`:**

  ```yaml
  root: true
  owner: ouroboric-dev
  visibility: public
  children:
    products/yggdrasil: { kind: umbrella, owner: ouroboric-dev, visibility: public }
  ```

  `products/asgard` and `mimir` stay unlisted (design §6, §7.2).
- [ ] **Step 2: Write `yggdrasil/umbrella.yaml`**, with no `root` (it is a node of `ouroboric`'s tree), listing
  the four engine leaves only, as the change graph design (yggdrasil#242, §7.1) proposes; the libraries and the
  realm repos stay unlisted until their realms exist:

  ```yaml
  owner: ouroboric-dev
  visibility: public
  children:
    engine/gungnir:     { kind: leaf, owner: ouroboric-dev, visibility: public, realm: nidavellir-go, realm_version: 0.1.0 }
    engine/odin:        { kind: leaf, owner: ouroboric-dev, visibility: public, realm: nidavellir-go, realm_version: 0.1.0 }
    engine/gleipnir:    { kind: leaf, owner: ouroboric-dev, visibility: public, realm: nidavellir-go, realm_version: 0.1.0 }
    engine/jormungandr: { kind: leaf, owner: ouroboric-dev, visibility: public, realm: nidavellir-go, realm_version: 0.1.0 }
  ```

- [ ] **Step 3: Write `yggdrasil/guardrails.yaml`:** `umbrella.yaml` (the tree's shape), `.gitmodules` (where each
  leaf comes from), `go.work` (which modules build together), `standards/**` (Yggdrasil's standards).
- [ ] **Step 4: Verify.** Each file validates: `scripts/guardrails-map.sh` on `yggdrasil` → exit 0; both
  `umbrella.yaml` files load with `gungnir`'s `schema.LoadUmbrella` (a `go test` in a scratch module that uses
  the umbrella's `go.work`, or `ygg doctor --root <ouroboric clone>` if its output names the tree). From an
  `ouroboric` clone with `products/yggdrasil` checked out at the branch, Odin's `tree.FindRoot` from
  `products/yggdrasil/engine/odin` gives the root `ouroboric` and the path `products/yggdrasil/engine/odin`.
- [ ] **Step 5: Commit, push as the bot, open the two PRs** (`yggdrasil` first, then `ouroboric` with its
  `products/yggdrasil` pointer moved to that merge).

---

## After this plan

- Step 2 (`check-standards`, the RR-13 exception as `EX-2026-001`), then the change graph's plan (yggdrasil#242).
- The change graph design's §7.1 gives `yggdrasil` `root: true`, and its §9 says "a fresh clone of `yggdrasil`".
  With Task 11, `yggdrasil` is not a root: a run on it starts from a fresh clone of `ouroboric` with
  `products/yggdrasil` at `main`. That design is corrected before its plan is written.
