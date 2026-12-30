---
title: A public board for the company tracker
status: proposed
date: 2026-12-30
related: [../../2-engineering/task-tracker.md, ../../4-ways-of-working/spec-driven-development.md, ../../../standards/writing.md]
style: direction
---

# A public board for the company tracker

| | |
| --- | --- |
| **Author** | an agent, asked by the founder on 2026-12-30 |
| **Within** | the company's task tracking: `scripts/beads.sh` outside the factory, the bifrost beads adapter inside it |
| **Repos** | `ouroboric`, `yggdrasil` (bifrost) |
| **Tracker** | `ou-b7s` |
| **Plan** | none yet: the spike in §7 gates it |

Each choice below is marked. **Decided** is the founder's, said in the session.
**Proposed** is the author's call, with its reason. A proposal marked "played back"
was described to the founder in the session, who did not object; it still stands
for review with this document.

## 1. Intent and why

The tracker is the one place for the company's tasks, and today only the operator's
machines can see it. The shared copy is a Dolt history under `refs/dolt/data` in a
GitHub repository, reached by SSH deploy keys, and the only view is a local
dashboard. A person outside those machines cannot follow what is being worked on.

The intent is a board on a custom domain where anyone can follow the work read-only,
and the founder is the only person who can change anything. The tracker stays the
source of truth. Local machines and factory runs keep syncing as they do today.

The founder values the tasks being public. Public reading is therefore a goal, not
a leak to be plugged. Write control is the thing to get right, and in the first
version it is minimal: one writer.

## 2. Summary

- **Decided 2026-12-30:** read-only for everyone, write for the founder only.
  Cloudflare Access, restricted to the founder's account, is the only sign-in.
- **Decided 2026-12-30:** a public DoltHub database is the first shared store.
  Cloudflare R2 through an `s3://` remote is a later swap on the same adapter
  dispatch, not the first deployment. History carries over by push and pull.
- **Decided 2026-12-30:** the current dashboard is dropped. The board is built
  fresh, against the same `bd` JSON commands the dashboard used.
- **Undecided:** the sign-in method for Cloudflare Access. GitHub was
  proposed in the session and the founder is not sold on it. This stays
  TBD until the founder picks one. It blocks only the write routes in
  step 3 of §7; the spike and the adapter do not depend on it.
- **Proposed:** the web app runs in a Cloudflare Container next to `bd`, behind
  a Worker. Workers cannot run `bd` or a Node bridge: no `child_process`, no
  filesystem. A Container can, and its disk is ephemeral, so it pulls before it
  serves and pushes after every write.

## 3. How it works

A Worker on the custom domain serves a static frontend. Public routes (board,
ready and blocked lists, detail pages) call `bd` read-only inside the Container
and are cached. No credential is ever issued to a guest, and no public route can
reach a write command.

Write routes sit behind Cloudflare Access. The Worker verifies the Access JWT
before forwarding, and passes the verified identity to the Container as the
`bd` actor. The split is at the API, not in the page: hiding a button is not
enforcement. An unauthenticated request to a write route is refused.

The Container holds one DoltHub credential. It pulls before reads and writes,
and pushes after each write. The DoltHub collaborator list stays empty except
for each local machine's own credential and the Container's. Nobody else can
push directly, so the Access check is the only write gate, and it cannot be
walked around with a direct push.

## 4. Why write control is not a DoltHub setting

DoltHub's permission model is coarse, and the design does not pretend otherwise.
A public database is readable by anyone, with or without an account. Writing
needs an account with write permission on the database. There are only two
levels: write (edit any table, merge pull requests) and admin (plus settings
and collaborators). There is no "may add this label but not change status" at
the storage layer. A write collaborator can edit anything, including by
pushing past the board.

So granular control, when it comes, lives in the board's server side: the
Worker maps the Access identity to a policy and refuses the call before `bd`
runs. The first version needs no such policy: one writer, the founder. Adding
a second writer later means a policy table in the Worker, not a storage
change, and granting write on DoltHub itself should stay rare, because it is
all or nothing. An outside contributor's honest path on DoltHub is fork and
pull request, not a direct push.

## 5. The adapter becomes remote-agnostic

Other operators may keep the current GitHub SSH setup, so the adapter gains a
dispatch instead of replacing one remote with another. The remote kind comes
from the URL scheme, and the entry gains an explicit `auth`:

- `ssh-agent`: the present behaviour. The syncing container mounts the agent
  socket and checks the fingerprint. Existing `factory.yaml` entries, which
  have no `auth` and carry a `socket`, keep working unchanged as `ssh-agent`.
- `env`: credentials come from environment variables named in the settings.
  The settings carry variable names only, never values. This covers `s3://`
  for R2.
- `creds`: a read-only mount of the Dolt credentials folder (`~/.dolt`) for
  DoltHub. The spike in §7 proved the pinned `bd` 1.4.2 pushes and pulls
  this way, and that the `DOLT_REMOTE_USER` and `DOLT_REMOTE_PASSWORD` pair
  does not authenticate: DoltHub issues keypairs, not passwords. The pinned
  `bd` has no `creds` subcommand, so the keypair is made with a `dolt` CLI
  (`dolt login`) and the mount is read-only.
- `none`: `file://` remotes for local use, with no credential at all.

Version 1 covers `git+ssh://`, `s3://` (R2), `https://doltremoteapi.dolthub.com/…`
or `dolthub://`, and `file://`. `gs://`, `az://` and `git+https` are future
transports on the same dispatch, not version 1 work. When a script needs a
newer adapter program, the adapter's interface number bumps, as it did for
the lock and the marks.

`scripts/beads.sh` grows parallel setup paths for the new remotes. The DoltHub
and R2 paths have no key and no agent steps. The SSH path is unchanged.
The pinned `bd` version (1.4.2) stays pinned until the `s3://` spike in §7
says otherwise; `bd` upgrades can be irreversible, so a backup comes first.

## 6. Migration

The migration is a move, not an add-on: all replicas must move together or
the tracker forks. Seed the DoltHub database from the current local database
with a push, then point each local machine at it, then retire the GitHub
reference as the canonical copy. The GitHub repository stays as a record until
every machine and every factory run syncs against DoltHub. History is
preserved by the push and pull themselves.

The tracker repository is public today and the DoltHub database will be
public too. Items therefore keep the existing rules: no operator names, no
home paths, no unfixed security findings. `bd` usage metrics stay off.

## 7. Order of work

1. **Spike, done 2026-12-30 (`ou-b7s.3`).** DoltHub authentication against
   the pinned `bd`: pull, authenticated edit, push, cold start. Verdict:
   a read-only credentials mount works end to end; the environment pair
   does not. Cold start uses `bd init --remote`, not init then pull.
2. Adapter dispatch and its tests, SSH path proven unchanged.
3. The web app: read-only routes first, then write routes behind Access.
4. Migrate local machines, retire deploy keys and the GitHub reference.

The `s3://` spike against `bd` 1.4.2 runs in parallel with steps 2 and 3,
not on the critical path. It decides whether R2 needs a `bd` upgrade, and it
can wait until the board is live.

## 8. Non-goals for version 1

- Granular roles: per label, per status, per action. One writer, the founder.
- Guest writes of any kind.
- A standalone Dolt server, or a projected read model (for example D1).
- Keeping the current dashboard.
- The R2 migration itself, beyond the adapter expressing it.
- Multi-operator write access. The dispatch serves other operators' read and
  sync setups; it does not give them write access to this board.

## 9. Left to the builder

UI framework and repository placement for the web app, Container size, and
pull and caching cadence. None of these change what a visitor or the founder
can do, and none of them needs a decision here.

## 10. Success criteria

A stranger opens the board, follows open, ready and in-progress work, and
makes no change. The founder signs in through Cloudflare Access and changes
the tracker from the board. Every local machine and every factory run syncs
against the DoltHub database, and no sync still depends on the retired GitHub
reference.
