---
title: One way in
status: accepted
date: 2026-12-13
related: [README.md, ../docs/1-company/charter.md, ../docs/1-company/design/2026-12-12-one-way-in-design.md]
style: spec
---

# One way in

The charter's eighth principle reads: "**One way in.** People, agents and the factory build, run, test and use
software through the same entry points, in the same environment. A tool may wrap them, never replace them."
This standard turns that principle into rules. The [design](../docs/1-company/design/2026-12-12-one-way-in-design.md)
gives the reasons. The area code is `WI`. Every repo in the tree obeys these rules, and so does every product
that a factory builds.

## OU-WI-01 (MUST) Every repo has a Makefile at its root with the shared targets

Tightens: none

The shared targets are `help`, `check`, `test` and `lint`. The file is named exactly `Makefile`. The command `make`
with no target MUST run `help`. A target with nothing to do in a repo MUST say so and exit 0. A repo MAY add
targets.

Check: `scripts/check-repos.sh --check make` reads the Makefile of each repo. It fails a repo with no `Makefile`,
with a missing shared target, or with a default goal that is not `help`.

## OU-WI-02 (MUST) Software that runs has one compose.yaml at its root, and the targets up, down, logs and ps

Tightens: none

Software that runs is a server, an app or a product with services. For a product, the root is its umbrella. The file
is named exactly `compose.yaml`. The target `make up` builds and starts the software. The target `make down` stops
it and keeps its data. The targets `make logs` and `make ps` show it. A library with nothing to run has no
`compose.yaml`.

The compose program is Docker Compose v2, at a version that Ouroboric pins. It is the same program on a
workstation, in CI and in the factory. A `compose.yaml` uses only features that work with that program against a
Docker engine and against a Podman machine's engine.

Check: `scripts/check-repos.sh --check compose` fails a repo that runs software and lacks `compose.yaml` or one of
the four targets. A repo runs software when it has a `compose.yaml`, or when its `umbrella.yaml` has a `runtime:`
key.

## OU-WI-03 (MUST) CI calls the shared targets, and nothing else that checks

Tightens: none

A CI job MAY set up (check out, cache, log in). Then it runs `make <target>`. A CI job MUST NOT run a check by its
own command. Every `run:` step of a workflow is `make` with targets and nothing else: no `&&`, no `;`, no pipe, no
second command and no extra line.

Check: `scripts/check-repos.sh --check ci` reads each workflow and fails a `run:` step that is not a `make` call.

## OU-WI-04 (MUST) A fresh clone needs only make, git and a compose engine

Tightens: none

The commands `make up` and `make check` MUST work on a fresh clone with nothing else installed. The shared targets
run in the pinned images of the repo, never on the host's own toolchain. A repo MAY offer host targets for speed,
under other names. CI and the factory MUST NOT use host targets. Tests that drive a container engine cannot run in a
pinned image. They have the shared target `make engine-check`, which runs on a host with an engine.

Check: a CI job on a fresh runner runs `make check`, and runs `make up` with a smoke test where `OU-WI-02`
applies.

## OU-WI-05 (MUST) Every image is pinned by digest, and each service version has one home

Tightens: none

Every image that a `compose.yaml` or a container file names MUST carry its digest. For a product, the image of a
service is the one that the runtime realm names, digest included. A product that needs another version records an
exception (`OU-UR-01`).

Check: in Ouroboric's repos, `scripts/check-repos.sh --check services` reads every `compose.yaml` against the
runtime realm's pack. A product outside Ouroboric's organisation is checked by `check-standards`, which every repo
runs in its lint, and by Odin when a pointer moves.

## OU-WI-06 (MUST) make check runs every check the factory judges the repo by

Tightens: none

For a product leaf, `make check` runs every check that the pack of its realm lists for the leaf. The checks come
from the realm's checks image, which is pinned by digest. In a company's repo, the wiring is in
`.ouroboric/compose.checks.yaml`, because a company's repos name Ouroboric's tools only under `.ouroboric/`. For a
product's umbrella, `make check` runs the checks of each leaf. Then it runs the acceptance run: the product started
by `make up`, and the acceptance specs with the contract probe in a client container on its network.

A leaf checks itself. A leaf has no root `compose.yaml`. The services that its checks need are in its
`.ouroboric/compose.checks.yaml`, at the runtime realm's pins. A fresh clone of the leaf alone MUST pass
`make check`.

A check takes its context as an explicit input, never as a guess. Examples are the base commit (`BASE=`), a contract
file and a screens file. Outside a run, `BASE` is the base of the pull request in CI and `main` locally. A check
whose input is missing says so and passes with a note. For the same commit and the same inputs, `make check` and the
factory's ladder MUST give the same verdict.

Check: a realm test compares the checks that the pack lists with the checks that `make check` runs.

## OU-WI-07 (MUST) The factory starts software only through its compose.yaml and its shared targets

Tightens: none

The sandbox, the checks and the grader start the repo's own `compose.yaml` and call its shared targets. They MAY add
override files that isolate: networks, a firewall, mounts, limits and a client container. An override MUST NOT
replace the image, the command or the environment of a service.

One exception applies. The factory does not trust a file that its own agents can edit to judge their work. The
`Makefile` and the `compose.yaml` of a product are product code, and a task MAY change them. The wiring of the
checks is not product code. The path `.ouroboric/**` is in the Hvergelmir baseline, so a change to it stops at
`guardrail-change`. The factory runs the checks from `.ouroboric/compose.checks.yaml` directly, not through
`make check`. `make check` MUST call the same file, and a standards check verifies it.

Check: the tests of the sandbox and of the grader refuse an override that changes the image, the command or the
environment of a service.

## OU-WI-08 (MUST) Local secrets are made, never committed

Tightens: none

A key that the local run needs, such as the key pair of the store, MUST be generated by `make up` into a file that
git ignores. The repo commits an example file with placeholder values.

Check: the secret scan, and a check that `.env` is ignored.

## OU-WI-09 (SHOULD) A dev container at the root uses the same compose.yaml

Tightens: none

An editor that opens the repo SHOULD get the same services. The file `.devcontainer/devcontainer.json` names the
root `compose.yaml` and a work service.

Check: the standards script reports a missing dev container as a warning.
