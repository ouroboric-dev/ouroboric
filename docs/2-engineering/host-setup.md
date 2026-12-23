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
| `~/.ygg/` | the settings `ygg` reads: `config.yaml`, `models.yaml`, `factory.env`, workspaces, the dashboard key, `projects.yaml` | `YGG_HOME` |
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
6. Check that `ygg init` installed the devcontainer CLI: `<work folder>/dc/node_modules/.bin/devcontainer --version` prints `0.89.0`.
   If npm was missing or failed, `ygg init` printed the `npm install --prefix <work folder>/dc` command: run it, or run `ygg init` again.
7. Check the engine: `scripts/ygg-engine.sh check`. It prints one line per check and exits 2 on the first problem.
8. Put the credentials a real run needs in `~/.ygg/factory.env`. Set its mode to `0600`. Never commit it.
9. For local models, check the GPU: `scripts/ygg-gpu.sh check`.
   - `missing: toolkit`: install the NVIDIA container toolkit as the
     [install guide](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) says.
   - `missing: spec` or `missing: stale spec`: run `scripts/ygg-gpu.sh setup`. It runs one `sudo nvidia-ctk cdi generate`.
     Run it again after each driver update.
10. Set up the model server: `scripts/ygg-models.sh setup --price IN:OUT`.
11. Prove the host: `scripts/ygg-smoke-pi.sh --build`. It needs no credentials and no money.

## Move to another host

1. Copy `~/.ygg/` and, if you have one, `~/.ouroboric/`. Copy the spend journal too: without it the day's spend starts at
   zero on the new host, and the daily caps allow it a second time.
2. Set `folder:` in `~/.ygg/config.yaml` to the new work folder, or run `ygg init` after you remove the file.
3. Repeat steps 1 to 7 of the procedure.

## Files that name an operator

Scripts, documents and fixtures never name an operator or a home path.
`scripts/check-repos.sh --check operator` fails when one does.
