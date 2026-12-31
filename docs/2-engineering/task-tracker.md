---
title: Use the company's task tracker
status: accepted
date: 2026-12-26
related: [host-setup.md, ../../AGENTS.md]
style: procedure
---

# Use the company's task tracker

The company's tasks are in [Beads](https://github.com/gastownhall/beads) (`bd` 1.4.2). `scripts/beads.sh` runs `bd` and a
dashboard in containers, on a database on your machine. The database syncs with the DoltHub database, the canonical
shared copy. The GitHub repository `ouroboric-dev/task-tracker`, the old `refs/dolt/data` store, is a retained
record: it is kept, not deleted, but no sync depends on it. The script also still speaks to a GitHub repository by
SSH, or to an S3-compatible bucket (Cloudflare R2).

`bifrost-beads`, Bifrost's adapter for beads, runs `bd` and the syncs for the script. It checks the database folder, holds
the lock and keeps the mark of an unsent change.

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
| The shared copy for `ssh` (DoltHub is canonical; GitHub is retained for this kind) | `ouroboric-dev/task-tracker` | `TRACKER_REPO` | `repository` |
| The kind of the shared copy: `ssh`, `dolthub` or `s3` | `ssh` | `TRACKER_REMOTE_KIND` | `remote_kind` |
| The shared copy, for `dolthub` or `s3` | (none) | `TRACKER_REMOTE` | `remote` |
| The folder `dolt login` writes, for `dolthub` | `~/.dolt` | `TRACKER_CREDS` | `creds` |
| The variable names for `s3` (names only, never values) | (none) | `TRACKER_REMOTE_ENV` | `remote_env` |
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
- `git`, `jq` and the OpenSSH client tools. `curl`, only for `setup --check-host-key`.
- Go and a checkout of yggdrasil with its submodules, to build `bifrost-beads`.
- A database folder that does not lie in a Git repository. `setup` refuses one that does.
- Administrator rights on the tracker's repository, or a person who has them.
- Optional: `gh`, logged in to your own account.

Procedure:

WARNING: Before you use this version of the script for the first time, update every checkout and worktree of this machine
that has `scripts/beads.sh`. An older script does not see the lock or the marks of `bifrost-beads`, so a sync of one of
them can miss a change that another made. `git worktree list` names the worktrees of a checkout. To check one, run
`grep -l BIFROST_BEADS_CMD CHECKOUT/scripts/beads.sh`: it prints the file only if the script is new enough.

1. Open a terminal in the umbrella's checkout.
2. Build `bifrost-beads` into the folder of your `ygg`, so that your shell finds it:

   ```zsh
   go build -C products/yggdrasil/integrations/bifrost -o "$(dirname "$(command -v ygg)")/bifrost-beads" ./trackers/beads/cmd/bifrost-beads
   ```

   A fresh worktree of the umbrella has an empty `products/yggdrasil`. Run the command in the umbrella's main checkout,
   or build from the folder that the script's message names.
   If you have no `ygg`, use another folder that is on your `PATH`.
3. Run `command -v bifrost-beads`. If it prints nothing, set `BIFROST_BEADS_CMD` to the program, with an absolute path.
4. Run `scripts/beads.sh setup`.
5. Type a new passphrase when `ssh-keygen` asks for it. Do not leave it empty.
6. Type the passphrase again when `ssh-add` asks for it.
7. Read the `gh repo deploy-key add` command that the script prints.
8. Answer `y` to run it with your own `gh` login. If you do not have the rights, answer `n` and send the command and the
   `.pub` file to a person who has them.
9. Wait for the image. The first build takes some minutes.
10. Answer the question about the start at login. The default is no.
11. Read the last lines. `setup is done` means that all steps are complete. `left to do` lists the steps that are left.
12. If a step is left, do it, then run `scripts/beads.sh setup` again. It skips each step that is complete.
13. Run `scripts/beads.sh status`. It shows the agent, the image, the program, the database, the sync check, the last
    sync and the dashboard. The sync check reads `not known`: `status` does not judge the database folder, because
    `bifrost-beads` checks it only when it syncs. `status` can write marks: it takes over the mark of an older script, and
    holds or releases the mark of the dashboard.

## Set up a machine for DoltHub

This is the canonical shared copy. The GitHub repository `ouroboric-dev/task-tracker` is a retained record, as in
the opening note: kept, not deleted, and no sync depends on it.

A `dolthub` remote has no key and no agent. The credential is the folder that `dolt login` writes, mounted read-only
into the syncing containers. `setup` checks that the folder exists, builds the image when it is missing, and clones
the database when there is none. It never asks GitHub, and it never makes or loads a key.

Procedure:

1. Install the `dolt` CLI and run `dolt login`. Register the keypair it makes on the DoltHub database, with write
   access. Keep the credential folder where `dolt login` put it (`~/.dolt`), or name another one.
2. In the config file, set `remote_kind` to `dolthub` and `remote` to the database's URL, for example:

   ```json
   {
     "remote_kind": "dolthub",
     "remote": "https://doltremoteapi.dolthub.com/example-org/tracker",
     "creds": "~/.dolt"
   }
   ```

   `TRACKER_REMOTE_KIND`, `TRACKER_REMOTE` and `TRACKER_CREDS` do the same, and win over the file. The `repository`,
   `key` and `socket` entries are not used on this path.
3. Build `bifrost-beads` as in [Set up a machine](#set-up-a-machine), step 2.
4. Run `scripts/beads.sh setup`. If the credential folder is not there, it says to run `dolt login` and lists the
   clone as left to do; run `dolt login` and run `setup` again.
5. Run `scripts/beads.sh status`. It shows `remote: dolthub (creds)`.

For `ygg`, add the entry with `auth: creds` and the `creds` folder, and no `socket` or `fingerprint`:

```yaml
trackers:
  - project: github.com/ouroboric-dev/yggdrasil
    kind: command
    command: bifrost-beads
    scope: /ABSOLUTE/HOME/.local/share/ouroboric/beads
    settings:
      run: container
      image: localhost/ouroboric-beads:current
      name: ouroboric-beads
      actor: agent
      remote: https://doltremoteapi.dolthub.com/example-org/tracker
      auth: creds
      creds: /ABSOLUTE/HOME/.dolt
```

For the umbrella, add the same entry again with `project: github.com/ouroboric-dev/ouroboric`.

WARNING: the `creds` folder holds the keypair that can push. It is mounted read-only, and never into a `bd` or
dashboard container: only a syncing container gets it. Keep it outside the database folder.

## Set up a machine for R2 (`s3`)

An `s3` remote (Cloudflare R2) has no key and no agent either. The credentials are environment variables, and the
config names them only: never put a value in the config file, in `factory.yaml`, or in a commit.

Procedure:

1. In the config file, set `remote_kind` to `s3`, `remote` to the bucket URL, and `remote_env` to the variable names,
   for example:

   ```json
   {
     "remote_kind": "s3",
     "remote": "s3://example-bucket/tracker",
     "remote_env": "AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY"
   }
   ```

   `TRACKER_REMOTE_KIND`, `TRACKER_REMOTE` and `TRACKER_REMOTE_ENV` do the same, and win over the file.
2. Put the values in the environment before you run the script, for example by exporting them in the shell that runs
   `scripts/beads.sh`. A sync passes only the named variables into the container; nothing else of the environment
   goes with them.
3. Build `bifrost-beads` as in [Set up a machine](#set-up-a-machine), step 2.
4. Run `scripts/beads.sh setup`. It builds the image when it is missing and clones the database when there is none.
5. Run `scripts/beads.sh status`. It shows `remote: s3 (env)`.

For `ygg`, add the entry with `auth: env` and the variable names, and no `socket` or `fingerprint`:

```yaml
trackers:
  - project: github.com/ouroboric-dev/yggdrasil
    kind: command
    command: bifrost-beads
    scope: /ABSOLUTE/HOME/.local/share/ouroboric/beads
    settings:
      run: container
      image: localhost/ouroboric-beads:current
      name: ouroboric-beads
      actor: agent
      remote: s3://example-bucket/tracker
      auth: env
      env: AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY
```

For the umbrella, add the same entry again with `project: github.com/ouroboric-dev/ouroboric`.

## Use it each day

1. Find work: `scripts/beads.sh ready`.
2. Read a task: `scripts/beads.sh show ID`.
3. Start a task: `scripts/beads.sh update ID --claim`.
4. Add a task with the `write-task` skill: `scripts/beads.sh create "The title" --type TYPE --parent PARENT --body-file - < body.md`. Then run `scripts/beads.sh lint ID` and `scripts/beads.sh dep cycles`.
5. Close a task: `scripts/beads.sh close ID`.
6. Get the changes of other machines: `scripts/beads.sh sync`.

### Work starts with a task

Search the tracker first, then find or file the item before changing anything. File new items with the `write-task`
skill, through `scripts/beads.sh` only. The stages below are the stage map in `umbrella.yaml`:

| Stage | Statuses | Transition | By |
| --- | --- | --- | --- |
| Triage | `open`, `blocked`, `deferred`, `pinned` | File the item. Leave it here until a person marks it `ready`. | Person or agent |
| Ready | `ready` | Mark `ready` with `scripts/beads.sh update ID --status ready`. Only a person does this, and never for a blocked item or an epic: `ygg` does not refuse them yet (`ou-e7q.16`, a known hole, noted here and not fixed). | Person |
| Active | `in_progress`, `hooked` | Claim the item on start: `scripts/beads.sh update ID --claim`. `ygg` takes only a `ready` item. | Agent or `ygg` |
| Review | `review` | Mark `review` with `scripts/beads.sh update ID --status review` when the pull request opens. | Agent or person |
| Done | `closed` | Close after the last merge: `scripts/beads.sh close ID --reason "..."` with the pull request link in the reason. | Person |

To give up a claimed item, release it: `scripts/beads.sh unclaim ID --reason "..."`. That clears the assignee and puts
the item back to `open`, where another agent can claim it. Only the current assignee can release its own claim;
`--force` releases another actor's claim and needs coordination first.

Rules:

- A finding on the way becomes a new item. File it, and link it to the item you are working on. Do not widen that item
  to cover it, and do not leave the finding only in a note.
- If the tracker cannot be reached and no one gave you an id, ask first. Do not start the change, and do not invent
  an id.
- Work that only a person can do is split out, never marked `ready` for an agent run. When a person must decide
  first, file a blocking `needs-human` item and make the work item depend on it. When a person must try something by
  hand, file a `by-hand` collector item for it.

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

Build `bifrost-beads` again after you update the checkout of yggdrasil. Before the script uses the program, it asks for
the number of its interface. If the program is too old or broken, the script stops before it touches anything, names the
program and prints how to build it. A change of the program that does not change the number is not noticed: the old
program then goes on as before.

If a line says `the command did not run` or `the sync did not run`, nothing was done. Correct the cause, then run the
command again.

A `bd` command has 120 seconds, or 600 seconds when it reads standard input. If a line says `the command was ended`, it
passed that time or something killed it. It may have made its change, and nothing was synced. After exit code 137 its
container may still run for up to the same time, so wait that long first. Then look with `scripts/beads.sh list` or
`scripts/beads.sh show ID`, and run `scripts/beads.sh sync`.

If a line says `the command may not have run`, the connection to the engine was lost, and the script cannot know. Look with
`scripts/beads.sh list` or `scripts/beads.sh show ID` before you run the command again, or you can make a task twice.

## Use the tracker with `ygg`

`ygg backlog` and `ygg run start --item` read the same tracker. yggdrasil and the umbrella name it in the `tracker` block
of their `umbrella.yaml`. Your `factory.yaml` says how to reach it. Without that entry, `ygg backlog` and `--item` refuse
and say what is missing, and a run without `--item` does not use the tracker.

A person makes these two statuses one time, for the whole tracker. `config set` replaces the whole list, so look first:

```zsh
scripts/beads.sh config get status.custom
scripts/beads.sh config set status.custom ready:active,review:wip
```

If the first command shows a list, do not run the second line as it is. Set the list that you saw, with `,ready:active,review:wip`
after it.

A new status needs a place in the stage map of both `umbrella.yaml` files. `ygg backlog list` does not show an item in a
status that the map does not name, and does not count it (`ou-e7q.17`).

Rules:

- Only a person marks an item `ready`. A run takes only a `ready` item.
- Do not mark a blocked item or an epic `ready`: `ygg` does not refuse them yet (`ou-e7q.16`).
- To drop an item, close it and give the reason. An item that waits for another one is freed only when that one is closed.
- `scripts/beads.sh ready` lists `open` and `ready` items. Only the `ready` ones can start a run.

Procedure, on a machine that is set up:

1. Build `ygg` and `bifrost-beads` from your checkout of yggdrasil.
2. Run `scripts/beads.sh setup`. It tags the image `localhost/ouroboric-beads:current`.
3. Read the fingerprint of the key: `ssh-keygen -lf ~/.ssh/task-tracker-deploy.pub`.
4. Add the entries below to your `factory.yaml`, which you keep outside every project. Use absolute paths: `ygg` does
   not read `~`. Keep `sandbox.engine` set, and do not set `sandbox.mounts`, which this way does not take yet.

   ```yaml
   sandbox:
     engine: unix:///run/user/1000/podman/podman.sock
   trackers:
     - project: github.com/ouroboric-dev/yggdrasil
       kind: command
       command: bifrost-beads
       scope: /ABSOLUTE/HOME/.local/share/ouroboric/beads
       settings:
         run: container
         image: localhost/ouroboric-beads:current
         name: ouroboric-beads
         actor: agent
         remote: git+ssh://git@github.com/ouroboric-dev/task-tracker.git
         socket: /ABSOLUTE/HOME/.ssh/task-tracker-agent.sock
         fingerprint: SHA256:THE_FINGERPRINT_OF_STEP_3
   ```

   For the umbrella, add the same entry again with `project: github.com/ouroboric-dev/ouroboric`. In `engine`, put your own
   number in place of `1000`: `id -u` prints it.

   WARNING: Only the adapter's sync container gets the socket. Never add it to a sandbox.
5. Start the agent: `scripts/beads.sh agent start`.
6. In the project, run `ygg backlog list --config PATH_TO_YOUR_FACTORY_YAML`.

The entry and the script use one database folder, one lock and one key.

The tag `current` moves only when `setup` runs. After the image's recipe changes, `ygg` goes on with the old image until
then. Run `setup` from your newest checkout. `scripts/beads.sh status` says when `current` is another image than the one
of your checkout. If `ygg` says that the image `localhost/ouroboric-beads:current` is missing, run `setup` too.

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

A sync can also stop with one of these lines:

- `holds another tracker`: the repository's tracker has no common history with your copy. Nothing was changed there. A
  person must decide which of the two to keep.
- `holds no tracker`: the repository has nothing to pull. Check the repository's name, in `TRACKER_REPO` or in the config
  file.

## Use the dashboard

CAUTION: the dashboard is read-only by default, but that is a setting of the page, not a protection. A person who can open
the page can switch it off.

1. Run `scripts/beads.sh dashboard start`.
2. Open the address that the script prints.
3. Run `scripts/beads.sh dashboard stop` when you are finished.

`dashboard start --write` lets you edit. `--port N` changes the port.

An edit in the dashboard stays on your machine until the next sync. While a dashboard that can edit runs, `status` says
that changes may not be sent. Stop the dashboard, then run `scripts/beads.sh sync`.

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
- **A sync starts only on a data folder as `bd` and git write it.** `bifrost-beads` checks the folder before each pull
  and push. A refusal names the file and what to do. The
  [page on beads in yggdrasil](https://github.com/ouroboric-dev/yggdrasil/blob/main/docs/3-using/how-to/use-beads-as-a-tracker.md)
  lists each message.
- **A sync goes to one remote only.** The database must have one remote, `origin`, which is the repository of the
  settings. See it with `scripts/beads.sh dolt remote list`.
- **Time limits.** A pull and a push have 60 seconds each, and the engine stops the first clone after 600 seconds. A
  `bd` command has no network and no agent's socket, and it has 120 seconds, or 600 when it reads standard input.
- **No usage statistics leave the containers.** The script switches them off in `bd` and in the dashboard.

The WARNING in [Where things live](#where-things-live) applies to every container: the script mounts the socket only into the
containers that sync.

## Known limits

- `status` cannot see an edit that you make in the dashboard after you switch read-only off in the page.
- `status` cannot say if the next sync accepts the database folder.
- Two machines can change the same task before they sync. `bd` merges the changes when it can. If both changed the same
  field, the later change replaces the earlier one, and the sync prints a line that starts with `Notice:`.
- A conflict that `bd` cannot merge needs a person: see [If two copies disagree](#if-two-copies-disagree).
- The script does not start a new tracker in an empty repository. It clones one that exists.
- On a host that enforces SELinux, a container cannot use the agent's socket, so a sync fails. The script does not
  switch that protection off.
