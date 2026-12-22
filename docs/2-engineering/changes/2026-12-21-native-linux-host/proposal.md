---
title: The umbrella's scripts run on a native Linux host, with one place for their config
status: accepted
date: 2026-12-21
related: [delta.md, tasks.md, ../../../4-ways-of-working/spec-driven-development.md]
style: direction
---

# Change proposal: a native Linux host, and one place for the config

## Bottom line

The real-engine scripts assume a rootless Podman machine under WSL2, and they pick the operator's folders, key
folders and credentials file without asking. On native Linux the engine check refuses to pass and the GPU script
refuses to run. A new user also has to read script headers to learn where anything lives.

This change makes native Linux the one supported host, for any distribution, and gives the settings one place
and one first-run command.

## Goals and limits

- **Goal:** every script that needs an engine, a GPU or the clipboard works on a native Linux host with rootless
  Podman.
- **Goal:** a new user chooses the work folder, and no script guesses a path that holds their keys or runs.
- **Not a goal:** WSL2 and macOS support. WSL2 support is removed.
- **Not allowed:** a distribution's package manager or package names in a script; a weaker engine check (rootless
  stays required); a config file that is committed.
- **Outside this change:** the Harbor benchmark script and the example configs of Odin's smoke kits (yggdrasil),
  and `scripts/orgs/local/`.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **A. Native Linux only** (chosen) | The least code. WSL2 users lose support. |
| B. Detect and support both | Keeps WSL2, in paths that nobody here can test. |
| C. No code change: make the WSL bind mount by hand | Quick, but the GPU setup stays broken and the mount is lost at each reboot. |

For the config, three layouts were weighed:

| Layout | Trade-off |
| --- | --- |
| **Two user roots, split by who reads the file** (chosen) | `ygg` works without the umbrella; the company-only key is apart. |
| Everything under `~/.ouroboric`, `ygg` nested inside it | A `ygg`-only user keeps settings in a folder named after a company they may not know. |
| Scripts first, `ygg`'s own files later | Smaller, but two layouts live side by side until the follow-up. |

**Decided** (the founder, 2026-12-21): native Linux only, with no code specific to one distribution; the two roots;
the move of `ygg`'s own files in this change; no new repo-level config; a first-run command, `ygg init`.

**Proposed** (the author's call, which stands for review): `ygg init` lives in the binary only, with no second
script in the umbrella, so there is one implementation and a user without the umbrella has it too.

## Where things live

| Level | Where | Holds |
| --- | --- | --- |
| user | `~/.ygg/` (`YGG_HOME`) | `config.yaml`, the model list `models.yaml`, the credentials file `factory.env`, the workspaces, the dashboard key and index, the projects list |
| user | `~/.ouroboric/` (`OUROBORIC_HOME`) | the PR bot's key (`pr-bot/`) |
| repo | `.ouroboric/` | Ouroboric's checks. Committed, guarded by the Hvergelmir baseline, and unchanged |

The work folder (runs, model weights, grading suites) is data. It is never inside either root; `config.yaml` points
at it. The XDG variables are no longer read for settings; Odin's spend journal (state, not a setting) stays in `XDG_STATE_HOME`. There is no fallback to the old `~/.config` paths.

## What changes

1. **No bind mount.** The engine sees the host's files at their own paths. The scripts drop `YGG_BIND`, the
   `mountpoint` check and the `mounts:` lines they write or copy into a run's config. `--suite-engine` of
   `ygg-smoke-grade.sh` goes too. Yggdrasil keeps its optional `sandbox.mounts`.
2. **GPU without WSL.** `ygg-gpu.sh check` reports a missing NVIDIA container toolkit (with a link to NVIDIA's
   install guide), a missing CDI spec or a stale one, then runs the CUDA container. `setup` only generates the
   spec, with `sudo nvidia-ctk cdi generate`; it installs nothing. The pinned toolkit version becomes a minimum,
   1.20.1. `--machine` goes. `ygg-models.sh` no longer sets up a stale spec by itself: it prints the command.
3. **One config file, one first-run command.** `~/.ygg/config.yaml` holds `folder:`, the absolute path of the work
   folder. `ygg init` (a command of the binary, in Odin) asks for it, shows the Podman socket it found and waits for a yes,
   creates the folder and a starter `factory.yaml` that names the socket, and writes the file. Nothing is written before an
   answer, and an existing file or `factory.yaml` is never overwritten. Every script that used `$HOME/ygg-it`
   resolves the folder in this order: `--folder`, then `YGG_FOLDER`, then `config.yaml`, then a stop that names
   `ygg init`. The engine stays in `factory.yaml`, the one file that names it.
4. **`ygg`'s own files move** (in yggdrasil, its own pull request): the workspaces, key and index, the projects
   list and the default model list read `~/.ygg/`; `as-bot.sh` reads `~/.ouroboric/pr-bot`.
5. **Clipboard.** `--clip` uses `wl-copy` or `xclip`, and says when neither is there.
6. **Words and requirements.** Messages, headers, the model list example and `AGENTS.md` stop naming WSL, the
   Podman machine and `~/ygg-it`. One how-to lists the tools a host needs and their versions, with no package
   names.

## Proof

- Each script change starts with a failing test in `scripts/tests/`. The fakes for `wsl.exe` and `mountpoint` go.
- On a real host: `ygg init`, `ygg-engine.sh check`, `ygg-gpu.sh check`, then `ygg-smoke-pi.sh` and one
  scripted loop smoke. None of them needs credentials or money.

## Risks

- The sandbox firewall and the compose setup have not run on a native host. A smoke run can find work in
  yggdrasil, which is then a separate change.
- A run of the new scripts needs a `ygg` built from the moved paths, so the yggdrasil pull request must merge and
  the pin move first.
- A user who restores old files must put them in the new places by hand.
