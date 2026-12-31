---
title: The Ouroboric tree and its standards
status: proposed
date: 2026-12-11
related: [../charter.md, ../repos.md, ../roadmap.md, ../../4-ways-of-working/docs-standard.md, ../../4-ways-of-working/writing-styles.md, "https://github.com/ouroboric-dev/yggdrasil/blob/main/docs/2-engineering/specs/2026-10-11-yggdrasil-v0-spec.md", "https://github.com/ouroboric-dev/yggdrasil/blob/main/docs/1-product/design/2026-12-09-process-library-design.md"]
style: direction
---

# The Ouroboric tree and its standards

| | |
| --- | --- |
| **Author** | the founder, with Claude Code (Opus 5.5), from a brainstorming session held 2026-12-11 |
| **Within** | a foundation laid before Yggdrasil's self-hosting stage 1 (Yggdrasil roadmap step 4), which gets its own design on top of this one |
| **Engineering specs** | edits to the Yggdrasil v0 spec and the docs standard (§12), then a plan in slices (§13) |
| **Process** | tier 3, [spec-driven development](../../4-ways-of-working/spec-driven-development.md) |

Each choice below is marked. **Decided** is the founder's, said in the session. **Proposed** is the author's call,
with its reason. A proposal marked "played back" was described to the founder in the session, who did not object;
it still stands for review with this document.

## 1. Summary

This design settles where everything lives in Ouroboric's tree of repositories, and how rules reach every part of
it. Its points:

- **`ouroboric` is the instance umbrella (L0), and it is public.** `yggdrasil` is its only product (L1) today. L0's
  pin of `yggdrasil` is the release that runs, so moving it is a release, and that always stops for a person.
- **`yggdrasil` groups its leaves by kind:** `engine/`, `libraries/` and `realms/`. `asgard` joins `realms/`.
- **Three wells lie beneath the tree, as in the Norse myth:** Urd, the record and the council; Mímir, the
  benchmarks; Hvergelmir, what gnaws at the roots and the guardrails that defend them.
- **`standards/` is the one home for every rule that binds the nodes below.** `docs/` explains, records and
  directs. A standard binds and is checked.
- **Each umbrella may have a `standards/` folder.** A lower one may add or tighten, never loosen. A loosening is
  only a recorded exception, owned by the level whose rule it bends.
- **Each repo names its guarded paths in `guardrails.yaml`.** A change to one of them stops at the hard approval
  point `guardrail-change`.
- **Four layers enforce it:** rule IDs, rules as data, exceptions with an end date, and guarded changes.

## 2. Why

- **The umbrella was undefined.** `ouroboric` holds `products/yggdrasil` and `products/asgard` as submodules, but
  only as a reference: no software reads them. A decision of 2026-12-09 named `ouroboric` the L0, while the v0
  spec says an L0 is private and holds the hidden suites. Self-hosting stage 1 makes `yggdrasil` a project of
  an L0, and its `umbrella.yaml` writes down the paths of the leaves. The shape must be settled before that.
- **Transparency.** The founder wants Ouroboric's own L0 public, so operators can see the pattern and copy it for
  their own companies. Asgard's company template is what they start from, so the pattern must match it.
- **The leaves sit in one flat list.** `yggdrasil` holds nine submodules side by side: the engine, the libraries
  and the realms look alike. A reader can't tell a realm repo from an engine part.
- **Standards are hard, and they must trickle down.** Today the company's standards sit in
  `docs/4-ways-of-working/` among process notes. Nothing states which rules bind which repos, so drift goes
  unseen. Two examples from this week:
  - **B-319:** midgard-react's checks named their results one way and helheim-go's another. Nothing stated the
    realm convention once, for every realm.
  - **The RR-13 exception:** the founder approved a 3-day-old Go image on 2026-12-11, against the rule that an
    image is at least two weeks old. It is recorded only in `helheim-go`'s `docs/architecture.md`, though it
    covers `odin` and `gleipnir` too.
- **The factory is about to change itself.** Stage 1 needs a precise border around what may not change without a
  person: spec §15.4's `guardrail-change`. It is named in `gungnir`, and nothing enforces it.

## 3. Goals, non-goals and anti-goals

**Goals:**

- A tree whose every node has one clear place, written down so humans and agents both read it.
- A standard that other companies copy: Asgard's company template carries it.
- One home for standards, with a rule for how they combine across levels, and checks that enforce it.
- A guardrail border precise enough for Odin to enforce in stage 1.

**Non-goals:**

- Building the stop `guardrail-change` in Odin. Stage 1's design specifies the engine. This design specifies the
  file it reads and the standard behind it. **Proposed:** `guardrails.yaml` files and their schema in `gungnir`
  are this work (§13 step 4); Odin reading them, the pointer stop included, is stage 1. The stop adds to the way
  pointers move up the tree, in any umbrella with a `guardrails.yaml`; it replaces nothing.
- Moving everything at once. §13 orders the work. Asgard's move and Mimir's submodule wait until convenient.
- Splitting spec-driven development into a standard and a doc (§8.3 leaves it open).

**Anti-goals:**

- **A private L0.** Transparency is the point.
- **Standards that a lower level can quietly override.** A standard that can be loosened stops being one.
- **A guardrail stop that fires on every change.** A stop that always fires tells the founder nothing.
- **A benchmark the factory can change.** A factory that improves itself against benchmarks must not reach them
  (Goodhart's law).

## 4. What exists today

Found in the session, 2026-12-11:

- **Odin's tree** (`odin/internal/tree`) already expects this shape. A root is "a project, or a company umbrella
  holding projects". An umbrella lists its children in `umbrella.yaml`, at any clean relative path, nested
  folders included. "Submodules an umbrella doesn't list as children are not nodes, and are never touched."
- **Hidden suites** reach the grader through `grader.suite_dir` in the operator's `factory.yaml`: an absolute
  folder. Nothing in Odin needs them inside L0. Only one sentence of the v0 spec (§11) puts them in a private
  submodule of L0.
- **Asgard** was decided a realm leaf of `yggdrasil` on 2026-10-17, "after Yggdrasil v0". It still sits in its own
  umbrella, and `docs/1-company/repos.md` still says it will move.
- **Mimir** is a standalone public repo of benchmark tasks in Harbor's format, written for any factory. The
  company map (`ouroboric-map.d2`) draws "Mimir benchmarks (later)" inside Yggdrasil.
- **Tightening only, going down,** already exists in two places: the v0 spec's privacy policy ("Policy MUST only
  tighten going down: factory defaults → L0 → L1 → leaf"), and the docs standard's table, where a product's
  `4-ways-of-working/` "inherits from the company; may add rules".
- **Rule IDs** already exist: the realm-readiness rules of the Ginnungagap design (RR-01 and on), and the
  readiness checklist's RB rules.
- **`guardrail-change`** is defined in `gungnir/gate.go`. No Odin code outside tests uses it. Odin's other hard
  stops (`policy-violation`, `real-secrets`, `shrink-guard`) show how one works (`odin/internal/engine/gates.go`).

## 5. The names

Yggdrasil is the world tree of Norse myth. The nine worlds hang in it. Its roots reach down to three wells (the
Prose Edda; the poem Grímnismál names the roots differently):

| Well | In the myth | In Ouroboric |
| --- | --- | --- |
| **Urðarbrunnr**, Urd's well | the gods hold council there each day; the three Norns, past, present and future, water the tree from it so it doesn't rot | the record and the council: ledgers, approvals, decisions, exceptions |
| **Mímisbrunnr**, Mímir's well | wisdom is hidden in it; Odin gave an eye for one drink | the benchmarks the factory is measured against |
| **Hvergelmir** | the dragon Níðhöggr gnaws the root from below | what gnaws at the tree, and the guardrails that defend it |

The ouroboros of Norse myth is Jörmungandr, the serpent that circles Midgard and bites its own tail. So
`ouroboric`, the L0, is the ring around everything, and the improvement loop of the charter. `yggdrasil` is the
tree. Its realms are the worlds in the tree. "L0 is the root" is the language of data structures, which draw
trees upside down; the myth's tree is `yggdrasil`.

## 6. The tree

**Decided:** `ouroboric` is the L0, and it is public. `yggdrasil` is its only L1 today.

**Decided:** `huldra`, the hidden suites, stays private and outside the tree. The founder chose an L0 without the
hidden suites over a private L0.

**Decided:** the shape below. **Played back:** the folder names `engine/`, `libraries/` and `realms/`.

```text
ouroboric/                                L0  company umbrella = instance umbrella, public
├─ umbrella.yaml                          root: true; one child: products/yggdrasil
├─ guardrails.yaml                  [H]   standards/**, and products/yggdrasil (the release)
├─ standards/                             every rule that binds the tree below (§8)
│  ├─ README.md                           what a standard is; the chain; what this level adds
│  ├─ urd/                          [U]   how records are kept; who approves what; exceptions.yaml
│  ├─ mimir/                        [M]   submodule, not listed in umbrella.yaml
│  ├─ hvergelmir/                   [H]   what a guardrail is; baseline.yaml; threat model; the map tool
│  ├─ docs.md                             moved from docs/4-ways-of-working/docs-standard.md
│  └─ writing.md                          moved from docs/4-ways-of-working/writing-styles.md
├─ docs/                                  company docs: charter, journal [U], research, branding
├─ scripts/                               operator scripts, check-standards among them
└─ products/
   └─ yggdrasil/                          L1  the factory
      ├─ umbrella.yaml                    its children: the paths below
      ├─ guardrails.yaml            [H]   umbrella.yaml, .gitmodules, go.work, standards/**
      ├─ standards/                       Yggdrasil's own rules: realms, interfaces, RR rules
      ├─ AGENTS.md  docs/  REPOS.md  go.work
      ├─ docs/2-engineering/changes/  [U] each change's proposal, delta and tasks
      ├─ .factory/runs/<id>/          [U] ledger.jsonl, gates/
      ├─ engine/                          L2 leaves                built with realm
      │  ├─ gungnir/                      contract, schemas        nidavellir-go
      │  ├─ odin/                         engine, ygg CLI          nidavellir-go
      │  ├─ gleipnir/                     sandbox, checks          nidavellir-go
      │  └─ jormungandr/                  the loop                 nidavellir-go
      ├─ libraries/
      │  ├─ voluspa/                      graphs, parts, prompts   (open, §14)
      │  └─ havamal/                      skills                   (open, §14)
      └─ realms/
         ├─ helheim-go/                   Go backends
         ├─ midgard-react/                React frontends
         ├─ niflheim-local/               the local runtime
         ├─ nidavellir-go/                command-line and desktop tools (new)
         └─ asgard/                       kickstart (moves in)

outside the tree
└─ huldra/                          [M]   hidden suites, private; the operator's factory.yaml points to it
```

Every leaf has its own `guardrails.yaml` **[H]** when it guards anything (§10).

### 6.1 What each level is

- **L0, the company umbrella, is the instance umbrella.** **Decided.** Odin's tree already accepts a company
  umbrella as a root. Every company that Asgard kickstarts gets the same shape: its company umbrella is its L0.
  The photographer's company umbrella is private; Ouroboric's is public.
- **The L1s are the company's products, under `products/`.** **Proposed:** the v0 spec's L0 layout says
  `projects/<name>/`; it becomes `products/<name>/`, the folder `ouroboric` already uses. Odin does not care
  about the name.
- **`yggdrasil` has two roles in the tree.** It is a project the factory changes, and L0's pin of it is the
  release that runs. For any other project, a run ends by moving its pointer up the tree. For `yggdrasil`, moving
  L0's pointer is a release. **Decided:** that move always stops for a person. **Proposed:** L0's own
  `guardrails.yaml` guards the path `products/yggdrasil`, so the release rule is one more guarded path, not a
  special case (§10).
- **Other companies' products are not here.** A client company's products live in its own L0.
- **The likeliest next L1** is something Ouroboric builds with Yggdrasil for itself, such as the ouroboric.dev
  site: an ordinary project, and the clearest example of the pattern. Mimir is not an L1 (§7.2).

### 6.2 Realm repos and the realm of a leaf

"Realm" has two meanings, and the tree keeps them apart:

- **A realm repo** teaches the factory how to build one kind of software: its graph pack, templates and checks
  (`helheim-go`, `midgard-react`). These sit in `realms/`.
- **The realm of a leaf** is the realm the factory uses to change that leaf. In stage 1, `odin`'s realm is
  `nidavellir-go`. **Decided 2026-12-11:** `nidavellir-go` is a new realm for command-line and desktop tools.
  `odin` is not a backend, so `helheim-go`'s `contract`, `authz` and `integration` checks don't fit it.

`odin` is not a realm repo. That is correct: `yggdrasil`'s leaves come in three kinds, and only one kind is
realms.

### 6.3 Folders, not umbrellas

**Proposed:** `engine/`, `libraries/` and `realms/` are plain folders. `yggdrasil`'s `umbrella.yaml` lists each
leaf by its nested path (`engine/odin`). The v0 spec allows a new umbrella level only "when a subtree has its own
contract and its own acceptance tests"; these groups have neither.

## 7. The three wells

**Decided:** the three wells are a standard, defined now, even before every part of them moves. Each well has a
central home in `standards/`, and places spread through the tree where its work happens. A well's README lists
every place it has, so a person or an agent finds all of it from one page.

### 7.1 Urd: the record and the council

| Place | What |
| --- | --- |
| `standards/urd/` (central) | how a decision is recorded; who approves which approval point; `exceptions.yaml` (§9.3) |
| `docs/6-journal/` (each company) | the company's decisions and lessons |
| `docs/2-engineering/changes/` (each product) | each change's proposal, delta and tasks |
| `.factory/runs/<id>/` (each L1) | each run's ledger and approvals |

**Proposed:** the journal stays in `docs/6-journal/`. It is a record, not a standard (§8), and every company's
docs share the same numbered layout. `standards/urd/` says how records are kept; the records stay where they
are made.

### 7.2 Mímir: the benchmarks

**Decided:** `mimir` is a submodule of L0 that `umbrella.yaml` does not list. It is visible and pinned, and the
factory can never change it.

| Place | What |
| --- | --- |
| `standards/mimir/` (central) | the `mimir` repo itself: public tasks, how a task is written and frozen, score history. **Proposed:** the well's page is `mimir`'s own README, which gains a short "Mímir's well" section; `standards/README.md` links to it |
| outside the tree | `huldra`: hidden suites, private, reached only through the operator's `factory.yaml` |
| each run's ledger | the scores, which flow up into Urd |

- **Why unlisted:** a stage 2 run improves the factory from benchmark results (v0 spec §15.4). If `mimir` were a
  node, a run could change the benchmark it is measured by.
- **What the pin gives:** L0's pin of `mimir` records which benchmark version each release was measured against.
  Spec §15.4 needs it: "A release that regresses on benchmarks MUST NOT ship."
- **When it would become an L1:** only if it grows parts of its own, such as a runner and a public results site.
  Even then, the tasks stay out of the factory's reach.

### 7.3 Hvergelmir: what gnaws at the roots

| Place | What |
| --- | --- |
| `standards/hvergelmir/` (central) | what a guardrail is; `baseline.yaml` (§9.2); the threat model; a tool that maps and checks every `guardrails.yaml` |
| every node | its `guardrails.yaml` (§10) |
| every run | the stop `guardrail-change` |

## 8. Docs and standards

**Decided:** one line divides them. **If it binds every node below and can be checked, it is a standard.
Otherwise it is a doc.**

| | `docs/` | `standards/` |
| --- | --- | --- |
| Reach | the node it sits in | every node below |
| What it does | explains, records, directs | binds, and is checked |
| How it is written | prose for people, which agents read too | rules (MUST, SHOULD), each with its check where one is possible |
| How it changes | ordinary review | a guarded change (§9.4) |

The split is not by audience. Agents read design docs to build, and people read standards to understand. The docs
standard already makes `AGENTS.md` "a map into `docs/`, never a manual": agents read the same docs people do.

### 8.1 What stays a doc

`1-company/` or `1-product/`, `2-engineering/`, `3-using/`, `5-research/`, `6-journal/` and `7-branding/`. Each
explains, records or directs one company or one product. A spec binds too, but only its own product, so it
stays in `docs/`.

### 8.2 What moves to `standards/`

**Decided:** `standards/` is the one home for every standard. The founder chose it over a `standards/` that holds
only the wells.

- `docs/4-ways-of-working/docs-standard.md` → `standards/docs.md`.
- `docs/4-ways-of-working/writing-styles.md` → `standards/writing.md`.
- **Proposed:** each old path keeps a one-line pointer to the new one, with front matter `status: superseded`.
  Eleven files in `ouroboric`, eleven in `yggdrasil` and one in `asgard` link to `docs-standard.md` today, some
  as GitHub URLs. The pointer stays until no link in the organisation names the old path, then goes.

### 8.3 What stays in `4-ways-of-working/`

The processes that explain how to do something: the diagrams how-to, contributing. Spec-driven development mixes
both: its rules (the approval points, the tiers) belong in a standard, its explanation is a doc. **Left open:**
the split is its own change.

### 8.4 Instructions for agents only

They belong in neither folder. They already live with the agents: skills in `havamal`, prompts in `voluspa`, and
each repo's `AGENTS.md`.

### 8.5 How humans and agents see it

**Decided:** document this so both humans and agents can see it.

- `standards/README.md` at each level states the line of §8, the rule of §9, and what this level adds.
- **Proposed:** every repo's `AGENTS.md` names the chain of standards that applies to it, as links, so an agent
  always knows which rules hold where it works. A check (§9.5) refuses an `AGENTS.md` whose chain is wrong.

## 9. Standards across levels

**Decided:** every umbrella may have a `standards/` folder. A lower standard may add or tighten, never loosen. A
loosening exists only as an exception, recorded at the level that owns the rule and approved by its owner.

- **Where:** in umbrellas only. Today in `ouroboric/standards/` and `products/yggdrasil/standards/`. A leaf has
  none: its own rules belong in its `AGENTS.md`, `docs/architecture.md` and `guardrails.yaml`.
- **What a node obeys:** every standard on its path from the root, merged from the top down. `odin` obeys
  Ouroboric's standards and Yggdrasil's together.
- **Why Yggdrasil needs its own:** some rules hold for all of Yggdrasil and nothing else Ouroboric makes:
  "interfaces live only in gungnir", what every realm must do (B-319), and the realm-readiness rules (RR-01 and
  on). Ginnungagap follows Yggdrasil's realm standard when it creates a realm.

**The tradeoff,** as weighed in the session:

| Option | Flexibility | Standardization |
| --- | --- | --- |
| one `standards/` per company, at L0 | none: product rules clutter the company's or get copied into every leaf | strong |
| **one per umbrella, lower levels add or tighten** | products add their own rules | the company's rules always hold |
| one per umbrella, lower levels override | full | a standard stops meaning anything |

Four layers enforce it, from fully mechanical to human. No tool proves that a prose rule was not loosened; the aim
is to make every loosening impossible or visible at a point where a person must approve it. **Proposed,** played
back: §9.1 to §9.5.

### 9.1 Rules have stable IDs

```markdown
<!-- products/yggdrasil/standards/realms.md -->
## YG-RE-01 (MUST) A check names its result after the check the pack names
Tightens: none

<!-- products/yggdrasil/standards/hvergelmir/README.md -->
## YG-HV-01 (MUST) Every realm guards devcontainer/checks/**
Tightens: OU-HV-02 (every repo guards its CI)
```

`check-standards` reads the chain from the root to a node and refuses:

- an ID used twice along the chain;
- a `Tightens:` naming an ID that does not exist above;
- a heading that looks like a rule and does not parse.

**Proposed (after the builder check):** `check-standards` parses only `standards/**/*.md`, and only headings of the
form `## <ID> (MUST|SHOULD|MAY) <title>`, each with an optional `Tightens:` line under it. A level can't remove a
rule above it, since it can't edit the files above it. Removing or weakening a level's own rule is a change to a
standard, and §9.4 stops it. Existing IDs keep their names (RR-13 stays RR-13): the RR rules move from the
Ginnungagap design into Yggdrasil's `standards/` in step 1 of §13, and the design keeps a pointer. The readiness
checklist's RB rules stay in Asgard's template until Asgard's move. Whether a prose rule truly tightens is left to
review (§9.4).

### 9.2 Rules that can be data are data, merged one way

```yaml
# ouroboric/standards/hvergelmir/baseline.yaml
guarded: [.github/workflows/**, guardrails.yaml, standards/**]

# products/yggdrasil/standards/hvergelmir/baseline.yaml
guarded: [.github/workflows/**, guardrails.yaml, standards/**, devcontainer/checks/**]
images: { min_age_days: 14 }   # RR-13
```

The merge refuses any lower level that loosens: a list must hold every entry of the list above it; a limit may
only be stricter; a MUST can't become a SHOULD. This layer is fully mechanical.

**Proposed (after the builder check):** list entries compare as exact strings, so a narrower glob counts as a
missing entry and is refused: strict and simple. Globs match paths relative to each repo's root, so L0's
`.github/workflows/**` applies in every repo, and `standards/**` matches only where a `standards/` folder exists.

### 9.3 Exceptions are records, with an owner and an end

An exception is a decision of the council, so it lives in Urd, at the level that owns the rule. RR-13 is a
Yggdrasil rule, so its exception lives in Yggdrasil's standards:

```yaml
# products/yggdrasil/standards/urd/exceptions.yaml
- id: EX-2026-001
  rule: RR-13
  scope: [helheim-go, odin, gleipnir]
  what: golang:1.26.12-bookworm, 3 days old
  why: GO-2026-7052 fails every API task's deps check
  approved_by: founder
  date: 2026-12-11
  expires: 2026-12-22          # the image is 14 days old by then
```

A check that finds a deviation passes only when an unexpired exception covers that repo and that rule. An
exception at a lower level can't excuse a rule from a higher one.

### 9.4 A change to a standard stops for a person

- **In a factory run:** `standards/**` is in every level's baseline, so a run that touches a standard stops at
  `guardrail-change` (§10). Hvergelmir guards the standards themselves.
- **On GitHub:** every pull request already needs the founder's approval. The pull request template gains one
  question for a change under `standards/`: "Does this loosen any rule above?" The reviewer is shown the chain.

### 9.5 Where the checks run

> **Note (2026-12-31):** the chain now comes from each repo's `.ygg/guardrails/hierarchy.yaml`, not from the
> "Standards" list of its `AGENTS.md`. Gungnir's hook `check-layers` checks it, in place of `check-standards`
> ([the layers design](https://github.com/ouroboric-dev/yggdrasil/blob/main/docs/1-product/design/2026-12-23-layers-design.md)).

- **In every repo's CI:** one `check-standards` script in `ouroboric/scripts`, with its test, runs in the `lint`
  job of the base CI (`scripts/templates/ci/`). It reads the chain above the repo.
- **In factory runs:** the same checks join the check ladder, beside the docs rung that already runs the docs
  standard.
- **How a repo finds its chain (Proposed, after the builder check):** from the chain its `AGENTS.md` declares
  (§8.5), as links to the umbrellas above. A leaf's CI clones only the leaf, so `check-standards` fetches the
  standards of those umbrellas. Each umbrella's CI also checks every child it lists, at the child's pinned commit.
  It ignores submodules inside `standards/`, such as `standards/mimir`: a submodule is not a rule file.
- **When a new rule starts to bind.** **Decided:** at once. Every repo's CI checks against the current standards
  of the umbrellas above it, so a new rule fails every repo that breaks it. The umbrella's CI checks all its
  repos before the rule merges, so the change that adds a rule brings the fixes or the recorded exceptions with
  it: its author carries the cost, not unrelated work. The founder turned down a pin per repo that each repo moves
  when ready: the lag it allows is a quiet loosening, and it needs pin machinery in every repo.

## 10. Guardrails

**Decided:** each repo names its guarded paths in a list file. **Proposed:** the file is `guardrails.yaml` at the
repo's root, beside `umbrella.yaml` and `library.yaml`, and `gungnir` holds its schema, as it does for the other
files.

```yaml
# products/yggdrasil/engine/odin/guardrails.yaml
version: 1
guarded:
  - path: internal/engine/gates.go
    why: the approval points and their modes
  - path: internal/engine/land.go
    why: what may land, and the hard stops
  - path: internal/{gate,ledger,lock,shrink,testguard}/**
    why: the gate store, the ledger, locks, the shrink guard, the test guard
  - path: .github/workflows/**
    why: the required checks
suite:                               # optional: the security suite, which must not shrink (spec §15.4)
  - path: internal/engine/*_test.go  # illustrative: the real suite is named in stage 1's spec
    tests: ^Test.*(HardStop|Policy|Secret|Guard)
```

How Odin uses it (**Proposed,** played back; stage 1's design specifies the engine):

1. **When:** before a task's work lands, Odin compares every changed path with the list: added, changed,
   deleted, and both sides of a rename.
2. **Which version:** the list as it stood at the task's starting commit, never the task's own. A task can't take
   a path off the list and get through in the same change.
3. **The stop:** a match stops at `guardrail-change`, a hard approval point that no mode passes alone. It names
   each path with its `why`: "T003 changed `internal/engine/land.go` (what may land, and the hard stops)".
4. **The list guards itself:** `guardrails.yaml` is always guarded, without being written in it. Removing or
   emptying it stops too.
5. **The baseline:** the merged `baseline.yaml` of the chain (§9.2) adds its paths to every repo below. A repo's
   own `guardrails.yaml` adds its entries to the merged baseline; it can't remove one.
6. **No file:** a repo with no file, and no baseline above it, guards nothing. A product that needs no guardrails,
   such as the photographer's, needs no file.
7. **A submodule path** such as `products/yggdrasil` matches a move of that submodule's pointer. The schema needs
   no separate kind of entry: Odin knows which paths are submodules.
8. **The security suite:** Odin counts the tests that `suite:` names. A change that lowers the count stops at
   `guardrail-change`, as spec §15.4 requires. The shrink guard's comparison is reused.

**Decided:** every `graph.yaml` in `voluspa` is guarded whole. The founder's principle: graphs are modular and
cheap to make, so a change proposal adds a new graph instead of changing an existing one, which keeps the old
one working. A guarded `graph.yaml` then stops only when someone truly changes a graph in use.

**Proposed:** the first lists, to be confirmed in stage 1's spec:

| Repo | Guarded |
| --- | --- |
| `ouroboric` | `standards/**`, `products/yggdrasil` (the release) |
| `yggdrasil` | `umbrella.yaml`, `.gitmodules`, `go.work`, `standards/**` |
| `gungnir` | `gate.go`, `sandbox*.go`, `schema/**` |
| `odin` | the gates, landing, ledger, locks and guards (above) |
| `gleipnir` | `sandbox/**`, `checks/**`, `scan/**` |
| `voluspa` | `**/graph.yaml` |
| each realm | `devcontainer/checks/**`, `devcontainer/Containerfile` |
| `jormungandr`, `havamal` | the baseline only |

## 11. Alternatives the session turned down

- **A private L0** (the v0 spec's assumption). The founder chose transparency and moved the hidden suites out.
- **A new public instance repo beside `ouroboric`.** It keeps company docs apart from the factory's wiring, but it
  is a second umbrella almost the same as the company's, and Asgard's template would teach a different shape.
- **Mimir as an L1, or as a leaf of `yggdrasil`.** Either puts the benchmark within the factory's reach.
- **The names `wells/`, `roots/` and `knowledge/`** for the standards folder. `yggdrasil` is the tree, it does not
  live among roots; guardrails are rules, not knowledge.
- **Guarding all of the engine.** Every change the factory makes to itself would stop, and the stop would mean
  nothing.
- **Leaving graphs unguarded.** The release stop catches a graph change, but bundled with everything else.

## 12. Changes to other documents

| Document | Change |
| --- | --- |
| Yggdrasil v0 spec §1, §3.1 | an L0 may be public; the L0 layout is `standards/` and `products/<name>/`; an unlisted submodule is not a node; `yggdrasil`'s leaves are grouped |
| Yggdrasil v0 spec §11 | hidden suites live in a private repo that the operator's config points to, never in a public repo |
| Yggdrasil v0 spec §15.4 | `ouroboric` is the L0 of stage 1; moving its pin of `yggdrasil` is a release; `guardrail-change` reads `guardrails.yaml` |
| the docs standard | moves to `standards/docs.md`; company umbrellas gain `standards/`; product umbrellas may too; its table drops "`4-ways-of-working/` (the standards)"; company umbrellas gain `1-company/design/`, where this document is |
| `docs/1-company/repos.md` | the tree of §6; Mimir as an unlisted submodule |
| the company map, `ouroboric-map.d2` | Mimir moves from inside Yggdrasil to beside it, with Urd and Hvergelmir |
| Asgard's company template | the Yggdrasil add-on ships `standards/` with the three wells as skeletons, and `guardrails.yaml` |
| `yggdrasil/AGENTS.md`, every leaf's `AGENTS.md` | the chain of standards (§8.5) |
| `ouroboric/AGENTS.md` | `standards/`, and `check-standards` in the scripts table |

## 13. Order of work

1. **The standard, in words:** `standards/` in `ouroboric` with its README, the three wells' READMEs, the moves of
   §8.2, and the edits of §12. No code. **Proposed:** `yggdrasil` gets its `standards/` in the same step: the RR
   rules moved from the Ginnungagap design, and the realm convention of B-319 written as `YG-RE-01`. Step 2 needs
   them: the RR-13 exception must name a registered rule.
2. **`check-standards`:** rule IDs, the one-way merge, exceptions, and the `AGENTS.md` chain, with its test, in
   the base CI. The RR-13 exception becomes `EX-2026-001`.
3. **`yggdrasil`'s grouped folders.** Every path that names `yggdrasil/odin` and the like changes: `go.work`, the
   scripts in `ouroboric/scripts`, the `libraries:` lines of factory configs, doc links, odin's CI that checks out
   `voluspa` beside it (B-240), and one test in `odin` that reads `../voluspa` (the content smoke's guard). No leaf
   has a `replace` line in its `go.mod`. The builder compiles the full list first. **Proposed:** one coordinated
   move in a window agreed with the other working session, because its checkouts and scripts use these paths. The
   founder's own configs (`~/ygg-it`) get the commands to run, or are updated with the founder's leave.
4. **`umbrella.yaml` for `ouroboric` and `yggdrasil`,** and `guardrails.yaml` with its `gungnir` schema in each
   repo of §10.
5. **Mimir's submodule** at `standards/mimir`, whenever convenient.
6. **Asgard's move** into `yggdrasil/realms/`, whenever convenient. `products/asgard` then leaves `ouroboric`.
7. **Asgard's company template** ships `standards/` with the three wells as skeletons, and a `guardrails.yaml`.
   **Proposed:** after steps 1 and 2, so the template copies a settled standard; with its own test in `asgard`.

Stage 1 needs steps 3 and 4. Steps 5 and 6 wait on nothing and block nothing.

## 14. Left open

- **Which realm builds the libraries** (`voluspa`, `havamal`). Stage 1 needs only `odin`'s realm.
- **Whether Urd and Hvergelmir become repos** of their own, as Mímir is, if they grow.
- **The split of spec-driven development** into a standard and a doc (§8.3).
- **The exact rule ID scheme** beyond the shape of §9.1, settled in the spec.

## 15. Left to the builder

- The layout inside each well's folder beyond its README.
- The language of `check-standards` and of the guardrail map tool, within the scripts rule (a tested script in
  `ouroboric/scripts`).
- The wording of the pull request template's question.

## 16. Success criteria

- A person or an agent can answer "which rules bind this repo, and where are they?" from the repo's `AGENTS.md`
  alone.
- `check-standards` refuses a lower standard that loosens a rule above it, and an expired exception.
- The RR-13 exception of 2026-12-11 is a record in Yggdrasil's `standards/urd/exceptions.yaml`, and it stops
  covering the image on 2026-12-22.
- A change to a guarded path stops at `guardrail-change` (in stage 1, when Odin enforces it).
- Asgard's company template produces an L0 with the same shape as `ouroboric`.
