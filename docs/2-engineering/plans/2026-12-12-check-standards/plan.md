---
title: The tree and its standards, step 2, check-standards (plan)
status: draft
date: 2026-12-12
related: [../../../1-company/design/2026-12-11-tree-and-standards-design.md, ../2026-12-11-tree-and-standards/plan.md]
style: procedure
---

# The tree and its standards: step 2, `check-standards` implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** one check, `check-standards`, that every repo's `lint` job runs. It refuses a rule heading that does not
parse, a rule that loosens one above, a data file that loosens the level above, a wrong exception, and an
`AGENTS.md` whose chain of standards does not match the tree. It records the RR-13 exception as `EX-2026-001`.

**Architecture:** three slices, each merged before the next starts.

1. Slice 1 builds the check in `ouroboric`: a Python module with pure checks over the chain's files, and a small
   git layer that walks the tree from the root.
2. Slice 2 brings `yggdrasil` under it, after the founder tags `ouroboric` `v0.1.0`.
3. Slice 3 rolls the base-CI piece out to every other repo, one pull request each.

The tool is pinned by tag in each repo. The rules it reads come from each umbrella's `main`, so a new rule binds at
once (design §9.5).

**Tech Stack:** Python 3.11+ with PyYAML 6.0.4 (the only dependency, pinned), git (shallow and sparse clones),
pre-commit (a `language: python` hook), and bash for the tests (the `scripts/tests/*.test.sh` conventions).

**Spec:** `docs/1-company/design/2026-12-11-tree-and-standards-design.md`, §8.5, §9.1 to §9.3, §9.5 and §13 step 2.
Steps 1, 3 and 4 were built by `docs/2-engineering/plans/2026-12-11-tree-and-standards/plan.md`.

## The founder's answers (2026-12-12)

- **Delivery:** a base-CI pre-commit piece, `standards`, that runs the hook from `ouroboric` at a release tag. No
  workflow file changes, so the bot can roll it out.
- **Expired exception:** the umbrella that holds the record fails, and each repo in its scope warns and passes.
- **In this step:** each umbrella checks the children it lists, at their pinned commits, and the rollout to every
  repo.
- **Not in this step:** the pull request template's question (§9.4), and the factory ladder rung (§9.5). The
  ladder is `odin` work that waits for the change graph (yggdrasil#242).

## Global Constraints

- A rule heading has exactly the form `## <ID> (MUST|SHOULD|MAY) <title>`, only in `standards/**/*.md` (design §9.1).
- `<ID>` is `<PREFIX>-<AREA>-<NN>` (`OU-HV-02`, `YG-RE-01`) or the legacy form `<PREFIX>-<NN>` (`RR-13`). Each
  part is uppercase letters, and `NN` is two or more digits. Existing IDs keep their names.
- A `Tightens:` line is optional. When present, it is the first non-blank line under the heading, either
  `Tightens: none` or `Tightens: <ID>[ (<text>)][, <ID>[ (<text>)]]...`.
- The strength order is MUST > SHOULD > MAY. A rule that tightens another may not have a weaker word.
- Data files merge one way: a list holds every entry of the list above (exact strings), a mapping merges key by key,
  a number moves only in its known stricter direction, and any other scalar is equal (design §9.2).
- Exception fields: `id` (`EX-YYYY-NNN`), `rule`, `scope` (repo names, or `["*"]`), `what`, `why`, `approved_by`,
  `date`, `expires` (`standards/urd/README.md`, OU-UR-01). IDs are unique across the tree.
- An exception may excuse only a rule that its own level defines. It "can't excuse a rule from a higher one."
- An expired exception fails the umbrella that holds it. Each repo in its scope gets a warning and passes.
- `EX-2026-001`: rule `RR-13`, scope `[helheim-go, odin, gleipnir]`, what `golang:1.26.12-bookworm, 3 days old`,
  why `GO-2026-7052 fails every API task's deps check`, approved by `founder`, date `2026-12-11`, expires
  `2026-12-22` (design §9.3).
- The chain is the `## Standards` section of `AGENTS.md`: an ordered list of `[Name](link)`. A link is either
  `standards/README.md` (this repo is the level), or `https://github.com/<owner>/<repo>/blob/main/standards/README.md`.
- Submodules inside `standards/` are not rule files (design §9.5), and neither is any file in a fenced code block.
- Operator scripts serve any operator: no personal path or account in a committed file
  (`scripts/check-repos.sh --check operator`).
- Never read `huldra` or any hidden suite. `mimir` and `huldra` are never listed in an `umbrella.yaml`.
- Every change goes through a branch and a pull request: push with `scripts/as-bot.sh <repo> git push`, and open it
  with `scripts/pr-open.sh`. A commit that edits `.github/workflows/**` goes first and alone, for the founder to push
  (this plan should need none).
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and no session link.
- The founder creates every release tag. The plan stops for it after slice 1.

## Review Focus

1. **A heading in a code fence** (`standards/README.md` shows `## YG-HV-01 ...` as an example inside one) must not
   count as a rule. If it did, the ID would be counted twice and the check would fail on the real tree on its first
   run. Test in Task 1.
2. **A pull request that edits the checked umbrella's own `standards/`** must be checked against its working tree, not
   against `main` fetched from GitHub. Otherwise the check approves the old rules and misses the change. Test in
   Task 4.
3. **A leaf that drops a level from its chain** (it lists `[Ouroboric]` only) would quietly escape Yggdrasil's rules.
   The expected chain is derived from the tree, never from what the repo declares. Test in Task 4.
4. **The network fails, or a repo or commit is missing.** The run must exit 2 and name what it could not fetch. It
   must never print OK. Test in Task 4.
5. **An exception's scope with a typo** (`odinn`) would cover nothing, and nobody would notice. A scope entry must
   name a repo below its level. Test in Task 3.

---

## Slice 1: the check, in `ouroboric`

### Task 1: rule headings along the chain

**Files:**

- Create: `scripts/check_standards.py`, `scripts/tests/check-standards.test.sh`, `scripts/testdata/check-standards/`
  (fixture trees, one folder per case)
- Test: `scripts/tests/check-standards.test.sh`

**Interfaces:**

- Produces, in `scripts/check_standards.py`:
  - `@dataclass(frozen=True) class Problem: where: str; message: str; warning: bool = False`. It prints as
    `check-standards: <where>: <message>`, with the word `warning:` and a space before the message when it is a warning.
  - `@dataclass(frozen=True) class Level: name: str; standards: Path`. `name` is the repo name (`ouroboric`), and
    `standards` is its `standards/` folder on disk. A chain is a `list[Level]`, root first.
  - `@dataclass(frozen=True) class Rule: id: str; word: str; title: str; tightens: tuple[str, ...]; level: str;
    where: str`. `where` is `<level>:standards/<path>:<line>`.
  - `parse_rules(level: Level) -> tuple[list[Rule], list[Problem]]`
  - `check_rules(chain: list[Level]) -> tuple[dict[str, Rule], list[Problem]]`. It returns every rule by ID.
- The test file runs cases as `python3 -I -c 'import sys; sys.path.insert(0, "scripts"); ...'`, or through
  `main` once Task 4 exists. It follows `impeccable-record.test.sh` (`check`, `ok`/`FAIL` lines, `mktemp -d`, a
  `trap` that removes it).

- [ ] **Step 1: Write the failing tests.** Each case builds a two-level chain (`top`, `low`) under the fixture folder
  and asserts the problem's message substring:
  - `c_rules_ok`: `## OU-AA-01 (MUST) x` with `Tightens: none`, and `## RR-01 (SHOULD) y` with no line, give no problem.
  - `c_fence`: a rule heading inside a ```` ``` ```` fence and inside a `~~~` fence is not a rule. With the same ID
    defined for real below, it gives no problem.
  - `c_bad_heading`: `## OU-AA-02 MUST x`, `### OU-AA-03 (MUST) x` and `## OU-AA-04 (MUSTN'T) x` each give
    "rule heading does not parse".
  - `c_dup`: one ID in both levels gives "duplicate rule ID OU-AA-01 (also in top:standards/a.md:".
  - `c_prefix`: `low` defines `OU-BB-01` while `top` uses prefix `OU` gives "prefix OU belongs to top".
  - `c_tightens_unknown`: `Tightens: OU-ZZ-09` gives "tightens OU-ZZ-09, which no level above defines". A target
    in the same level gives the same message.
  - `c_tightens_weaker`: a SHOULD that tightens a MUST gives "is a SHOULD but tightens OU-AA-01, a MUST".
  - `c_tightens_syntax`: `Tightens: OU-AA-01 and more` gives "Tightens line does not parse".
  - `c_submodule`: a `standards/mimir` folder with a `.git` file and rule-like `.md` files inside is skipped.
  - `c_real_tree`: `ouroboric/standards` (this repo) as a one-level chain gives no problem.
- [ ] **Step 2: Run the tests** with `bash scripts/tests/check-standards.test.sh`. Expected: every case prints
  FAIL, because the module does not exist.
- [ ] **Step 3: Implement `parse_rules` and `check_rules`.**
  - A line looks like a rule when it matches `^#{1,6}\s+[A-Z]{2,}(-[A-Z0-9]+)+\b`.
  - It is a rule when it matches `^## (?P<id>[A-Z]{2,}(?:-[A-Z]{2,})?-\d{2,}) \((?P<word>MUST|SHOULD|MAY)\) (?P<title>\S.*)$`.
  - A prefix belongs to the highest level that uses it.
  - Walk `standards/**/*.md` in sorted order, and skip any folder that holds a `.git` entry.
- [ ] **Step 4: Run the tests.** Expected: every case prints ok.
- [ ] **Step 5: Commit** `scripts/check_standards.py`, the test file and its fixtures: "check-standards: rule
  headings along the chain".

### Task 2: data files merge one way

**Files:**

- Modify: `scripts/check_standards.py`, `scripts/tests/check-standards.test.sh`, fixtures

**Interfaces:**

- Produces: `check_data(chain: list[Level]) -> list[Problem]`.
- Produces: the constant `STRICTER: dict[tuple[str, str], str] = {("hvergelmir/baseline.yaml", "images.min_age_days"): "higher"}`.
  It is the only number with a known direction. A new limit adds an entry here, in the same pull request as the rule.

- [ ] **Step 1: Write the failing tests.**
  - `c_data_ok`: the real pair of baselines (copies of both levels' `standards/hvergelmir/baseline.yaml`) gives no
    problem.
  - `c_data_drop`: a lower `guarded` list without `standards/**` gives
    "hvergelmir/baseline.yaml: guarded: drops standards/** from top".
  - `c_data_narrow`: `.github/workflows/ci.yml` below, in place of `.github/workflows/**`, counts as a drop.
  - `c_data_lower`: `images.min_age_days: 7` below 14 gives "images.min_age_days: 7 loosens 14 (top)".
  - `c_data_unknown`: a number with no `STRICTER` entry gives "no direction is known for this number".
  - `c_data_absent`: a key absent below is inherited and gives no problem. A file absent below gives no problem.
  - `c_data_exceptions`: `urd/exceptions.yaml` is never merged.
  - `c_data_bad_yaml`: a file that does not parse gives "does not parse", with its path.
- [ ] **Step 2: Run the tests.** Expected: the new cases print FAIL.
- [ ] **Step 3: Implement `check_data`.**
  - Every `standards/**/*.yaml` file at the same relative path in two neighbouring levels merges, except
    `urd/exceptions.yaml`.
  - Each level compares with the merged value of every level above it.
  - Load with `yaml.safe_load`.
- [ ] **Step 4: Run the tests.** Expected: every case prints ok.
- [ ] **Step 5: Commit:** "check-standards: data files merge one way".

### Task 3: exceptions

**Files:**

- Modify: `scripts/check_standards.py`, `scripts/tests/check-standards.test.sh`, fixtures

**Interfaces:**

- Consumes: `check_rules`' rule map (Task 1).
- Produces: `check_exceptions(chain: list[Level], rules: dict[str, Rule], repo: str, below: dict[str, set[str]], today: date) -> list[Problem]`.
  - `repo` is the name of the repo being checked.
  - `below[level]` is the set of repo names under that level in the tree (Task 4 fills it).

- [ ] **Step 1: Write the failing tests.** `today` is `2026-12-12` unless a case says otherwise.
  - `c_ex_ok`: `EX-2026-001` as in Global Constraints, in `low`, gives no problem when `low` defines `RR-13` and
    `below["low"]` holds the three repos.
  - `c_ex_fields`: a record with no `why` gives "EX-2026-001: missing field why". A bad ID such as `EX-26-1`
    gives "EX-26-1: the ID is not EX-YYYY-NNN".
  - `c_ex_dup`: the same ID at two levels gives "EX-2026-001: duplicate exception ID".
  - `c_ex_higher_rule`: `low` excusing `OU-AA-01` (a `top` rule) gives "rule OU-AA-01 is not a rule of low".
  - `c_ex_scope`: the scope `odinn` gives "scope odinn is not a repo below low".
  - `c_ex_dates`: `expires` before `date` gives "expires before its date".
  - `c_ex_expired_owner`: `today=2026-12-23` with `repo="low"` gives the error "EX-2026-001: expired on 2026-12-22".
  - `c_ex_expired_scope`: `today=2026-12-23` with `repo="odin"` gives the same text as a warning. With
    `repo="voluspa"`, which is not in scope, it gives nothing.
  - `c_ex_real`: ouroboric's own `EX-2026-002` with the real ouroboric standards gives no problem.
- [ ] **Step 2: Run the tests.** Expected: the new cases print FAIL.
- [ ] **Step 3: Implement `check_exceptions`.** `expires` is the last day covered, so the record has expired when
  `today > expires`.
- [ ] **Step 4: Run the tests.** Expected: every case prints ok.
- [ ] **Step 5: Commit:** "check-standards: exceptions".

### Task 4: the tree, the chain and the command

**Files:**

- Modify: `scripts/check_standards.py`, `scripts/tests/check-standards.test.sh`
- Test fixtures: built at run time as local git repos under `mktemp -d`, and reached through `--github file://$T/`.

**Interfaces:**

- Produces:
  - `class Tree`. Its constructor is `Tree(github: str, workdir: Path, local: Path, local_repo: str)`.
    - It fetches with `fetch(repo: str, ref: str = "main") -> Path`, where `repo` is `owner/name`.
    - A fetch is a cached shallow, sparse clone: `git clone --depth 1 --filter=blob:none --sparse`, then
      `git sparse-checkout set standards`. Root files come with cone mode. For a commit, it is `git fetch --depth 1
      origin <sha>`.
    - `local_repo` is served from `local`, the working tree, and never fetched (Review Focus 2).
  - `derive_chain(tree: Tree, root: str, repo: str) -> list[str]`. It walks `umbrella.yaml` from `root`, a child of
    `kind: umbrella` at a time. Each child's repo comes from the umbrella's `.gitmodules` `url`, normalised to
    `owner/name`.
    - The chain is the path of umbrellas from the root to the one that lists `repo`, plus `repo` itself when it is
      an umbrella.
    - A repo that no umbrella lists gets `[root]`.
    - It also returns `below: dict[str, set[str]]`, for Task 3.
    - It refuses a root whose `umbrella.yaml` lacks `root: true`.
  - `declared_chain(agents_md: str, self_repo: str) -> list[str]`. It reads the `## Standards` ordered list and maps
    each link to `owner/name`: a relative `standards/README.md` maps to `self_repo`.
  - `main(argv: list[str] | None = None) -> int`. It returns 0 (no error, warnings allowed), 1 (an error) or
    2 (usage, or a fetch failure, with the repo and ref named).
- CLI: `check-standards --root OWNER/NAME [--repo OWNER/NAME] [--github URL] [--today YYYY-MM-DD] [DIR]`.
  - `DIR` defaults to `.`.
  - `--repo` defaults to `$GITHUB_REPOSITORY`, and otherwise to the `origin` URL of `DIR`.
  - `--github` defaults to `https://github.com/`. URLs are rewritten by replacing that prefix, and an SSH
    `git@github.com:` form is normalised first.
- What `main` runs:
  1. `declared_chain` must equal `derive_chain`: "AGENTS.md chain is [a, b], expected [a, b, c]". A missing section
     gives "AGENTS.md has no ## Standards chain".
  2. `check_rules`, `check_data` and `check_exceptions` run over the derived chain.
  3. **Children:** when `DIR` holds `umbrella.yaml`, each listed child is checked at its pinned commit
     (`git -C DIR ls-tree HEAD <path>`), using only step 1, with the child's own name.
     - A child listed `visibility: private` is a warning, "skipped: private".
     - A pin that changed in the working tree is checked at the new commit.

- [ ] **Step 1: Write the failing tests.** The fixture builder `tree_fixture` makes bare repos `org/root` (with
  `root: true` and child `products/mid`), `org/mid` (child `engine/leaf`), `org/leaf` and `org/loose` (listed
  nowhere). Each has an `AGENTS.md` chain and `uploadpack.allowAnySHA1InWant true`.
  - `c_cli_leaf_ok`: the leaf, with chain `[root, mid]`, exits 0.
  - `c_cli_dropped_level`: the leaf declaring `[root]` exits 1 with "expected [org/root, org/mid]".
  - `c_cli_loose`: `org/loose` with `[root]` exits 0.
  - `c_cli_local_wins`: in a clone of `org/mid`, add a duplicate rule ID to the working tree without committing. The
    run exits 1, which proves that the local level is read from the working tree.
  - `c_cli_children`: from a clone of `org/mid` whose pinned leaf commit has a wrong chain, the run exits 1 and names
    `engine/leaf`.
  - `c_cli_fetch_fail`: `--github file:///nonexistent/` exits 2, with a message naming `org/root`.
  - `c_cli_not_root`: a root without `root: true` exits 1.
  - `c_cli_no_section`: an `AGENTS.md` without the section exits 1.
- [ ] **Step 2: Run the tests.** Expected: the new cases print FAIL.
- [ ] **Step 3: Implement `Tree`, `derive_chain`, `declared_chain` and `main`.**
  - Every git call uses `GIT_TERMINAL_PROMPT=0` and a 60-second timeout.
  - The fetch cache lives in a `tempfile.TemporaryDirectory` for the length of one run.
- [ ] **Step 4: Run the whole test file, then run the check on the real tree.**
  - Run: `bash scripts/tests/check-standards.test.sh`. Expected: every case prints ok.
  - Run: `python3 -I scripts/check_standards.py --root ouroboric-dev/ouroboric .`. It needs PyYAML, so use a virtual
    environment. Expected: exit 0, with `products/yggdrasil` checked as a child. Record the output in the ledger.
- [ ] **Step 5: Commit:** "check-standards: the tree, the chain and the command".

### Task 5: the hook, the piece and the docs

**Files:**

- Create: `pyproject.toml`, `.pre-commit-hooks.yaml`, `scripts/templates/ci/pieces/standards.yaml`
- Modify:
  - `.pre-commit-config.yaml` (a `repo: local` hook, so `ouroboric` checks itself with its own code);
  - `scripts/add-ci.sh` and `scripts/tests/add-ci.test.sh` (`--add`);
  - `scripts/orgs/ouroboric-dev.json` (`ci` gains `standards`);
  - `scripts/templates/ci/README.md` (the piece's row);
  - `AGENTS.md` (the scripts table);
  - `standards/README.md` (one sentence: `check-standards` checks these rules in every repo's `lint`);
  - `REUSE.toml`, if the new files need it.

**Interfaces:**

- Consumes: `main` (Task 4).
- `pyproject.toml`:
  - project `ouroboric-check-standards`, version `0.1.0`, `requires-python = ">=3.11"`, dependencies
    `["PyYAML==6.0.4"]`;
  - `[project.scripts] check-standards = "check_standards:main"`;
  - setuptools `py-modules = ["check_standards"]` and `package-dir = {"" = "scripts"}`;
  - `build-system` pinned to the setuptools version that `pip index versions setuptools` shows as latest.
- `.pre-commit-hooks.yaml`: id `check-standards`, `entry: check-standards`, `language: python`,
  `pass_filenames: false`, `always_run: true`.
- `ouroboric`'s own hook, in `.pre-commit-config.yaml`:
  - `repo: local`, id `check-standards`, `language: python`;
  - `entry: python scripts/check_standards.py --root ouroboric-dev/ouroboric`;
  - `additional_dependencies: [PyYAML==6.0.4]`, `pass_filenames: false`, `always_run: true`.
- The piece `standards.yaml`: `repo: https://github.com/ouroboric-dev/ouroboric`, `rev: v0.1.0`, hook
  `check-standards` with `args: [--root, ouroboric-dev/ouroboric]`. It follows the piece format of
  `scripts/templates/ci/README.md`.
- `add-ci.sh --add <piece>[,<piece>] <dir>`. It appends the named pieces to an existing `.pre-commit-config.yaml`
  and copies their files. It touches nothing else.
  - It exits 2 and writes nothing when the config is missing, when a piece's `repo:` URL is already in it, or when a
    piece file would overwrite a file.
  - `--add` and `--upgrade` refuse each other.

- [ ] **Step 1: Write the failing tests** in `add-ci.test.sh`:
  - `--add standards` appends exactly the piece's lines;
  - a second `--add standards` exits 2 and leaves the file byte for byte;
  - `--add` on a folder without the config exits 2;
  - `--check` validates the new piece.
- [ ] **Step 2: Run** `bash scripts/tests/add-ci.test.sh`. Expected: the new cases print FAIL.
- [ ] **Step 3: Implement `--add`.** Add the files listed above.
- [ ] **Step 4: Prove the hook installs as a remote hook.**
  - Work in a scratch clone of `yggdrasil` at `origin/main`. Give it a temporary `.pre-commit-config.yaml` with one
    repo: `repo:` is this worktree's path, `rev:` is the branch's HEAD SHA, and the hook `check-standards` has
    `args: [--root, ouroboric-dev/ouroboric]`. Then run `pre-commit run check-standards --all-files`. (`try-repo`
    can't pass `args`.)
  - Expected: it exits 0, or fails only because `yggdrasil` lacks `EX-2026-001` (slice 2's work). Record the output.
  - Then run `bash scripts/tests/add-ci.test.sh`, `bash scripts/tests/check-standards.test.sh` and
    `bash scripts/tests/new-repo.test.sh`. Expected: no FAIL line.
- [ ] **Step 5: Commit, then open the pull request.**
  - Commit: "check-standards: the hook, the base-CI piece standards, add-ci.sh --add".
  - Push the branch with `scripts/as-bot.sh ouroboric git push -u origin <branch>`.
  - Open the pull request with `scripts/pr-open.sh ouroboric`. Its body names this plan, and says that the founder
    tags `v0.1.0` after the merge.
- [ ] **Step 6: Stop for the founder.** After the merge, give them the tag command in zsh:

  ```zsh
  cd ~/brunogbv/ouroboric/.worktrees/ouroboric-main-tools && git fetch origin && git tag -a v0.1.0 -m 'check-standards 0.1.0' origin/main && git push origin v0.1.0
  ```

## Slice 2: `yggdrasil` under the check

### Task 6: `EX-2026-001`, and the piece in `yggdrasil`

**Files (in yggdrasil, a fresh worktree from `origin/main`):**

- Create: `standards/urd/exceptions.yaml` (`EX-2026-001`, as in Global Constraints, with a header comment like
  `ouroboric`'s)
- Modify:
  - `.pre-commit-config.yaml` (with `ouroboric/scripts/add-ci.sh --add standards`);
  - `standards/urd/README.md` (it links to the file);
  - `standards/README.md`, only if a rule heading fails to parse.

- [ ] **Step 1:** Run `pre-commit run check-standards --all-files`. Expected: exit 0. Any failure is a real finding
  in yggdrasil's standards: fix it in this task, and record it in the ledger.
- [ ] **Step 2:** Prove the expiry. Run `check-standards --root ouroboric-dev/ouroboric --today 2026-12-23 .` in the
  worktree. Expected: exit 1, "EX-2026-001: expired on 2026-12-22".
- [ ] **Step 3:** Commit, push as the bot, and open the pull request with `pr-open.sh yggdrasil`.
  - The body says that the record must go on or after 2026-12-23, before `yggdrasil`'s `lint` fails.
  - Add a backlog line in my range: **B-401**, "remove EX-2026-001 once golang:1.26.12-bookworm is 14 days old".

## Slice 3: the rollout

### Task 7: the piece in every other repo

**Repos:** every repo that has the base CI. The tree's repos are `gungnir`, `odin`, `gleipnir`, `jormungandr`,
`voluspa`, `havamal`, `helheim-go`, `midgard-react` and `niflheim-local`. The company's repos are `.github`, `asgard`
and `mimir`. For `auto-ontology`, `openevolve`, `ouroboric-packages` and `tauri`, first check that they have
`lint.yml`: a fork without the base CI is skipped, and the ledger records why.

- [ ] **Step 1:** Message `yggdrasil-9e` before the first leaf PR, with the list. These PRs touch only
  `.pre-commit-config.yaml` (and `AGENTS.md` where a chain is wrong).
- [ ] **Step 2: For each repo,** in a fresh clone under the scratchpad, on the branch `standards-check` from
  `origin/main`:
  - run `add-ci.sh --add standards`, then `pre-commit run --all-files`;
  - fix a wrong `AGENTS.md` chain;
  - commit, push as the bot, and open the pull request.
  - Expected: one pull request per repo, each with `lint` green.
- [ ] **Step 3: Check the tree from the top.** After the pointer pull request moves `yggdrasil`'s leaf pointers, run
  `check-standards` in `ouroboric` and in `yggdrasil`. Expected: exit 0, every child checked.

## Not in this plan

- The pull request template's question (§9.4), and the factory ladder rung (§9.5): the founder's answer of
  2026-12-12.
- A query for other checks, such as "is this repo excused from RR-13 today?". No check needs one yet.
- Running `scripts/tests/*.test.sh` in `ouroboric`'s CI. Today they run by hand, as every other script test does.
- Asgard's template (step 7). It will name its own root in the piece's `args`, and its org in `repo:`.
