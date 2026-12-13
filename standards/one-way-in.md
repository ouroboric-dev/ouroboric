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

Check: `scripts/check-repos.sh --check make` reads the Makefile of each repo. It fails a repo with no `Makefile`.
It also fails a missing shared target, and a default goal that is not `help`.

## OU-WI-02 (MUST) Software that runs has one compose.yaml at its root, and the targets up, down, logs and ps

Tightens: none

Software that runs is a server, an app or a product with services. For a product, the root is its umbrella. The file
is named exactly `compose.yaml`. The target `make up` MUST build and start the software. The target `make down` MUST stop
it and keep its data. The targets `make logs` and `make ps` MUST show it. A library with nothing to run has no
`compose.yaml`.

The compose program is Docker Compose v2, at a version that Ouroboric pins. It is the same program on a
workstation, in CI and in the factory. A `compose.yaml` MUST use only features that work with that program against a
Docker engine and against a Podman machine's engine.

Check: `scripts/check-repos.sh --check compose` fails a repo that runs software and lacks `compose.yaml` or one of
the four targets. A repo runs software when it has a `compose.yaml`, when its `umbrella.yaml` has a `runtime:`
key, or when the script lists it as a repo that runs software. `scripts/ygg-smoke-starter.sh` renders the runtime
realm's files into a made-up product and starts them with `make up` on Docker and on Podman, when each engine is
there. It fails an engine where `make up` fails, the services do not get healthy, `/api/healthz` does not answer
through the web port, or `make down` does not keep the data.

## OU-WI-03 (MUST) CI calls the shared targets, and nothing else that checks

Tightens: none

A CI job MAY set up (check out, cache, log in). A setup step is a `uses:` step. Then the job runs `make <target>`.
A CI job MUST NOT run a check by its own command. Every `run:` step of a workflow MUST be `make` with targets.
It MUST hold nothing else: no `&&`, no `;`, no pipe, no second command and no extra line.

Check: `scripts/check-repos.sh --check ci` reads each workflow and fails a `run:` step that is not a `make` call.

## OU-WI-04 (MUST) A fresh clone needs only make, git and a compose engine

Tightens: none

The commands `make up` and `make check` MUST work on a fresh clone with nothing else installed. The shared targets
run in the pinned images of the repo, never on the host's own toolchain. A repo MAY offer host targets for speed,
under other names. CI and the factory MUST NOT use host targets. Tests that drive a container engine cannot run in a
pinned image, and `make check` MUST NOT run them. They have a further target, `make engine-check`. It runs on a
host with an engine, and in the CI jobs that have one.

Check (not built yet): a CI job on a fresh runner runs `make check`, and runs `make up` with a smoke test where
`OU-WI-02` applies.

## OU-WI-05 (MUST) Every image is pinned by digest, and each service version has one home

Tightens: none

Every image that a `compose.yaml` or a container file names MUST carry its digest. For a product, the image of a
service is the one that the runtime realm names, digest included. A product that needs another version records an
exception (`OU-UR-01`).

Check (not built yet): in Ouroboric's repos, `scripts/check-repos.sh --check services` will read every
`compose.yaml` against the runtime realm's pack. Today it compares three copies of the services' versions. For a
product outside Ouroboric's organisation, `check-standards` will check the rule, and Odin will check it when a
pointer moves.

## OU-WI-06 (MUST) make check runs every check the factory judges the repo by

Tightens: none

For a product leaf, `make check` runs every check that the pack of its realm lists for the leaf. The checks come
from the realm's checks image, which is pinned by digest. In a company's repo, the wiring is in
`.ouroboric/compose.checks.yaml`, because a company's repos name Ouroboric's tools only under `.ouroboric/`. For a
product's umbrella, `make check` runs the checks of each leaf. Then it runs the acceptance run. In that run, `make up` starts the product.
The acceptance specs and the contract probe run in a client container on its network.

A leaf checks itself. A leaf has no root `compose.yaml`. The services that its checks need are in its
`.ouroboric/compose.checks.yaml`, at the runtime realm's pins. A fresh clone of the leaf alone MUST pass
`make check`.

A check takes its context as an explicit input, never as a guess. Examples are the base commit (`BASE=`), a contract
file and a screens file. Outside a run, `BASE` is the base of the pull request in CI and `main` locally. A check
whose input is missing says so and passes with a note. The factory passes the same inputs that a person can pass.
For the same commit and the same inputs, `make check` and the
factory's ladder MUST give the same verdict.

Check (not built yet): a realm test compares the checks that the pack lists with the checks that `make check`
runs.

## OU-WI-07 (MUST) The factory starts software only through its compose.yaml and its shared targets

Tightens: none

The sandbox, the checks and the grader start the repo's own `compose.yaml` and call its shared targets. They MAY add
override files that isolate: networks, a firewall, mounts, limits and a client container. An override MUST NOT
replace the image, the command or the environment of a service.

One exception applies. Agents of the factory can edit files, and the factory MUST NOT use such a file to judge
that work. The `Makefile` and the `compose.yaml` of a product are product code, and a task MAY change them. The wiring of the
checks is not product code. The path `.ouroboric/**` is in the Hvergelmir baseline, so a change to it stops at
`guardrail-change`. The factory runs the checks from `.ouroboric/compose.checks.yaml` directly, not through
`make check`. `make check` MUST call the same file.

Check (not built yet): the tests of the sandbox and of the grader refuse an override that changes a service. A
standards check verifies that `make check` calls `.ouroboric/compose.checks.yaml`.

## OU-WI-08 (MUST) Local secrets are made, never committed

Tightens: none

`make up` MUST generate each key that the local run needs, such as the key pair of the store. It writes the key
to a file that git ignores. The repo commits an example file with placeholder values.

Check: the secret scan. `scripts/ygg-smoke-starter.sh` checks that git ignores `.env` and does not ignore
`.env.example` in a product made from the runtime realm's files.

## OU-WI-09 (SHOULD) A dev container at the root uses the same compose.yaml

Tightens: none

An editor that opens the repo SHOULD get the same services. The file `.devcontainer/devcontainer.json` names the
root `compose.yaml` and a work service.

Check (not built yet): the standards script reports a missing dev container as a warning.
