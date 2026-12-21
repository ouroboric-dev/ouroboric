---
title: Tasks for the native Linux host
status: accepted
date: 2026-12-21
related: [proposal.md, delta.md]
style: spec
---

# Native Linux host implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or
> superpowers:executing-plans to implement this plan task by task.

**Goal:** the umbrella's scripts run on a native Linux host with rootless Podman, and every setting has one
place and one first-run command, `ygg init`.

**Architecture:** two sourced helpers in `scripts/lib/` hold what many scripts share: the home folders and the
work-folder resolver, and the clipboard. Yggdrasil's own config paths move under `~/.ygg` in a separate pull
request first. The umbrella's tests use fakes, so they do not wait for it; the real run does.

**Tech stack:** Bash, Python 3, Go (Odin), rootless Podman. **Spec:** [proposal.md](proposal.md),
[delta.md](delta.md).

## Global constraints

- No distribution's package manager or package names. The engine check stays rootless.
- Each change starts with a failing test (`scripts/tests/<script>.test.sh`, or Go tests in Odin). A test never
  calls a real engine and never reads the real home folder: it sets `HOME`, `YGG_HOME` and `OUROBORIC_HOME`.
- Update the script's header and its `AGENTS.md` row in the same task.
- Stage files by path. Work on a branch and open each pull request with `scripts/pr-open.sh`.
- No operator names or home paths in any file.
- Commit messages end with the attribution line of the session.
- Order of merges: Y-T01, then Y-T02, then Y-T03, then the umbrella's N tasks. N-T09 needs all of them.

## Review focus

1. A kit config from yggdrasil that still has `mounts:` (flow or block style): all of it goes, the rest of
   `sandbox:` stays. Test in N-T02.
2. `config.yaml` with a quoted value, a trailing comment, or a path with a space: the folder is read right. A
   relative path or a `~` path is refused. Test in N-T03.
3. `wl-copy` stays in the background and holds the pipe: the script must still end. Test in N-T06.
4. Two CDI specs, a current one in `/var/run/cdi` and a stale one in `/etc/cdi`: the check passes. Test in N-T05.
5. `sudo` cannot ask for a password (no terminal): `setup` exits 1 and prints the command. Test in N-T05.
6. `YGG_HOME` empty or relative: the script stops with a message, and does not fall back to `$HOME/.ygg`. Test in
   N-T03.

## Tasks in yggdrasil

### Y-T01: Odin reads `~/.ygg`, and `ygg init`

**Files:** `engine/odin/internal/workspace/dir.go`, `engine/odin/internal/tracker/projects.go`,
`engine/odin/internal/cli/board.go`, `engine/odin/internal/cli/models.go`, the tests beside them.

**Interfaces:** produces `workspace.ConfigDir() (string, error)`: `$YGG_HOME` when it is absolute, else
`$HOME/.ygg` when `$HOME` is absolute, else an error that names `YGG_HOME`. The workspaces list, the dashboard
key and index, the projects list (`projects.yaml`) and the default model list (`models.yaml`) are files of that
folder.

- [ ] Failing tests: the folder with `YGG_HOME` set, with only `HOME` set, with a relative `YGG_HOME` (an error,
  no fallback), and with `XDG_CONFIG_HOME` set (it has no effect). One test each for the projects list and the
  model list default.
- [ ] Failing tests for `ygg init [--folder DIR] [--engine URL] [--yes]`, with a fake `podman` that prints a
  socket for `podman info --format '{{.Host.RemoteSocket.Path}}'`: it writes nothing before the answer; a "no"
  leaves no file; "yes" makes the folder, `$YGG_HOME/config.yaml` (`folder: <path>`) and a `factory.yaml` of
  `sandbox:\n  engine: unix://<socket>` in it, and both homes with mode 700; a second run changes nothing and says
  so; with no socket found it asks for one and refuses an empty answer; a relative folder is refused. `ygg init`
  never overwrites a file, never prints a credential, and does not start the Podman socket.
- [ ] Implement. Remove every read of `XDG_CONFIG_HOME` and of `~/.config` that the tests above name. Update the
  `--projects` and `--config` help texts.
- [ ] Run the whole suite and pre-commit of the leaf. Commit. Open the pull request.

### Y-T02: yggdrasil's docs and pin

- [ ] Update every living how-to under `docs/3-using/` that names `~/.config/ygg`, `~/.config/ouroboric` or
  `~/ygg-it`. Dated design docs, specs and plans stay as they are.
- [ ] Move the pin of `engine/odin` in yggdrasil to Y-T01's merge commit. Open the pull request.

### Y-T03: the umbrella's pin

- [ ] Move `products/yggdrasil` to the commit of Y-T02's merge. One commit, one pull request.

## Tasks in the umbrella

### N-T01: find why the HUP checks of `ygg-proof-run.test.sh` fail

**Files:** `scripts/ygg-proof-run.sh`, `scripts/tests/ygg-proof-run.test.sh`.

- [ ] Run `bash scripts/tests/ygg-proof-run.test.sh`. On a native host 12 checks fail; the first is "HUP to the
  group". `SIGHUP` is not ignored in the shell.
- [ ] Find the root cause with superpowers:systematic-debugging. Fix the script or the test, whichever is wrong.
  No check may be removed or weakened.
- [ ] Run the test again: every line is `ok`. Commit.

### N-T02: no bind mount

**Files:**

- Create: `scripts/lib/ygg-config.sh` (the `ygg_strip_mounts` helper), `scripts/tests/ygg-config.test.sh`
- Modify: `scripts/ygg-engine.sh`, every script that `grep -l YGG_BIND scripts/*.sh` names,
  `scripts/testdata/proof/factory.proof.example.yaml`, `scripts/testdata/models/models.example.yaml`

**Interfaces:** produces `ygg_strip_mounts FILE`: it removes the `mounts:` key and its deeper-indented lines, in
place, and leaves every other line as it was.

- [ ] Failing test `ygg-config.test.sh`: flow entries, two entries, block entries, no `mounts:`, `mounts:` last
  in the file, a comment after the key. Each compares the whole file.
- [ ] Failing tests in `ygg-engine.test.sh`: "check passes with no mount at all" (`YGG_BIND` unset, no fake
  `mountpoint`), and "a missing socket names `systemctl --user start podman.socket`".
- [ ] Failing tests in the other suites: the generated `factory.yaml` has no `mounts` and no `/mnt/wsl`; a work
  folder with a space passes; `--suite-engine` is a usage error.
- [ ] Implement. Remove `YGG_BIND`, `mountpoint`, `eng()`, `@BIND@`, the mounts of `@FOLDER@` and
  `--suite-engine`. A script that copies a kit config calls `ygg_strip_mounts`.
- [ ] `grep -rn 'YGG_BIND\|/mnt/wsl\|mountpoint' scripts` finds nothing but `ygg-gpu*`. Touched tests pass.
  Commit.

### N-T03: the homes and the folder resolver

**Files:** create `scripts/lib/ygg-home.sh`, `scripts/tests/ygg-home.test.sh`.

**Interfaces:** produces, in `ygg-home.sh`:

- `ygg_home` prints `$YGG_HOME`, else `$HOME/.ygg`. `ouroboric_home` prints `$OUROBORIC_HOME`, else
  `$HOME/.ouroboric`. Each stops (exit 2, message names the variable) when the result is not absolute.
- `ygg_folder [FLAG_VALUE]` prints the work folder: `FLAG_VALUE`, else `$YGG_FOLDER`, else `folder:` of
  `$(ygg_home)/config.yaml`. With none it exits 2 with a message that names `ygg init`. A value that is not
  absolute is refused.

- [ ] Failing tests: each source in order; a quoted value, a trailing comment and a path with a space; relative
  and `~` values refused; no source gives exit 2 and the init message; a relative `YGG_HOME` stops.
- [ ] Implement. Tests pass. Commit.

### N-T04: every script uses the resolver

**Files:** the 24 scripts that `grep -l 'ygg-it' scripts/*.sh scripts/*.py` names, `scripts/as-bot.sh`,
`scripts/create-pr-bot.sh`, and their tests.

- [ ] Failing tests: with no config and no flag, each script stops with a message that names `ygg init` (one test per script
  that has a `--folder`); `YGG_FOLDER` and `config.yaml` are read; the credentials file defaults to
  `$(ygg_home)/factory.env`, the model list to `$(ygg_home)/models.yaml`, and the bot key folder to
  `$(ouroboric_home)/pr-bot` (`PR_BOT_DIR` still wins).
- [ ] Implement. Replace each default `$HOME/ygg-it` with `ygg_folder "$flag"` after the flags are parsed.
  `backlog-brief.py` takes the folder from its caller. The tests set `HOME`, `YGG_HOME` and `OUROBORIC_HOME` to
  folders of their own.
- [ ] `grep -rn 'ygg-it\|\.config/ouroboric\|\.config/ygg\|XDG_CONFIG_HOME' scripts` finds only test data and
  `ygg-reviewer-bench.sh`'s own empty XDG folders. Touched tests pass. Commit.

### N-T05: GPU without WSL

**Files:** `scripts/ygg-gpu.sh`, `scripts/ygg-models.sh`, `scripts/tests/ygg-gpu.test.sh` (rewritten),
`scripts/tests/ygg-models.test.sh`.

**Interfaces:** `ygg-gpu.sh setup|check [--folder DIR]`. The exit codes and the `gpu: <name> <memory>` line stay.
`YGG_GPU_TOOLKIT` is the minimum version (1.20.1). `YGG_CDI_DIRS` (default `/var/run/cdi:/etc/cdi`) is for
tests: the first directory that holds `nvidia.yaml` is the effective spec.

- [ ] Failing tests, with fake `nvidia-ctk`, `sudo` and engine script:
  - no `nvidia-ctk`, or version 1.19.0: exit 3, `missing: toolkit`, and the URL
    `https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html`;
  - no spec: exit 3, `missing: spec`;
  - a `hostPath:` that does not exist: exit 3, `missing: stale spec`;
  - current in the first directory, stale in the second: exit 0;
  - `setup` calls `sudo nvidia-ctk cdi generate --output=<effective spec, else /etc/cdi/nvidia.yaml>` once, and
    not when the spec is current;
  - `sudo` fails: exit 1 and the command is printed;
  - engine down: exit 2, and nothing is generated.
- [ ] Failing test in `ygg-models.test.sh`: `start` with a stale spec exits non-zero, names `ygg-gpu.sh setup`,
  and starts nothing.
- [ ] Implement. Remove `--machine`, `wsl.exe`, `dnf` and the machine lookup. Tests pass. Commit.

### N-T06: clipboard

**Files:** create `scripts/lib/clipboard.sh`; modify `ygg-evidence.sh`, `ygg-smoke-real.sh`,
`ygg-smoke-grade.sh`, `ygg-proof-run.sh` and their tests.

**Interfaces:** produces `ygg_clip_name` (prints `wl-copy` when `WAYLAND_DISPLAY` is set and it is on `PATH`,
else `xclip` when `DISPLAY` is set and it is on `PATH`, else returns 1) and `ygg_clip` (copies stdin; its output
goes to `/dev/null`, so a background copy holds no pipe).

- [ ] Failing tests: each tool is picked; neither gives the message "--clip needs wl-copy or xclip" and exit 0; a
  fake `wl-copy` that leaves a `sleep 30` child does not delay the script.
- [ ] Implement, and replace every `clip.exe`. Tests pass. Commit.

### N-T07: words and host requirements

**Files:** create `docs/2-engineering/host-setup.md`; modify `AGENTS.md` and leftover messages and comments.

- [ ] Write the how-to per `standards/writing.md`: where the settings live (the table of the proposal), first run
  with `ygg init`, and the requirements: rootless Podman with its user socket, subuid and subgid,
  cgroup delegation of `memory` and `pids`, a Compose provider (`podman-compose` 1.6.0), Docker Compose for the
  starter smoke, Go (the `go.work` version), Node with the devcontainer CLI 0.89.0 in `<work folder>/dc`, uv,
  git, gh, jq, `oasdiff` 1.33.0, pre-commit, and the NVIDIA toolkit 1.20.1 or later. Read each version from the
  file that pins it. No package names.
- [ ] `grep -rniE 'wsl|podman machine|clip\.exe|windows|ygg-it' scripts AGENTS.md` finds only historical test
  data. Update the `AGENTS.md` rows for the scripts changed above.
- [ ] Run every `scripts/tests/*.test.sh`, `pre-commit run --all-files` and
  `scripts/check-repos.sh --check operator`. Report any that could not run and why. Commit.

### N-T08: the umbrella's pull request

- [ ] Open the umbrella's pull request with `scripts/pr-open.sh`, with the output of N-T07's runs in the body.

### N-T09: proof on the host

- [ ] After Y-T03 merges: `scripts/ygg-build.sh`, then `ygg init`, `scripts/ygg-engine.sh check`,
  `scripts/ygg-gpu.sh check`, `scripts/ygg-smoke-pi.sh --build` and `scripts/ygg-smoke-giveup.sh`. No
  credentials, no money.
- [ ] Put the results in the pull request. A failure in yggdrasil's code is reported, not fixed here.

N-T09 needs the operator: the tools installed and the NVIDIA toolkit. Opening any pull request needs the bot
key, or the operator pushes the branch.
