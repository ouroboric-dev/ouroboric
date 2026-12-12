---
title: "One way in: people, agents and the factory use software the same way"
status: proposed
date: 2026-12-12
related: [../charter.md, ../../../standards/README.md, 2026-12-11-tree-and-standards-design.md, "https://github.com/ouroboric-dev/yggdrasil/blob/main/docs/2-engineering/backlog.md", "https://github.com/ouroboric-dev/mimir#readme"]
style: direction
---

# One way in: people, agents and the factory use software the same way

| | |
| --- | --- |
| **Author** | the founder, with Claude Code (Opus 5.5), from a brainstorming session held 2026-12-12 |
| **Within** | the company level: a charter principle and the `OU` standards that derive from it |
| **Engineering specs** | none here: each piece of §10 gets its own change proposal in the repo it changes |
| **Process** | tier 3, [spec-driven development](../../4-ways-of-working/spec-driven-development.md) |

Each choice below is marked. **Decided** is the founder's, said in the session. **Proposed** is the author's call,
with its reason. A proposal marked "played back" was described to the founder in the session, who did not object;
it still stands for review with this document.

## 1. Summary

- **A new principle in the charter, the eighth: One way in.** People, agents and the factory build, run, test and
  use software through the same entry points, in the same environment. A tool may wrap them, never replace them.
- **It covers everything Ouroboric runs:** the products the factory builds and Ouroboric's own repos.
- **Standards make it concrete.** A new company standard, `standards/one-way-in.md`, holds rules `OU-WI-01` and
  on: one set of `make` targets in every repo, one `compose.yaml` for software that runs, service versions pinned
  in one place, and the factory starting software only through those.
- **`make check` runs every check the factory judges a repo by**, so a person, an agent and the factory get the
  same verdict from the same command.
- **The grader moves to compose.** It starts the product's own `compose.yaml` on a network with no route out, and
  the suite runs as a client container on that network. The operator chooses how far it trusts the product:
  `strict` checks the file against an allowlist, `loose` runs it on an engine inside the sandbox. The product's
  `start.sh` retires without a compatibility path; the last version is tagged, with steps to bring it back.
- **One compose program everywhere:** Docker Compose v2, pinned, working against Docker and Podman machines alike.
- **The checks' wiring is guarded.** Agents may edit a product's `Makefile` and `compose.yaml`; `.ouroboric/` stops
  for a person, and the factory runs the checks from it directly.
- **Six pieces of work, in order:** these standards; the product's starter files; portable checks; the sandbox on
  the product's compose; the grader on compose; Ouroboric's own repos. Each gets its own change proposal.

## 2. Why

The founder graded the client gallery rebuild (run 20261209-014714-8f75c8, 2026-12-10). The factory's checks had
passed it 27 times. In the browser, every API call answered 404 (B-193): the web server stripped `/api`, and the
acceptance run never noticed, because every end-to-end spec that touched the API stubbed it. The factory tested one
thing and a person used another.

Making the product run on a workstation, 2026-12-12, found the same kind of gap three more times:

1. **The product's only start path was built for the grader.** `start.sh` exists to start a product inside one
   container with no network (B-078, B-140, B-158). Nothing in the brief, the spec or the gates asks whether a
   person can clone the product and run it, so nothing produced a way to.
2. **On a fresh clone, `start.sh` fails.** It installs nothing, and the leaves' `init.sh` must run first. The
   factory never meets this, because its sandbox images carry the packages.
3. **Service versions live in three places that disagree.** The runtime realm `niflheim-local` pins Postgres 18.4
   and SeaweedFS 4.45: the factory built and tested against these. A workstation running `start.sh` uses whatever
   its package manager installed (Postgres 17.11 and SeaweedFS 4.57 on the machine of that session). A first
   `compose.yaml` written by hand copied the workstation's.

The factory already uses the industry's tools, but only for itself. For every sandbox, Gleipnir generates a
`compose.yaml` and a `devcontainer.json` from the runtime realm's services, and throws them away when the sandbox
ends. Each realm's template already gives the product a `release.sh`. Adding `compose.yaml` and a `Makefile` to the
product by hand took about 100 lines, because the hard parts existed.

The founder's words: "the factory, agents and humans should always interact with software in the same manner. This
is a principle to be defined and standards would derive from it, as a principle is more abstract and a standard is
a concrete implementation and interpretation of a principle."

## 3. Goals, non-goals and anti-goals

**Goals:**

1. A charter principle that states the idea once, at the top. **Decided.**
2. Standards that derive from it, each a checkable rule. **Decided.**
3. A fresh clone of any Ouroboric repo, or of any product the factory builds, runs and checks itself with `make`
   and a compose engine, and nothing else installed.
4. The factory's sandbox, checks and grader start software through the same files and commands a person uses.
   **Decided** for the grader; the rest follows from goal 1.
5. A person who runs `make check` sees the verdict the factory would give. **Decided.**

**Non-goals:**

- Deployment to production, Kubernetes or any hosting. This design is about building, running and checking.
- A tool of Ouroboric's own that people must install. Make and compose are the entry points (§9.1).
- Changing what the checks check. Only where they run and how they are called changes.

**Anti-goals** (failures even if every check passes):

- A factory-only path again: any gate that passes a product whose own `make up` or `make check` fails.
- A principle no check can catch. A rule without a check stays a doc (the standards README's own line).
- Humans paying for the factory's isolation: the overlays of §7.3 never become part of what a person must run.

## 4. What exists today

| Piece | Today | Where |
| --- | --- | --- |
| Principles | seven, in the charter | `docs/1-company/charter.md` |
| Standards | numbered rules per level, guarded, with exceptions in Urd | `standards/`, each level's `standards/` |
| A product's start | `start.sh`, from the runtime realm; processes in one container | `niflheim-local` `templates/product/start.sh` |
| Service versions | the runtime realm's `services`; kept equal in three repos by a script | `niflheim-local/pack.yaml`; `scripts/check-repos.sh --check services` |
| Sandbox | a compose file and a dev container per leaf, generated, thrown away | Gleipnir `sandbox/config.go` |
| The factory's checks | baked into each realm's sandbox image as `/opt/ygg/checks/*.sh` | each realm's `devcontainer/`, its `pack.yaml` `checks` |
| A product's own CI | a subset: lint, types, unit tests, build | each leaf's `.github/workflows/ci.yml` |
| Leaf dev containers | one pinned image, nothing else | each leaf's `.devcontainer/devcontainer.json` |
| Grader | one container from the task's environment image, `/app` copied in, the suite's `test.sh` starts `/app/start.sh`, no network | Gleipnir `sandbox/grade.go`; tasks in `mimir` (Harbor's format) |
| A precedent | the runtime smoke: the product on an internal network, checked from a second container | `scripts/ygg-smoke-runtime.sh` |

## 5. The principle

**Decided** (the idea and its reach); the wording is **proposed**, played back:

> **One way in.** People, agents and the factory build, run, test and use software through the same entry points,
> in the same environment. A tool may wrap them, never replace them.

The charter gets it as its eighth principle, in an amendment marked "**Amended on**" with the date of the merge, as
earlier amendments are. Its reach is
every node of the tree, as every principle's is: Ouroboric's own repos, Yggdrasil's, and every product a factory
builds. **Decided.**

What "the same way" means, **proposed**, played back:

1. **The same commands.** One set of target names in every repo. CI, the factory's agents, the grader and a person
   all go through them, never around them.
2. **The same environment.** Where software needs services, one `compose.yaml` defines them, with each version
   pinned in one place. The factory starts that file.
3. **The factory may add, never swap.** It wraps the same setup with isolation: no network, a firewall, read-only
   folders, a client container for the tests. It never starts a setup of its own in place of the product's.

## 6. The standards

A new file, `standards/one-way-in.md`, at the company level, so every node below obeys it. Its area code is `WI`.
**Proposed**: the area codes so far name the subject (`DO` docs, `UR` Urd, `HV` Hvergelmir); `WI` is "way in".

The rules below are **proposed**. Each says what checks it; where the check does not exist yet, §10 names the piece
that builds it.

### OU-WI-01 (MUST) Every repo has a Makefile at its root with the shared targets

Tightens: none

The shared targets are `help`, `check`, `test` and `lint`. `make` with no target runs `help`. A target with nothing
to do in a repo says so and exits 0. A repo may add targets. Check: a script runs `make help` and `make -n` on each
shared target in every repo (piece 1 adds it to `check-repos.sh`).

### OU-WI-02 (MUST) Software that runs has one compose.yaml at its root, and the targets up, down, logs and ps

Tightens: none

Software that runs is a server, an app or a product with services. For a product, the root is its umbrella. `make
up` builds and starts it, `make down` stops it and keeps its data, `make logs` and `make ps` show it. A library with
nothing to run has no `compose.yaml`. Check: the same script; a repo whose `umbrella.yaml` or `pack.yaml` declares
something to run must have both.

The compose program is Docker Compose v2, at a version Ouroboric pins, everywhere: on a workstation, in CI and in
the factory. A `compose.yaml` uses only what works with that program against both a Docker engine and a Podman
machine's engine. **Decided** (the program, and that Podman machines keep working). Gleipnir drops
`podman-compose`. Check: piece 2's smoke starts the starter files on both engines.

### OU-WI-03 (MUST) CI calls the shared targets, and nothing else that checks

Tightens: none

A CI job may set up (check out, cache, log in) and then runs `make <target>`. It never runs a check by its own
command. Check: a script reads each workflow and refuses a check step that is not a `make` call (piece 1).

### OU-WI-04 (MUST) A fresh clone needs only make, git and a compose engine

Tightens: none

`make up` and `make check` work on a fresh clone with nothing else installed. The shared targets run in the pinned
images of the repo, never on the host's own toolchain. A repo may offer host targets for speed, under other names;
CI and the factory never use them. Check: a CI job on a fresh runner runs `make check` (and `make up` with a smoke
where OU-WI-02 applies). **Proposed**: the session found that a host-run `make test` hides the very gap this
principle closes; the host targets stay as a convenience that no gate trusts.

### OU-WI-05 (MUST) Every image is pinned by digest, and each service version has one home

Tightens: none

Every image a `compose.yaml` or a container file names carries its digest. For a product, a service's image is the
runtime realm's, digest and all; a product that needs another version records an exception (OU-UR-01). Check: in
Ouroboric's repos, `check-repos.sh --check services` grows to read every `compose.yaml` against the runtime realm's
pack. A product outside Ouroboric's organisation checks itself: the tree standard's `check-standards`, which every
repo already runs in its lint, gets this rule, and Odin runs the same check at a pointer move. **Proposed** (builder
check): `check-repos.sh` sees only Ouroboric's organisation, and a company's products live elsewhere.

### OU-WI-06 (MUST) make check runs every check the factory judges the repo by

Tightens: none

For a product leaf, that is every check its realm's `pack.yaml` lists for the leaf, from the realm's checks image,
pinned by digest. In a company's repo the wiring lives in `.ouroboric/compose.checks.yaml`, because a company's repos
name Ouroboric's tools only under `.ouroboric/`. For a product's umbrella, `make check` runs each leaf's checks and
then the acceptance run: the product started by `make up`, and the acceptance specs with the contract probe in a
client container on its network. Check: a realm test compares the checks the pack lists with the ones `make check`
runs (piece 3).

**Proposed** (builder check), what each needs and what "the same verdict" means:

- **A leaf checks itself.** A leaf is its own repo and has no root `compose.yaml` (OU-WI-02 puts it at the
  umbrella). The services its checks need (the database and the store for `integration` and `authz`) are in its
  `.ouroboric/compose.checks.yaml`, at the runtime realm's pins, which OU-WI-05 keeps equal. A fresh clone of the
  leaf alone passes `make check`.
- **A check's context is an input, never a guess.** Some checks depend on more than the commit: the test-first and
  protected-path rungs on a base commit, the contract rung on the contract Odin gives it, the screen rungs on the
  task's screens. Each takes these as explicit inputs (`BASE=`, a contract file, a screens file), with a default
  outside a run: `BASE` is the pull request's base in CI and `main` locally; a rung whose input is missing says so
  and passes with a note, never silently. The factory passes its inputs the same way a person can.
- **So the rule reads:** for the same commit and the same inputs, `make check` and the factory's ladder give the
  same verdict. The test of piece 3 compares them that way.

### OU-WI-07 (MUST) The factory starts software only through its compose.yaml and its shared targets

Tightens: none

The sandbox, the checks and the grader start the repo's own `compose.yaml` and call its shared targets. They may
add override files that isolate (networks, firewall, mounts, limits, a client container). An override never
replaces a service's image, command or environment. Check: Gleipnir's tests refuse an override that changes those
(pieces 4 and 5).

One exception, **decided**: the factory does not trust a file its own agents may edit to judge their work. The
product's `Makefile` and `compose.yaml` are product code, and a task may change them (a new setting the API needs,
a new service). The checks' wiring is not: `.ouroboric/**` joins the Hvergelmir baseline, so a change to it stops at
`guardrail-change`, and the factory runs the checks from `.ouroboric/compose.checks.yaml` directly, not through
`make check`. The same file is what `make check` calls, and a standards check verifies that it does. A person and
the factory still run one definition of the checks; only the factory skips the layer an agent could bend.

### OU-WI-08 (MUST) Local secrets are made, never committed

Tightens: none

A key the local run needs (such as the store's key pair) is generated by `make up` into a git-ignored file. The
repo commits an example with placeholder values. Check: the secret scan, and a check that `.env` is ignored.

### OU-WI-09 (SHOULD) A dev container at the root uses the same compose.yaml

Tightens: none

An editor that opens the repo gets the same services: `.devcontainer/devcontainer.json` names the root
`compose.yaml` and a work service. Check: the standards script reports a missing one as a warning.

## 7. The grader on compose

**Decided**: the grader moves to compose. The rest of this section is **proposed**.

### 7.1 What changes for a task

Today a task in `mimir` (Harbor's format) carries an environment image, and its suite's `test.sh` starts
`/app/start.sh` inside that image. After the change:

- **The product brings its environment.** The graded `/app` is the product's umbrella, with its `compose.yaml` and
  its images' sources. The task no longer builds Postgres or SeaweedFS into an image.
- **The task brings only the client.** Its environment image is the suite's: the browser and the test runner.
- **The suite never starts the product.** The grader starts the product's `compose.yaml` (compose `up --wait`,
  what `make up` wraps; §7.5 says why not `make` itself) and gives the suite the product's address,
  `BASE_URL=http://web:3000` on the grading network. The score line,
  `ygg-results/v1 <key> <report>`, stays as it is.
- **Open, for the founder:** whether Harbor's task format can hold a compose environment as it stands, or whether
  Ouroboric's tasks leave Harbor's format here. This must be read in Harbor's own documentation before piece 5's
  proposal (§11).

### 7.2 Building, then grading

Building the images needs the network (packages, base images). Grading must not have it. So the grader works in
two stages:

1. **Build**, with the network: `compose build` and `compose pull` for the product and the suite's image. This
   settles B-118 (how a leaf's dependencies reach the grader): inside the images.
2. **Grade**, without: a compose network marked internal (an address, no route out), the product's services on it,
   the suite's container on it. Fresh volumes for every grade. The score key reaches only the suite's container.

The runtime smoke (`scripts/ygg-smoke-runtime.sh`) already proves the second stage's shape: the product on an
internal network, checked from a second container, with a no-route control.

### 7.3 The overlay

Gleipnir adds one override file of its own, never committed to the product: the internal network, the suite's
container, resource limits, the grader's label (`LabelGrader`) and the mounts for the suite and its logs. OU-WI-07
forbids it to touch the product's services beyond that.

### 7.4 What retires, and how to bring it back

**Decided**: backwards compatibility breaks. The grader grades only on compose; it keeps no `start.sh` path, and
grades from before the change are not compared with grades after it.

- `niflheim-local`'s `templates/product/start.sh`, and the pack's `product.start`. The runtime realm instead
  provides the product's `compose.yaml` template and its services' pins.
- Gleipnir's single-container grade (`sandbox/grade.go` as it is).
- Mimir's task versions whose environment bakes the services (`client-gallery-lite` 4.x, `smoke-notes`). New task
  versions replace them, with new briefs: the frozen brief of `client-gallery-lite` 4.1.0 requires `/app/start.sh`
  (its `instruction.md` §6), so its hash and version change.
- The hidden suites' start of `/app/start.sh`. **The hidden suites are the founder's to change**; this design and
  the agents that build it never read them. Mimir's public sample suites change in the same piece, as the model.
- B-140 option A and B-158's root `start.sh` are superseded; piece 5 records that in Urd.

**To bring the `start.sh` path back**, for instance to grade an old run again:

1. Before removing anything, piece 5 tags the last commit that holds the old path in each repo: `niflheim-local`,
   `gleipnir`, `mimir` and the hidden suites' repo, with the tag `grade-start-sh-final`. For reference, on
   2026-12-13 they were `niflheim-local` 403786790001 (`start.sh` last changed in 8f21bf0), `gleipnir` 0910fe8393fa
   (`grade.go` last changed in 6b6f83e) and `mimir` 9450d4f0566f (`client-gallery-lite` 4.1.0, last changed in
   e44d1d1).
2. To recreate the product start script, run this in the product's umbrella, then make it executable. It needs
   bash 5.1 and Postgres, SeaweedFS, Go and Node on the PATH, as its header says, and each leaf's `init.sh` run
   first.

   ```sh
   git -C path/to/niflheim-local show grade-start-sh-final:templates/product/start.sh > start.sh
   chmod +x start.sh
   ```

3. To grade an old run: build `ygg` with `scripts/ygg-build.sh` from an umbrella whose `gleipnir` and
   `niflheim-local` are checked out at that tag, and point it at the suite store at its tag. The run's own pins
   name everything else.
4. Piece 5 writes these steps into Yggdrasil's operations runbooks, with the tags' real commits, and tests step 2.

### 7.5 How far the grader trusts the product

A product's `compose.yaml` can ask the engine for a privileged container, the host's network or a host folder. The
engine that runs the file obeys it. The protection of a sandbox holds only if the file runs against an engine
inside the sandbox, never against the operator's own engine, which sits next to the hidden suites and the keys.

**Decided**: the operator chooses, in `factory.yaml`, between two modes. The modes' meaning is **proposed**.

- **`strict`** (the default, as the charter's "safe by default" asks): the grader runs the file against the
  operator's engine, after checking it against an allowlist. Refused: `privileged`, host networking, host bind
  mounts, devices, added capabilities, and host namespaces. A refused file scores 0, and the grade says why. The
  grader never runs the product's `Makefile`: it would run on the operator's host.
- **`loose`**: the grader starts an engine inside its sandbox (a container or a machine of its own) and runs the
  file there, unchecked: whatever the product asks for stays inside. This mode needs that nested engine, which
  piece 5 builds; until it exists, only `strict` is offered.

The sandbox of piece 4 takes the same two modes.

## 8. The factory's checks, portable

**Decided**: `make check` runs the factory's full set. **Proposed**, how:

- Each realm publishes its checks as an image, pinned by digest: today's `/opt/ygg/checks/*.sh` and their tools, the
  same files the sandbox image holds now. The sandbox image and the checks image are built from one source, so they
  cannot differ.
- **Where the images live** (**proposed**, builder check): GitHub's container registry under `ouroboric-dev`,
  public, as the charter's "open source by default" asks. Each realm's own CI builds and pushes them on a release;
  the founder sets up the registry and the push credential once. The factory pulls the published image by digest
  too, instead of building its own: an image built locally under a content tag would never have the product's
  digest, and the verdicts could differ.
- **Which pin wins:** the product's. The digest in a product's `.ouroboric/compose.checks.yaml` is what judges that
  product's commits, in the factory as on a workstation. A newer realm release reaches a product as a dependency
  bump, through the factory's bump flow and its approval, like any other pin.
- **Tests that drive a container engine** (Gleipnir's integration tests, the `scripts/ygg-smoke-*` scripts) cannot
  run inside a pinned image without the host's engine socket, which this design will not hand to a container. They
  stay out of `make check` and get a shared target of their own, `make engine-check`, run on a host with an engine
  and in the CI jobs that have one. **Proposed** (builder check).
- A product's `.ouroboric/compose.checks.yaml` names that image and mounts the repo read-only (a check that needs to
  write gets a scratch folder). `make check` runs the product's own checks, then these.
- Checks that need a base commit (the test-first rung, the protected paths) read it from git, as they do now.
- Checks that the factory runs on things other than a leaf's commit (the design stage's render, the merge gate's
  fidelity) stay the factory's; the rule covers what judges a commit of the repo.

## 9. Alternatives turned down

### 9.1 How the files come to be

| Way | Turned down because |
| --- | --- |
| **Generated and guarded:** odin writes `compose.yaml` and the `Makefile` at every change, from the realm packs, as it writes `REPOS.md` | people cannot edit them, so a developer who needs a mail catcher must change a realm; it works against the principle's "people" |
| **One Ouroboric command for everyone** (`ygg up`, `ygg check`) | not industry tooling; puts an Ouroboric tool inside a company's repos; everyone must install it |

**Decided**, the chosen way: the realm templates ship starter files, `odin init` fills them from `umbrella.yaml`,
and the product owns them afterwards. The standards catch drift.

### 9.2 Other choices

- **`just` or Task instead of make:** **proposed** make, because nearly every machine and CI image has it.
- **`podman-compose`, the factory's compose program today:** turned down by the founder for Docker Compose v2,
  which CI and most people use and which also drives a Podman machine's engine (OU-WI-02).
- **Trusting the sandbox alone, always:** turned down; the operator chooses (§7.5), because a compose file run
  against the operator's own engine is outside any sandbox.
- **A grader that keeps the `start.sh` path for old task versions:** turned down by the founder; the old path is
  tagged and documented instead (§7.4).
- **The product's checks only in `make check`, the factory's apart:** turned down by the founder, because it keeps
  the gap of §2.
- **Standards for products only, Ouroboric's repos later:** turned down by the founder; the principle and its
  standards cover both from the start.

## 10. Order of work

Each piece is a change proposal of its own, in the repo it changes, approved before it is built. **Decided** (the
order, played back as six pieces).

1. **The principle and the standards.** The charter's amendment, `standards/one-way-in.md`, and the checks
   OU-WI-01 to OU-WI-03 in `scripts/check-repos.sh`, reporting only until piece 6 makes them pass.
2. **The product's starter files.** Each code realm's template ships a container file built on its `release.sh`,
   and declares its runtime settings (`PORT`, `DATABASE_URL`, `S3_*`, …) in `pack.yaml`. The runtime realm ships
   the root `compose.yaml`, `Makefile`, `.env.example` and dev container. `odin init` fills them from
   `umbrella.yaml` and the packs, as it fills `REPOS.md` today.
3. **Portable checks** (§8). Each realm's checks image, its `.ouroboric/compose.checks.yaml`, and the test of
   OU-WI-06.
4. **The sandbox on the product's compose.** Gleipnir starts a leaf's services from the product's `compose.yaml`
   (the services the leaf needs) and adds the work container and firewall as an override. The generated per-leaf
   compose file goes.
5. **The grader and the acceptance run on compose** (§7), with mimir's tasks and sample suites, and the founder's
   hidden suites. The acceptance run (`accept-e2e.sh`) today builds and starts the API and the web app itself; it
   moves onto the product's `make up` and a client container, the same shape as the grade. **Proposed** (builder
   check): the two are one mechanism, and §5's third point forbids the acceptance run's own setup.
6. **Ouroboric's own repos adopt.** Each repo gets its `Makefile` and, where something runs, its `compose.yaml`
   (`odin`'s graph viewer is one); its CI moves to `make`; the checks of piece 1 become required.

The client gallery product, which already has a hand-made `compose.yaml` and `Makefile`, is the first product to
take piece 2's files, and the first graded by piece 5.

## 11. Left open, for the founder

1. **Harbor's format** (§7.1): keep it with a compose environment, or leave it for Ouroboric's tasks. Piece 5's
   proposal reads Harbor's documentation first and brings the answer.
2. **Host targets** (OU-WI-04): allowed under other names, as proposed, or not at all.

## 12. Left to the builder

- The names of the host targets, and of the checks image per realm.
- How `make check` reports: one line per check, as the ladder's result files do, is the obvious start.
- How the sandbox picks the services a leaf needs from the product's `compose.yaml`: compose profiles or the leaf's
  `needs` from its pack.
- The CI job of OU-WI-04 on a runner with a compose engine.

## 13. Success criteria

1. A fresh clone of the client gallery product runs with `make up` and passes `make check` with only make, git and
   a compose engine installed.
2. A product whose web server and API disagree on a path (the B-193 case) fails `make check`, the factory's checks
   and the grade, all three.
3. The grader's run of a product and a person's `make up` start the same service and base images, by digest, and
   build the product's own images from the same sources. **Proposed** (builder check): images built from sources
   do not get the same digest on two machines; handing the factory's built images to the grader is a piece of its
   own, not in this design.
4. Every Ouroboric repo passes OU-WI-01 to OU-WI-03, and its CI calls only `make`.
5. No service version differs between the runtime realm and any product without a recorded exception.
