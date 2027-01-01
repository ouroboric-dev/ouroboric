---
title: Repositories
status: accepted
date: 2026-10-21
related: [../../standards/docs.md, charter.md, design/2026-12-11-tree-and-standards-design.md]
style: reference
---

# Repositories

Every repository in the [`ouroboric-dev`](https://github.com/ouroboric-dev) organisation, what it is
and where it sits in the tree. Every public repo passes
[`scripts/check-repos.sh`](../../scripts/check-repos.sh) ([docs standard §9](../../standards/docs.md#9-repository-setup)).
This is a hand-kept list, not Yggdrasil's generated routing file `REPOS.md`.

## The tree

The shape the tree is moving to, from the [tree and standards design](design/2026-12-11-tree-and-standards-design.md#6-the-tree).
The grouped folders of `yggdrasil` exist (yggdrasil#255). Some parts do not exist yet: `nidavellir-go`, the
`standards/mimir` submodule and `asgard` as a realm.

```text
ouroboric/                                L0  company umbrella = instance umbrella, public
├─ umbrella.yaml                          root: true; one child: products/yggdrasil
├─ guardrails.yaml                  [H]   standards/**, and products/yggdrasil (the release)
├─ standards/                             every rule that binds the tree below
│  ├─ README.md                           what a standard is; the chain; what this level adds
│  ├─ urd/                          [U]   how records are kept; who approves what; exceptions.yaml
│  ├─ mimir/                        [M]   submodule, not listed in umbrella.yaml
│  ├─ hvergelmir/                   [H]   what a guardrail is; baseline.yaml; threat model; the map tool
│  ├─ docs.md                             the docs standard
│  └─ writing.md                          the writing styles
├─ docs/                                  company docs: charter, journal [U], research, branding
├─ scripts/                               operator scripts; lint runs check-layers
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
      │  ├─ voluspa/                      graphs, parts, prompts
      │  └─ havamal/                      skills
      └─ realms/
         ├─ helheim-go/                   Go backends
         ├─ midgard-react/                React frontends
         ├─ niflheim-local/               the local runtime
         ├─ nidavellir-go/                command-line and desktop tools (new)
         └─ asgard/                       kickstart (moves in)
   └─ freyja/                           the public tracker board: React UI, Worker and bridge Container

outside the tree
└─ huldra/                          [M]   hidden suites, private; the operator's factory.yaml points to it
```

`[U]`, `[M]` and `[H]` mark the places of the three wells: Urd, Mímir and Hvergelmir.

## Umbrellas

| Repository | Kind | Role |
| --- | --- | --- |
| [`ouroboric`](https://github.com/ouroboric-dev/ouroboric) | company umbrella | this repo: charter, [standards](../../standards/README.md), journal, brand; the products as submodules under [`products/`](../../products/); `mimir` as an unlisted submodule at `standards/mimir`, once it is added |
| [`yggdrasil`](https://github.com/ouroboric-dev/yggdrasil) | product umbrella | the agentic factory; its leaves are submodules (below) |
| [`asgard`](https://github.com/ouroboric-dev/asgard) | product umbrella | the kickstart realm; becomes a leaf of `yggdrasil` after Yggdrasil v0 |
| [`freyja`](https://github.com/ouroboric-dev/freyja) | product | the public tracker board: a React UI, a Cloudflare Worker and a bridge Container over the DoltHub tracker; submodule at `products/freyja` |

`yggdrasil` and `asgard` are the only repos with issues on.

## Yggdrasil's leaves

Submodules of `yggdrasil`, so they sit under `products/yggdrasil/` here.

| Repository | Role |
| --- | --- |
| [`gungnir`](https://github.com/ouroboric-dev/gungnir) | the contract: Go interface types and JSON schemas for ledger events, `graph.yaml`, `pack.yaml` and `factory.yaml` |
| [`odin`](https://github.com/ouroboric-dev/odin) | the orchestrator: the graph engine and the `ygg` CLI, with routing and the ledger as packages |
| [`gleipnir`](https://github.com/ouroboric-dev/gleipnir) | the harness: agent adapters, the devcontainer sandbox driver, policies and the check runner |
| [`jormungandr`](https://github.com/ouroboric-dev/jormungandr) | the loop: build, check and fix with attempts, backoff, budgets, feedback and escalation |
| [`havamal`](https://github.com/ouroboric-dev/havamal) | the skill library: vendored skills with `skills.lock` and licences, our own skills with their evals |
| [`voluspa`](https://github.com/ouroboric-dev/voluspa) | the graph library: one folder per graph, with its stage prompts |
| [`midgard-react`](https://github.com/ouroboric-dev/midgard-react) | the Midgard realm's React flavour: web frontends |
| [`helheim-go`](https://github.com/ouroboric-dev/helheim-go) | the Helheim realm's Go flavour: backends; holds the source of the realms' shared scripts |
| [`niflheim-local`](https://github.com/ouroboric-dev/niflheim-local) | the runtime realm: the services a product runs on, and the product start |

## Other repos

Standalone repos, not submodules of any umbrella.

| Repository | Role |
| --- | --- |
| [`.github`](https://github.com/ouroboric-dev/.github) | the organisation profile and defaults (health files, issue forms, PR template); every change is organisation-wide |
| [`mimir`](https://github.com/ouroboric-dev/mimir) | the public benchmark kit: briefs, task format, sample suites and results. Mímir's well: an unlisted submodule of `ouroboric`, never a node of any tree, so the factory can't change the benchmark it is measured by |
| [`ouroboric-packages`](https://github.com/ouroboric-dev/ouroboric-packages) | the official `ouroboric` package on PyPI, which holds the name on the registry |

## Hidden repos

`huldra` holds the hidden benchmark suite. It is private, and the pr-bot is never installed on it, so
agents can't read it.

Each operator also keeps a **private instance umbrella** (L0), outside this organisation, with pinned
factory versions, their own projects, hidden benchmarks and private notes.

## Local clones

`check-repos.sh` expects the clones side by side in one folder: `ouroboric`, `yggdrasil` (with its
leaves inside), `asgard` and `mimir`. To get the products inside this repo instead, clone it with
`--recurse-submodules`.
