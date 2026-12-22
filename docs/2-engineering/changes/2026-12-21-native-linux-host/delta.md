---
title: Delta for the native Linux host
status: accepted
date: 2026-12-21
related: [proposal.md, tasks.md]
style: spec
---

# Delta: the umbrella's scripts run on a native Linux host

The umbrella has no living spec yet. This delta lists the behaviour that changes.

## Added

- A script that needs the work folder MUST resolve it from `--folder`, then `YGG_FOLDER`, then `folder:` in
  `$YGG_HOME/config.yaml`. With none, it MUST stop with exit 2 and name `ygg init`. It MUST NOT
  guess a path.
- `folder:` MUST be an absolute path. A relative one, or one that starts with `~`, is refused.
- `ygg init` MUST write nothing before the operator has answered. It MUST NOT overwrite an existing
  `config.yaml` or `factory.yaml`.
- `YGG_HOME` (default `~/.ygg`) and `OUROBORIC_HOME` (default `~/.ouroboric`) MUST be absolute, or the script
  stops. The XDG variables MUST NOT be read for settings. The one exception is Odin's spend journal (the day budget), which stays in `XDG_STATE_HOME`: it is state, not a setting.
- A script that writes or copies a run config MUST leave out `sandbox.mounts`.
- `ygg-gpu.sh check` MUST report `missing: toolkit` for a toolkit that is absent or older than the minimum.
- `--clip` MUST work with `wl-copy` or `xclip`. With neither, the script MUST say so and continue.

## Modified

- The engine check MUST pass on a rootless engine with the pinned devcontainer CLI. No mount is required.
- A CDI spec is stale when it names a host file that does not exist.
- `ygg-gpu.sh setup` MUST NOT install a package. It only generates the CDI spec.
- `ygg-models.sh start` MUST NOT set up a stale spec. It MUST stop and print the command.
- The default model list is `$YGG_HOME/models.yaml`, the credentials file `$YGG_HOME/factory.env`, and the bot key
  folder `$OUROBORIC_HOME/pr-bot`.
- In yggdrasil, the workspaces, the dashboard key and index and the projects list live under `$YGG_HOME`.

## Removed

- WSL2 support, `YGG_BIND`, `ygg-gpu.sh --machine` and `ygg-smoke-grade.sh --suite-engine`.
- Every default of `$HOME/ygg-it` and every read of `~/.config/ygg` and `~/.config/ouroboric`.
