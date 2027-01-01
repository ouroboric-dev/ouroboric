---
title: Which scripts become ygg commands
status: draft
date: 2026-12-21
related: [../2026-12-21-native-linux-host/proposal.md]
style: direction
---

# Change proposal: which scripts become ygg commands

> **Changed by yggdrasil's change
> [model-endpoints](https://github.com/ouroboric-dev/yggdrasil/blob/main/docs/2-engineering/changes/2026-12-29-model-endpoints/proposal.md)
> (2026-12-29).** A model server is an endpoint of `factory.yaml`, whoever starts it. So the parts here about models change:
>
> - `ygg doctor` has no `--models` section. It asks each endpoint for its list of models.
> - `ygg doctor --gpu` needs no model list. Without the flag, `ygg doctor` checks the GPU only where there is a list.
> - `ygg-models.sh` is not to become `ygg models …`. It moves to a server of the company's own, in this repository. The
>   `ygg models` commands that exist stay until the last step of that change (M6), which removes them.
> - `ygg endpoint models NAME` is new. It prints the entries of the models that an endpoint lists.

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

## Whose tree a command acts on

Yggdrasil can be its own project, so a script that is right for one kind of tree is wrong for another. There are three
shapes, and the ports below are sorted by them:

| Shape | What its submodules are | Where the factory's realms and libraries are |
| --- | --- | --- |
| An operator's project (`umbrella.yaml` with `root: true`) | The operator's own leaves, and the sub-projects they chose | Not in the tree. A project does not carry the factory's source: realms come from the folder `realms.dir` names in `factory.yaml`, and a library is a commit pinned in `umbrella.yaml` (`ygg library pin`) |
| Yggdrasil as a project (self-hosting) | The factory itself: `engine/*`, `libraries/*`, `realms/*` | They are the leaves |
| A company umbrella (Ouroboric) | Products, each a project of its own | Inside the `yggdrasil` product |

One rule follows, and every `ygg project` command obeys it: **it acts on the tree that `--project` names (default:
the project the current folder is in) and reaches nothing outside it.** What a command touches then depends on the
tree it is run in, and its help text says so. Everything that carries the company's own layout, such as a list of
repositories, an organisation or a gungnir leaf found through `.gitmodules`, stays a script.

*Evidence:* the shapes come from the accepted change "a project is its own tree", Odin's README and the two
`.gitmodules` files. No operator project outside this company has been inspected; the first one that does not fit the
table changes this section.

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
| `ygg-clean.sh` | `ygg run clean` and `ygg run rm` | It loops `ygg doctor` over many projects to remove the leftovers of ended runs. `ygg run clean` (new) does that for one project or, with `--workspace`, for many; `ygg run rm` already removes runs by workspace. Check what is left, then retire the script. |
| `ygg-cost.sh` | `ygg metrics` | `ygg metrics` already sums sessions and splits billed from estimated cost. Retire the script. |
| `ygg-repair-path.sh` | `ygg metrics` (a KPI of the harness section) | It answers one question from the ledger: was a finding raised, fixed and closed? The harness section of `ygg metrics` already counts repairs. |
| `ygg-evidence.sh` | `ygg report --redact`, or `ygg evidence` | A report that is safe to paste: status, doctor, the ledger lines that matter, secrets removed. The redaction list is the part to port with care and tests. |

## One entry point: `ygg doctor`

Every readiness check is a section of `ygg doctor`, and a flag picks the sections: `--host` (engine, devcontainer CLI,
`subuid`, cgroups), `--gpu`, `--models` (the model server answers and has a model loaded), and today's project and
config checks. **With no flag it runs every check.** A flag names the checks to run, and flags combine:
`ygg doctor --host --models` runs those two. A check that cannot run where you are (the project checks outside a
project, the GPU and model checks when no models are configured) shows as `skipped: <why>` when you ran them all,
and is an error (exit 2) when you named it. A person learns one command, and `ygg doctor` is the first thing to
run when something is wrong. Two rules keep it safe:

- **Read-only, always.** Today `ygg doctor --project` also removes empty pods and leftover containers of ended
  runs. That surprises someone who runs a check, and a flag that cleans would not fix it: a check has no flags that
  change things. The cleaning becomes `ygg run clean`, and `doctor` only reports "3 leftover containers; run
  `ygg run clean`". For one release the old behaviour stays and prints a notice. This is a behaviour change: decide
  it in the pull request that adds `--host`.
- **`doctor` never repairs.** It prints the command that does: for the GPU, `ygg models setup`; for a missing devcontainer CLI, `ygg init`.

Lifecycle actions are not checks and stay out of `doctor`: `ygg models start|stop|load` and `ygg models setup`.

## The command tree

An operator remembers one rule per group. About 25 top-level commands become 10:

| Group | Intention | Subcommands (old name) |
| --- | --- | --- |
| `ygg init` | set up this machine, once | none |
| `ygg doctor` | is it ready, read-only | `--host`, `--gpu`, `--models`, `--project` |
| `ygg project` | work on your project's tree, and nothing outside it | `init` (`starter`), `sync` (new), `deps bump` (`deps bump`) |
| `ygg library` | which version of the factory's libraries this project follows | `pin` (`pin`) |
| `ygg run` | start a run, or act on one; anything that writes a file or changes state | `start` (`run`), `resume`, `approve`, `reject`, `retry`, `review`, `grade`, `score`, `record` (writes `record.json`), `report` (writes `report.md`), `rm` (`runs rm`), `clean` (new) |
| `ygg view` | look; never changes anything | `status`, `metrics`, `board` |
| `ygg graph` | the graph editor's page; it edits graphs, so it is not a view | `graph` |
| `ygg dashboard` | the page of every workspace | `serve`, `url`, `rotate-key`, `workspace add\|list\|remove\|reindex` (`workspace`) |
| `ygg models` | the local model server | `setup`, `start`, `stop`, `status`, `load`, `template`, `clean`; advanced: `preset`, `server`, `sources`, `image`, `build` |
| `ygg sandbox` | the sandbox images | `build` |

- `ygg init` is the machine; `ygg project init` is one product's root files (`compose.yaml`, `Makefile`, `.env`
  template). Both help texts say which, and `ygg init` no longer calls its `factory.yaml` a starter.
- `ygg project sync` brings the project's own leaves, depth first and all the way down, to the latest `main` of their origins (`--depth N`
  stops at N levels; 1 is the project's direct leaves), with the
  rules of `make sync` (fast-forward only; a leaf with changes, another branch or unmerged commits is skipped with
  its reason). In an operator's project that is the operator's leaves. It never reaches the realms and libraries the
  project uses: they are not in its tree, and `ygg library pin` is how a library moves. Run in Yggdrasil as a project, it syncs the
  factory's leaves, because there they are the project's leaves. Run at the top of the company umbrella it goes down
  through Yggdrasil to its leaves: the tree you name, to the bottom. `make sync` stays for the company umbrella as a
  thin wrapper (OU-WI-11).
- `ygg library pin <library> [<commit>]` moves this project's pin of a factory library (a Voluspa graph library, say)
  in `umbrella.yaml`. It is a group of its own because it is about the factory's content, not the project's tree;
  `ygg library` is meant to grow with the operator's own libraries and extensions (`list`, to show each pin beside its
  folder's commit; a way to add a library of their own), so one command today is not a reason to fold it.
  `ygg project deps bump` moves one package of the project's own leaves (the help says "your project's packages") to
  one version, with a canary leaf first. Three different things move: `sync` a leaf's checkout, `library pin` a
  library's commit, `deps bump` a package.
- The words: `project` is the operator's term for the umbrella they work in; `product` is what a project builds.
  Help texts and docs use `project` for the tree.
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
| `sync-submodules.sh` (`make sync`) | `ygg project sync`, scoped to the project's own leaves (see the rule above) | A project with leaves needs it, and it acts only on the named tree. Useful, safe and small, but nobody is blocked on it. The script stays for the company umbrella. |
| `ygg-smoke-pi.sh` | `ygg doctor --host --deep` | One real proof that a host runs a scripted session end to end. It needs a stand-in model server and Python today. Port only after the check above exists. |
| `guardrails-map.sh` | `ygg project guardrails` (one project, default the current one) | Odin already links gungnir, so the command needs no gungnir leaf. The script finds that leaf through the umbrella's `.gitmodules`, which an operator's project does not have, and takes a list of repositories, which is the company's habit. The command takes one project; the list stays a script. |

## Other confusions checked

The same question, "is this right for an operator's project, or only for the company's tree?", asked of every row:

- **`ygg-clean.sh`:** it scans every folder under the work folder that holds runs, and keeps named ones. `ygg run
  clean` takes `--project`, and `--workspace` for many, as `ygg run rm` does through the run index. The two differ
  in what they remove: `rm` removes runs (their folders and their containers); `clean` removes the engine's
  leftovers of runs that ended and keeps the runs. Both print their plan and change nothing without
  `--apply` (today's `rm` asks for `--yes`; that name stays for prompts, as in `ygg init --yes`, and is an alias of
  `--apply` for one release that prints the new name). Check the script's `--keep` and its live-run test are covered before retiring it.
- **`ygg dashboard workspace`:** a workspace is the operator's own slice of projects (one per project, per
  repository, or one for everything), so it is not tied one to one to a project. The help says so, and that a
  workspace is not the work folder.
- **`ygg-engine.sh check`:** it needs the work folder (the devcontainer CLI lives in `<work folder>/dc`) and no
  project, so `ygg doctor --host` must run outside any project. Already stated; it also keeps `--host` apart from
  `--project`.
- **`ygg doctor` with no flag:** it runs every check, so in Yggdrasil as a project, which is a project, all of them
  run. "In a project" means a folder with an `umbrella.yaml` above it; outside one, the project checks show as
  skipped.
- **`ygg run report --commit`:** it keeps a copy in the project's `docs/runs/`, the project's and not the company's.
- **`ygg-smoke-*`:** they are Yggdrasil as a project proving itself, so they move to the yggdrasil repository, as
  listed below.
- **`ygg-ui-measure.sh`:** it is a check of one realm (`midgard-react`), so it is not a project command either.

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
4. **`ygg run report --redact`**, then `ygg project sync` and the rest of the "later" table.

Each step is its own pull request with Go tests first. A script that a command replaces becomes a thin wrapper for
one release, then goes, so no documented command breaks without notice.

## Risks

- **Drift:** while a script and its command both exist, a fix lands in one. Keep the window short; the script
  calls the command from the first release.
- **Pins in two places:** the devcontainer CLI version already lives in Odin and in `ygg-engine.sh`. A command
  that owns the check removes the second copy.
- **Open question for you:** may `ygg models setup` run `sudo` itself, or only print the command? I lean towards
  running it after it shows the command and you confirm, as `ygg init` waits for a yes.
