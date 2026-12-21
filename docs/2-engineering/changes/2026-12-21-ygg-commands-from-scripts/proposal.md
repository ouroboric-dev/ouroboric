---
title: Which scripts become ygg commands
status: draft
date: 2026-12-21
related: [../2026-12-21-native-linux-host/proposal.md]
style: direction
---

# Change proposal: which scripts become ygg commands

## Bottom line

Port the scripts that answer "is my machine ready?" and "what did my run do?" into `ygg`: they act on
Yggdrasil's own concepts and a person who has only Yggdrasil needs them. Leave the rest as scripts: they belong to
the Ouroboric company, to the maintainers of the factory, or to research. Do it in four small changes, host check
first. This proposal only sorts the scripts and orders the work; nothing here is built yet.

## The test

A script becomes a `ygg` command when all three hold:

1. A user with only Yggdrasil (an open-source, AGPL checkout, no Ouroboric umbrella) needs it.
2. It acts on Yggdrasil's own things: the engine, the work folder, the config, the runs and the ledger, the models.
3. Its behaviour is stable: it is not a one-off migration, an experiment or a debugging aid.

A script stays when it needs the company's GitHub organisation, bot or repositories, when only people who build the
factory run it, or when it is research.

## What already moved

`ygg starter`, `ygg sandbox build`, `ygg models preset|server|sources|image|build`, `ygg runs rm` and `ygg init` are
scripts that became commands. The pattern is proven: the script is a prototype, and the command replaces it.

## Port

| Script | Becomes | Why, and what to watch |
| --- | --- | --- |
| `ygg-engine.sh check` | `ygg doctor --host` (a section that needs no project) | One answer to "is my machine ready?": socket answers and is rootless, devcontainer CLI is the pinned version, `subuid`/`subgid`, `memory` and `pids` delegated, and the GPU spec when models are configured. Prints `fix:` lines. Read-only. |
| `ygg-engine.sh env\|run` | inside `ygg run`, `ygg models`, `ygg sandbox` | A run must never depend on the shell's `CONTAINER_HOST`, registry helper or `PATH`. Odin sets that environment itself, so no wrapper is needed. The word `run` of the script wraps arbitrary commands (`podman run`); that stays a script until `ygg doctor --gpu` and `ygg models` no longer need it. |
| `ygg-gpu.sh` | `ygg doctor --gpu` (the check) and `ygg models setup` (the repair) | The GPU exists in this factory for the model server only: the sandboxes of agent runs use none. So the section reads the toolkit, the CDI spec and its `hostPath` entries and runs the CUDA image, and the repair, one `sudo nvidia-ctk cdi generate`, is a step of `ygg models setup`, which is safe to run again. No `ygg gpu` command and no `--fix`. |
| `ygg-models.sh` | `ygg models setup\|start\|stop\|status\|load\|template\|clean` | The script is the orchestration around the `ygg models` commands that exist. Folding it in removes the second place where the model list is read. The largest port (684 lines). |
| `ygg-clean.sh` | `ygg runs rm` and `ygg doctor` | It loops `ygg doctor` over many projects. `ygg runs rm` already cleans by workspace. Check what is left, then retire the script. |
| `ygg-cost.sh` | `ygg metrics` | `ygg metrics` already sums sessions and splits billed from estimated cost. Retire the script. |
| `ygg-repair-path.sh` | `ygg metrics` (a KPI of the harness section) | It answers one question from the ledger: was a finding raised, fixed and closed? The harness section of `ygg metrics` already counts repairs. |
| `ygg-evidence.sh` | `ygg report --redact`, or `ygg evidence` | A report that is safe to paste: status, doctor, the ledger lines that matter, secrets removed. The redaction list is the part to port with care and tests. |

## One entry point: `ygg doctor`

Every readiness check is a section of `ygg doctor`, and a flag picks the sections: `--host` (engine, devcontainer CLI,
`subuid`, cgroups), `--gpu`, `--models` (the model server answers and has a model loaded), and today's project and
config checks. With no flag it runs the sections that fit where it is run: the project sections inside a project, the
host sections outside one. A person learns one command, and `ygg doctor` is the first thing to run when something is
wrong. Two rules keep it safe:

- **Read-only by default.** Today `ygg doctor --project` also removes empty pods and leftover containers of ended
  runs. That surprises someone who runs a check. The cleaning moves behind `--clean` (it is `ygg runs rm`'s job
  anyway), with a release in which the old behaviour prints a notice. This is a behaviour change: decide it in the
  pull request that adds `--host`.
- **`doctor` never repairs.** It prints the command that does: for the GPU, `ygg models setup`; for a missing devcontainer CLI, `ygg init`.

Lifecycle actions are not checks and stay out of `doctor`: `ygg models start|stop|load` and `ygg models setup`.

## The command tree

An operator remembers one rule per group. About 25 top-level commands become 9:

| Group | Intention | Subcommands (old name) |
| --- | --- | --- |
| `ygg init` | set up this machine, once | none |
| `ygg doctor` | is it ready, read-only | `--host`, `--gpu`, `--models`, `--project`, `--clean` |
| `ygg project` | work on a product's tree | `init` (`starter`), `pin` (`pin`), `sync` (new), `deps bump` (`deps bump`) |
| `ygg run` | start a run, or act on one; anything that writes a file or changes state | `start` (`run`), `resume`, `approve`, `reject`, `retry`, `review`, `grade`, `score`, `record` (writes `record.json`), `report` (writes `report.md`), `rm` (`runs rm`) |
| `ygg view` | look; never changes anything | `status`, `metrics`, `board` |
| `ygg graph` | the graph editor's page; it edits graphs, so it is not a view | `graph` |
| `ygg dashboard` | the page of every workspace | `serve`, `url`, `rotate-key`, `workspace add\|list\|remove\|reindex` (`workspace`) |
| `ygg models` | the local model server | `setup`, `start`, `stop`, `status`, `load`, `template`, `clean`; advanced: `preset`, `server`, `sources`, `image`, `build` |
| `ygg sandbox` | the sandbox images | `build` |

- `ygg init` is the machine; `ygg project init` is one product's root files (`compose.yaml`, `Makefile`, `.env`
  template). Both help texts say which, and `ygg init` no longer calls its `factory.yaml` a starter.
- `ygg project sync` brings a product umbrella's submodules to the latest `main` of their origins, as `make sync`
  does. It is not `deps bump`, which moves one dependency to one version with a canary leaf first.
- `ygg bridge` is started by the Harbor adapter, not by people: it leaves the help.
- Every old name stays as an alias for one release. It prints the new name and does the same work, so the scripts,
  the docs and the Harbor adapter keep working. Bare `ygg run --graph …` still starts a run.
- `ygg record` and `ygg report` are two files from the same ledger, and both write into the run's folder: `record.json`
  (`ygg.run-record/v1`, the machine-readable setup, metrics, tasks and harness health, read by the experiment tools)
  and `report.md` (the human one: tasks given up, interventions, disputes; `--commit` keeps a copy in `docs/runs/`).
  `ygg metrics` prints the same figures and writes nothing. Because `view` never changes anything, `record` and
  `report` live under `run`. `ygg run report --redact` is where `ygg-evidence.sh` lands.

## Port, later

| Script | Becomes | Why later |
| --- | --- | --- |
| `sync-submodules.sh` (`make sync`) | `ygg project sync` | Every umbrella carries the same file, and an umbrella is a Yggdrasil concept. It is useful, safe and small, but nobody is blocked on it. |
| `ygg-smoke-pi.sh` | `ygg doctor --host --deep` | One real proof that a host runs a scripted session end to end. It needs a stand-in model server and Python today. Port only after the check above exists. |
| `guardrails-map.sh` | `ygg guardrails map` | It wraps gungnir's `guardrails check`. Useful to any product with a `guardrails.yaml`. |

## Keep as scripts

| Group | Scripts | Reason |
| --- | --- | --- |
| Build of `ygg` itself | `ygg-build.sh`, `ygg-build-facts.sh` | It builds the binary the others need, and guards against a stale one. A command cannot build itself. |
| Maintainers' proofs | the other `ygg-smoke-*.sh`, `ygg-probe-services.sh`, `experiment-freeze-proof.sh` | They need the kits and fixtures of the Yggdrasil checkout. They belong in the yggdrasil repository, not in the company umbrella: move them there so open-source users can run them. |
| Costly real runs | `ygg-proof-run.sh`, `ygg-smoke-real.sh`, `ygg-reviewer-bench.*` | They spend money and write evidence for the founder. |
| Ouroboric's backlog flow | `ygg-backlog-run.sh`, `ygg-run-prs.sh`, `backlog-brief.py` | They depend on Ouroboric's backlog format, the bot and its pull-request rules. |
| Research | `experiment*.py`, `lab-graph.py`, `qwen-*`, `model-logprobs.py` | Loop experiments and local-model studies. |
| A realm's check | `ygg-ui-measure.*` | It measures a UI design with the rules of the measured check: it belongs in `midgard-react` as a check, not in the CLI. |
| Company operations | `as-bot.sh`, `pr-open.sh`, `create-*.sh`, `new-repo.sh`, `setup-repo.sh`, `rollout-ci.sh`, `add-*.sh`, `mirror-*`, `scan-history.sh`, `check-repos.sh`, `check_standards.py`, `journal-check.sh`, `impeccable-*`, `compare-*`, `tokens-copy.sh`, `brand_copy.py`, `diagrams.sh`, `md-same-text.*`, `plan-*`, `scaffold-component.sh`, `repo-config.sh`, `ci_make.py`, `images_scan.py` | Ouroboric's organisation, standards, brand and process. |
| One-offs | `ygg-regroup.sh`, `ygg-events-watch.sh` | A migration and a debugging aid for backlog item B-051. Delete when they have served. |

## Order

1. **`ygg doctor --host` and `--gpu`**, the read-only default, and Odin setting its own engine environment. This answers the question the first-run
   guide asks, and it needs the least new behaviour.
2. **Retire what `ygg` already does:** `ygg-cost.sh`, `ygg-repair-path.sh`, `ygg-clean.sh`, after a check that the
   commands cover their cases.
3. **`ygg models` lifecycle and the `--models` section.** Largest port; its GPU step carries the `sudo` decision.
4. **`ygg report --redact`**, then `ygg sync` and the rest of the "later" table.

Each step is its own pull request with Go tests first. A script that a command replaces becomes a thin wrapper for
one release, then goes, so no documented command breaks without notice.

## Risks

- **Drift:** while a script and its command both exist, a fix lands in one. Keep the window short; the script
  calls the command from the first release.
- **Pins in two places:** the devcontainer CLI version already lives in Odin and in `ygg-engine.sh`. A command
  that owns the check removes the second copy.
- **Open question for you:** may `ygg models setup` run `sudo` itself, or only print the command? I lean towards
  running it after it shows the command and you confirm, as `ygg init` waits for a yes.
