---
title: Set up a Linux host for the factory
status: accepted
date: 2026-12-21
related: [changes/2026-12-21-native-linux-host/proposal.md, ../../AGENTS.md]
style: procedure
---

# Set up a Linux host for the factory

This procedure prepares a native Linux host (any distribution, no virtual machine) so that the umbrella's scripts
and `ygg` run real-engine work. It names no package manager: install each tool with yours.

## Where settings live

| Path | Holds | Override |
| --- | --- | --- |
| `~/.ygg/` | the settings `ygg` reads: `config.yaml`, `models.yaml`, `factory.env` (optional), workspaces, the dashboard key, `projects.yaml` | `YGG_HOME` |
| `~/.local/state/ygg/spend/` | the spend journal: the record of each day's spend, which the daily caps read. It is outside `~/.ygg/` on purpose, so a run with another `YGG_HOME` counts against the same caps | `budget.journal` in `factory.yaml`, then `XDG_STATE_HOME` (`$XDG_STATE_HOME/ygg/spend`); not `YGG_HOME` |
| `~/.ouroboric/` | the pull-request bot key, in `pr-bot/` (only the company's operators have one) | `OUROBORIC_HOME` |
| the work folder | data: `factory.yaml`, run projects, model weights, the devcontainer CLI in `dc/`. You choose it. | `--folder`, then `YGG_FOLDER`, then `folder:` in `~/.ygg/config.yaml` |

A script never guesses the work folder. With none set, it stops with exit 2 and names `ygg init`.
The `.ouroboric/` folder inside a repository is another thing: the company's committed, guarded checks.

## Requirements

| Tool | Version | Needed by |
| --- | --- | --- |
| Podman, rootless, with its user socket | one that runs `podman info` as your user | the engine of every real run |
| `subuid` and `subgid` ranges for your user | a range in `/etc/subuid` and `/etc/subgid` | rootless containers |
| cgroup v2 with `memory` and `pids` delegated to your user | see step 3 | the sandbox's limits |
| Go | the one `go.work` names | `scripts/ygg-build.sh` |
| Node and npm | current LTS | the devcontainer CLI `0.89.0` |
| `uv` (or `hf`) | current | `scripts/ygg-models.sh setup` downloads |
| `git`, `jq`, `python3`, `curl` | current | all scripts |
| `gh` | current | `scripts/as-bot.sh` |
| `oasdiff` | `1.33.0` | `scripts/ygg-smoke-review-loop.sh` |
| `pre-commit` | current | every repo's lint |
| `podman-compose` | `1.6.0` | the compose targets |
| Docker Compose | `2.40.3` or later | `scripts/ygg-smoke-starter.sh` |
| `wl-copy` or `xclip` | current | the `--clip` options, optional |
| NVIDIA driver and container toolkit | toolkit `1.20.1` or later | local models, optional |

## Procedure

1. Install the tools in the Requirements table.
2. Start the Podman user socket with your init system (for systemd: `systemctl --user enable --now podman.socket`).
   Without a login session, run `podman system service --time=0 unix://$XDG_RUNTIME_DIR/podman/podman.sock`.
3. Check that your user may limit memory and processes: `cat /sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/cgroup.controllers`
   must list `memory` and `pids`. If it does not, delegate them to user services with your init system, then log in again.
4. Build `ygg`: `scripts/ygg-build.sh`.
5. Run `ygg init`. Give it the work folder. It detects the engine socket, shows both answers and waits for your
   confirmation. It writes `~/.ygg/config.yaml` and `<work folder>/factory.yaml`. It never overwrites a file.
   Then add the budget caps, the roles and the `realms` section to that `factory.yaml`, as
   [The first factory.yaml](#the-first-factoryyaml) shows. `ygg` refuses to build or to run without them.
6. Check that `ygg init` installed the devcontainer CLI: `<work folder>/dc/node_modules/.bin/devcontainer --version` prints `0.89.0`.
   If npm was missing or failed, `ygg init` printed the `npm install --prefix <work folder>/dc` command: run it, or run `ygg init` again.
7. Check the engine: `scripts/ygg-engine.sh check`. It prints one line per check and exits 2 on the first problem.
8. Give `ygg` the credentials a real run needs, as [Credentials](#credentials) says.
9. Build the images of the sandboxes and of the gateway: `ygg sandbox build --all --config <work folder>/factory.yaml`. Run it again after each
   update of `ygg`. Until the gateway's image is there, `ygg doctor` reports an error for each config with a role that uses an endpoint.
10. For local models, check the GPU: `scripts/ygg-gpu.sh check`.
    - `missing: toolkit`: install the NVIDIA container toolkit as the
      [install guide](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) says.
    - `missing: spec` or `missing: stale spec`: run `scripts/ygg-gpu.sh setup`. It runs one `sudo nvidia-ctk cdi generate`.
      Run it again after each driver update.
11. Set up the model server: `scripts/ygg-models.sh setup --price IN:OUT`. Then add the server to your `factory.yaml`:
    `scripts/ygg-models.sh endpoint` prints its entry for `endpoints`. Add `efforts` to a model that takes an effort. A role
    without `reasoning` gets the highest one. Before a run, load the model: `scripts/ygg-models.sh load NAME`.
12. Prove the host: `scripts/ygg-smoke-pi.sh --build`. It needs no credentials and no money.

## The first factory.yaml

`ygg init` writes the `sandbox` section. Add these sections below it, in this order:

```yaml
budget:
  per_run: { tokens: 1000000, turns: 500 }
  per_day: { tokens: 4000000, turns: 2000 }
roles:
  planner: { agent: claude-code, model: sonnet }
  implementer: { agent: claude-code, model: sonnet }
  reviewer: { agent: claude-code, model: sonnet }
endpoints:
  claude: {}
realms:
  dir: /home/example/ouroboric/products/yggdrasil/realms
```

| Section | Set |
| --- | --- |
| `budget` | your own caps. The numbers are examples, and `ygg` has no defaults. They count input and output tokens, not cache reads. When a run can use a paid endpoint, such as `openrouter`, both caps also need `usd` |
| `roles` | an agent and a model for each role that your graph names. The models are examples too. The name of a model does not say where it is served |
| `endpoints` | the servers that answer for the models. `claude: {}` is what a `claude-code` role needs. For OpenRouter or a server of your own, see the page [Endpoints](https://github.com/ouroboric-dev/yggdrasil/blob/main/docs/3-using/operations/endpoints.md) of yggdrasil |
| `realms` | the absolute path of the `realms/` folder in the `yggdrasil` checkout that you built `ygg` from, with its submodules checked out |

A run also needs the graphs or libraries that it reads. `scripts/testdata/proof/factory.proof.example.yaml` is a
complete example with `graphs` and `grader`; the words between two `@` signs are places to fill.

## Credentials

`ygg` takes each credential from a command that the config names. With no command, it takes the credential from an
environment variable.

| Credential | Key in `factory.yaml` | Variable without a command |
| --- | --- | --- |
| `claude` | `endpoints.claude.credential.command` | `CLAUDE_CODE_OAUTH_TOKEN` |
| `openrouter` | `endpoints.openrouter.credential.command` | `OPENROUTER_API_KEY` |
| a tracker's token | `token.command` in the tracker's entry | the variable that `token_env` names |

A `token_env` must be the name of a secret: it holds `TOKEN`, `KEY`, `SECRET`, `PASSWORD` or `CREDENTIAL`, or it ends
in `_PAT`, in any letter case. `ygg` refuses other names.

### Name a command for each credential

**WARNING:** The command must print only the credential on standard output. `ygg` removes one line end at the end.
It takes all other output as part of the secret. With `pass`, use an entry that has one line.

**CAUTION:** Keep `factory.yaml`, and each folder and link on the way to it, outside every git repository. `ygg`
refuses a config there that names a command. A home folder that is a git repository counts.

1. Put each credential in your secret tool.
2. Add the commands to the endpoints of your `factory.yaml`. The item names in this example are made up. An endpoint
   other than `claude` also needs its `models`:

   ```yaml
   endpoints:
     claude:
       credential:
         command: [pass, show, example/claude-token]
     openrouter:
       credential:
         command: [op, read, "op://example-vault/openrouter/credential"]
   ```

3. If a tracker needs a token, add `token` to its entry. Remove `token_env` from that entry:

   ```yaml
   trackers:
     - project: example-project
       kind: command
       command: example-tracker-adapter
       token:
         command: [secret-tool, lookup, service, example-tracker]
   ```

4. Unlock the secret tool before you start `ygg` with no terminal, for example with `scripts/ygg-gate-send.sh`.
5. Run `ygg doctor --project <project> --config <factory.yaml>`, with the folder of a project. Outside a project,
   `ygg doctor` shows no credentials.
6. Check that each credential that a role or a tracker needs has the line `from the command <program>`. A credential
   that nothing needs has no line.

### What `ygg` does with a command

- It runs the command with no shell: a list of a program and its arguments. A `~`, a `$` or a pipe has no effect.
- It runs the command at most once in each `ygg` process. A run asks for its credentials when it starts, or when you
  take it up again.
- It starts the command without the credential variables in its environment.
- The command's standard error goes where the standard error of `ygg` goes. For a gate answer that
  `scripts/ygg-gate-send.sh` sends detached, that is the script's output file. The secret tool cannot ask you to unlock
  it there, so unlock it first.
- A command fails when it exits with a failure, prints nothing, prints more than 64 KiB or does not end in five
  minutes. The message names the program and never shows its output.
- `ygg doctor --project <project>` shows the source of each credential that a role or a tracker needs. It never runs a
  command.

### The fallback: a variable or the credentials file

The environment is the weakest source, and `ygg doctor` says so. Other processes of your user can read the
environment of a process. Use it when you have no secret tool. When the config names a command, `ygg` uses the
command and not the variable.

The credentials file `~/.ygg/factory.env` is optional. `ygg` does not read it itself. Three of the company's scripts
load it, when it is there, for the `ygg` they start: the proof run (`scripts/ygg-proof-run.sh`), the gate send
(`scripts/ygg-gate-send.sh`) and the frozen task (`scripts/experiment-frozen-task.sh`). Three smoke scripts of the
yggdrasil repository load it too: `ygg-smoke-real.sh`, `ygg-smoke-realms.sh` and `ygg-smoke-loop.sh`.

The proof run (`scripts/ygg-proof-run.sh`) and `scripts/experiment-frozen-task.sh` write their own `factory.yaml`,
which names no command. With `--serve`, the proof run takes the `endpoints` of your `factory.yaml`, with their commands.
In all other cases, give them the credential in the credentials file or in the environment of your shell. The proof
run stops before it spends anything when `ygg doctor` says that a credential is not set, or when the file does not load.
A dry run does not load the file. With a file, `ygg doctor` can then say `is not set` for a credential that the file
sets.

Each script loads the file this number of times:

| Script | Loads in each run |
| --- | --- |
| `scripts/ygg-proof-run.sh` | 4, or 3 when the run leaves no run folder; one more with `--build`; 0 with `--dry-run` |
| `scripts/experiment-frozen-task.sh` | 2, or 4 when it approves the spec gate with `--spec-note` |
| `scripts/ygg-gate-send.sh` | 1 |

The proof run and the frozen task load the file and then hide these values in the output they keep:

- the value of each variable that has the name of a secret, from the file or from your shell. The name holds `TOKEN`,
  `KEY`, `SECRET`, `PASSWORD` or `CREDENTIAL`.
- the value of each other variable that the file adds or changes.

They do not hide these values:

- a value that is shorter than 8 characters or that has more than one line
- a value of your shell that the file replaces or removes
- a credential that comes from a command in the config. `ygg` holds it, and only `ygg run report --redact` hides it.

**WARNING:** A credential in your shell under a name that is not the name of a secret is not hidden, also when the file
sets the same value.

**WARNING:** With `--serve`, an endpoint of yours can name a command. The proof run does not hide that credential in the
output it keeps. Read `run.txt` and `report.txt` before you give them to other persons.

**CAUTION:** A command in the file runs at each load. It must print the same value each time, and it must need no
prompt. A value that changes is not hidden.

**CAUTION:** Do not create, change or remove the file during a run.

**CAUTION:** With a file, the script withholds all the output when no variable that has the name of a secret holds a
value of 8 characters or more, in the file or in your shell. Another value in the file does not count.

1. Write the variables into `~/.ygg/factory.env`.
2. Set the file's mode to `0600`.
3. Never commit the file.

## Move to another host

1. Copy `~/.ygg/` and, if you have one, `~/.ouroboric/`. Copy the spend journal too: without it the day's spend starts at
   zero on the new host, and the daily caps allow it a second time.
2. Set `folder:` in `~/.ygg/config.yaml` to the new work folder, or run `ygg init` after you remove the file.
3. Repeat steps 1 to 7 and step 9 of the procedure.

## Files that name an operator

Scripts, documents and fixtures never name an operator or a home path.
`scripts/check-repos.sh --check operator` fails when one does.
