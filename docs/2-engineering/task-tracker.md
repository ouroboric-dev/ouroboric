---
title: Use the company's task tracker
status: accepted
date: 2026-12-24
related: [host-setup.md, ../../AGENTS.md]
style: procedure
---

# Use the company's task tracker

The company's tasks are in [Beads](https://github.com/gastownhall/beads) (`bd` 1.4.2). `scripts/beads.sh` runs `bd` and a
dashboard in containers, on a database on your machine. The database syncs with one GitHub repository.

## What goes in the tracker

The tracker is the one place for the company's tasks, for every repo of the company.

- File each new task, defect and follow-up in the tracker. Do not add an item to a backlog file.
- yggdrasil's `docs/2-engineering/backlog.md` is frozen. Its `B-nnn` items stay valid, and you still fix and close them
  there, until they are moved to the tracker.
- Do not put an operator's name, a host name, a home path or an unfixed security finding in an item. The repository is
  public.
- Close an item with the pull request that did the work, in the reason.

## Where things live

| Thing | Default | Environment variable | Config key |
| --- | --- | --- | --- |
| The shared copy, a GitHub repository | `ouroboric-dev/task-tracker` | `TRACKER_REPO` | `repository` |
| Your copy, the database | `~/.local/share/ouroboric/beads/.beads` | `TRACKER_DATA` (the folder that holds `.beads`) | `data` |
| The deploy key of this machine | `~/.ssh/task-tracker-deploy` | `TRACKER_KEY` | `key` |
| The socket of the SSH agent that holds the key | `~/.ssh/task-tracker-agent.sock` | `TRACKER_SOCKET` | `socket` |
| The port of the dashboard | `8930` | `TRACKER_PORT` | `port` |
| The name that `bd` records with a change | `agent` | `BEADS_ACTOR` | `actor` |

You can override each default in the table with its key in the config file, which git ignores, or with its environment
variable. The variable wins over the file. The file is optional, and its place is [`scripts/beads/local/`](../../scripts/beads/local/README.md).

WARNING: any process that can reach the agent's socket can push to the tracker's repository. It does not need the
passphrase. Never pass the socket to a factory sandbox or to any other container.

## Set up a machine

Requirements:

- A Linux host that passes `scripts/ygg-engine.sh check` ([host setup](host-setup.md)).
- `git`, `jq`, `python3` and the OpenSSH client tools. `curl`, only for `setup --check-host-key`.
- Administrator rights on the tracker's repository, or a person who has them.
- Optional: `gh`, logged in to your own account.

Procedure:

1. Open a terminal in the umbrella's checkout.
2. Run `scripts/beads.sh setup`.
3. Type a new passphrase when `ssh-keygen` asks for it. Do not leave it empty.
4. Type the passphrase again when `ssh-add` asks for it.
5. Read the `gh repo deploy-key add` command that the script prints.
6. Answer `y` to run it with your own `gh` login. If you do not have the rights, answer `n` and send the command and the
   `.pub` file to a person who has them.
7. Wait for the image. The first build takes some minutes.
8. Answer the question about the start at login. The default is no.
9. Read the last lines. `setup is done` means that all steps are complete. `left to do` lists the steps that are left.
10. If a step is left, do it, then run `scripts/beads.sh setup` again. It skips each step that is complete.
11. Run `scripts/beads.sh status`. It shows the agent, the image, the database, the sync check, the last sync and the dashboard.

## Use it each day

1. Find work: `scripts/beads.sh ready`.
2. Read a task: `scripts/beads.sh show ID`.
3. Start a task: `scripts/beads.sh update ID --claim`.
4. Add a task: `scripts/beads.sh create "The title"`.
5. Close a task: `scripts/beads.sh close ID`.
6. Get the changes of other machines: `scripts/beads.sh sync`.

Rules:

- When a change to the image's recipe reaches your checkout, the image of before is no longer used. A command then says
  that the image is missing. Run `scripts/beads.sh setup` to build the new one.
- Each argument that the script does not use goes to `bd`. `scripts/beads.sh help` lists the commands of `bd`.
- `setup`, `sync` and `status` are commands of the script. For the `bd` command of the same name, write `bd` first:
  `scripts/beads.sh bd status`.
- The script syncs after each command that can change the tracker. It does not sync after a command that only reads.
- `bd` cannot see your files. To send a long text, use standard input:
  `scripts/beads.sh create "The title" --body-file - < notes.md`.
- For many changes, set `TRACKER_NO_SYNC=1`, then run `scripts/beads.sh sync` one time at the end.

If a line starts with `NOT SYNCED:`, your change is safe on your machine, but it is not in the shared copy. Do what the line
says. The next sync that succeeds sends all the changes.

If a line says `the command did not run`, your change was not made. Correct the cause, then run the command again.

If a line says `the command may not have run`, the connection to the engine was lost, and the script cannot know. Look with
`scripts/beads.sh list` or `scripts/beads.sh show ID` before you run the command again, or you can make a task twice.

## If two copies disagree

Two machines can change the same task before they sync. `bd` merges most of these changes. For some it cannot, for example
when one machine deleted a task that the other machine changed. Then you see `NOT SYNCED:` with the words
`a person must decide`.

- `bd` undid the pull, and the script did not push. The copy on your machine and the copy in the repository are both intact.
- Your machine cannot sync until a person resolves this. Your later changes stay on your machine. Other machines still sync.
- `scripts/beads.sh conflicts list` shows nothing, because `bd` undid the pull.

To resolve it is a manual step with `bd` for now. The script has no command for it. One case was tested with `bd` 1.4.2 on two
test databases: one machine deleted a task, and the other machine changed it. After the task was deleted on the other
machine too, the next pull and push succeeded, and the changes of both machines to a different task were kept. That
deletion gives up the changes to the deleted task, so read it first with `scripts/beads.sh show ID`. No other case was
tested.

## Use the dashboard

CAUTION: the dashboard is read-only by default, but that is a setting of the page, not a protection. A person who can open
the page can switch it off.

1. Run `scripts/beads.sh dashboard start`.
2. Open the address that the script prints.
3. Run `scripts/beads.sh dashboard stop` when you are finished.

`dashboard start --write` lets you edit. `--port N` changes the port.

An edit in the dashboard stays on your machine until the next sync. Run `scripts/beads.sh sync` after you edit.

## After a reboot

The agent does not keep the key after a reboot. Until the agent holds the key, no command starts a container or builds the image.

1. Run `scripts/beads.sh agent start`, or answer `y` when a command asks.
2. Type the passphrase.

Without a terminal, a command does not ask. It stops with exit code 3 and prints the command to run.

### Start the agent at login

This is optional.

1. Run `scripts/beads.sh agent autostart on`. It writes one systemd user unit.
2. To remove it, run `scripts/beads.sh agent autostart off`.

The unit starts an empty agent. **You must still type the passphrase once per login.** On a system without systemd, the
command prints what to do by hand.

There are two alternatives. The script does not set them up:

- **The SSH agent of a password manager.** It unlocks the key with the password manager. Set `TRACKER_SOCKET` to its
  socket, and let that agent offer only the deploy key. Keep the `.pub` file at the path of the key with `.pub` added.
- **A hardware key.** Make the deploy key on it: `ssh-keygen -t ed25519-sk -f ~/.ssh/task-tracker-deploy`. You still load
  the key once per login, and you touch the device at each sync.

In both cases, the script compares the `.pub` file with the agent's key. It refuses an agent that holds a different key or
more than one key.

## Add a second machine

1. Do the procedure [Set up a machine](#set-up-a-machine) on the second machine.
2. Make a new key there. Do not copy the key of the first machine.

Each machine has its own deploy key, so you can revoke one and keep the others.

## If a machine is lost

1. Open the settings of the tracker's repository on GitHub, then **Deploy keys**.
2. Delete the key of that machine. Its title has the name of the machine.

No other key, machine or repository is affected. The lost machine still has its copy of the tasks.

## What a container can reach

| Container | Network | Agent's socket | Your files |
| --- | --- | --- | --- |
| A `bd` command | none | no | the database folder |
| A sync, and the first clone | yes | yes | the database folder |
| The image build | yes | no | the image recipe |
| The dashboard | an internal one with no route out; one port on `127.0.0.1` | no | the database folder |

- **The key opens one repository.** A deploy key has access to the tracker's repository only.
- **The key does not go into a container.** The script does not read it. Only `ssh-keygen` and `ssh-add` open it.
- **A sync shares one SSH connection.** The git calls of one sync container use one connection to GitHub, which makes
  a push much faster. A pull and a push are two containers, so each has its own. The connection ends with its container.
  Its socket is in the container only: not on your machine, and not in another container.
- **The host key of GitHub is pinned.** A container refuses a server with a different key. It never accepts a key at
  first use. To compare the pinned key with the one that GitHub publishes, run
  `scripts/beads.sh setup --check-host-key`.
- **Each container has limits.** A `bd` container and the dashboard have 1 CPU and 1 GB. A build has 4 CPUs and 4 GB.
- **No `bd` container runs a hook,** of `bd` or of git, or takes a git repository of the data folder, the dashboard too.
  A sync uses the image's own git and ssh settings, and git speaks SSH only.
- **A sync starts only on a data folder as `bd` and git write it.** The data folder and `.beads` have no `.git`.
  `.beads` has no link, `.env`, `redirect`, `config.local.yaml` or `config.json`. `metadata.json` names an embedded
  database. The `config.json` of the database is `{}`. Each `config` of the git cache is as git writes it. `scripts/beads.sh status` shows the result in the line
  `sync check`, and a refusal names the file, the key and what to do.
- **`config.yaml` holds only listed settings.** A sync takes `sync.remote` (the repository of the settings), and the
  settings that `scripts/beads/check_folder.py` lists. A sync takes these only as `false`:
  `export.auto`, `export.git-add`, `backup.enabled`, `backup.git-push` and `dolt.auto-push`. Each other key
  that `bd config set` writes into this file stops the sync until you remove the line.
- **A sync goes to one remote only.** The database must have one remote, `origin`, which is the repository of the
  settings. See it with `scripts/beads.sh dolt remote list`.
- **A `bd` container ends by itself.** The engine stops it after 120 seconds, also when the script was stopped. The
  first clone and a command that reads standard input have 600 seconds. The dashboard has no time limit. A command
  that the limit ended may have made its change: look with `list` or `show`.
- **No usage statistics leave the containers.** The script switches them off in `bd` and in the dashboard.

The WARNING in [Where things live](#where-things-live) applies to every container: the script mounts the socket only into the
containers that sync.

## Known limits

- `status` cannot see an edit that you make in the dashboard after a sync, or after you switch read-only off in the page.
- Two machines can change the same task before they sync. `bd` merges the changes when it can. If both changed the same
  field, the later change replaces the earlier one, and the sync prints a line that starts with `Notice:`.
- A conflict that `bd` cannot merge needs a person: see [If two copies disagree](#if-two-copies-disagree).
- The script does not start a new tracker in an empty repository. It clones one that exists.
- On a host that enforces SELinux, a container cannot use the agent's socket, so a sync fails. The script does not
  switch that protection off.
