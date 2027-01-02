---
title: "Split the trackers: GitHub Issues for planning, Beads local for agents"
status: draft
date: 2027-01-02
related: [../../2-engineering/task-tracker.md, ../../../AGENTS.md]
style: direction
---

# Split the trackers: GitHub Issues for planning, Beads local for agents

| | |
| --- | --- |
| **Author** | Agent, asked by the founder on 2027-01-02 |
| **Within** | the company level: the task tracker, the public board, and the software factory |
| **Engineering specs** | none here: each piece below gets its own work when it starts |
| **Process** | tier 3, [spec-driven development](../../4-ways-of-working/spec-driven-development.md) |

## 1. Bottom line

The company will plan in GitHub Issues and let agents execute in Beads. Beads stays
local-first, with sync that behaves like Git, not like a live database. The public
board is read-only until the architecture changes. The rules that still name Beads
as the one company tracker are deferred, not rewritten here.

## 2. What the research found

**Decided 2027-01-02:** the board is treated as read-only until the architecture
changes. The write path is not a storage bug. A human's click currently pays for
an agent-oriented sync protocol: pull, local commit, push, then a pull again on
the next read, plus a fresh-disk container start.

- Beads is a distributed graph issue tracker for AI agents, built as persistent
  memory for coding agents. Its sync is git-like: a local Dolt database moves
  between machines with `bd dolt pull` and `bd dolt push`. Embedded mode is
  single-writer and file-locked. A push is rejected as non-fast-forward when
  another clone has pushed first. DoltHub is one remote type, not a server.
  ([Beads README](https://github.com/gastownhall/beads);
  [sync concepts](https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md))
- Locally measured, an uncached `GET /api/issues` took 8.2 seconds and returned
  370 KB for 247 issues. Three `bd` process spawns cost about 0.1 seconds in
  total, so the seconds are sync and cold starts, not the CLI.
- R2 and KV are ruled out as primary issue stores. R2 is object storage with no
  SQL, joins or transactions. KV is eventually consistent, up to 60 seconds or
  more, with no queries. ([Cloudflare storage options](https://developers.cloudflare.com/workers/platform/storage-options/))
- Replacing Beads with a custom store would rebuild its dependency graph, leases,
  gates and history. A read model in D1 or a Durable Object would be the cheaper
  fix if the board stays a writer. This design avoids that question: the board
  stops writing.

## 3. The split

**Decided 2027-01-02:** GitHub Issues and Projects is the human tracker for
starters. Planning, priorities, milestones and delivery status live there.

- Epics are issue type `Epic` with native sub-issues. Sequencing uses native
  blocked-by dependencies. Issue types are defined once at the organisation
  level. `gh` 2.94 and later sets `--type`, `--parent`, `--blocked-by` and
  `--blocking` from the terminal. ([GitHub issue dependencies](https://github.com/blog/2025-08-21-dependencies-on-issues/);
  [sub-issues](https://docs.github.com/en/issues/tracking-your-work-with-issues/learning-about-issues/about-issues))
- Projects are views over issues, not the owner of them. One organisation-level
  Project holds the board and roadmap views.
- GitHub Issues has no Gantt chart, no scheduling, and no true epic entity.
  Those limits are accepted for starters. The approaches in §5 cover what
  replaces it when they bite.

**Decided 2027-01-02:** Beads is the agent execution tracker. The software
factory breaks a human item down into Beads work.

- A lane is one epic in Beads, worked by agents in parallel, with claims
  coordinating who takes what.
- Work happens locally first. Sync is push-mostly and eventual: push to keep
  the remote up to date, pull when the lane needs the remote state. The flow
  follows Git, not an online system with dedicated storage.
- The remote copy is a coordination and archive point. It is not a live
  database humans read and write through a board.
- Humans do not file, claim or close Beads items through the board. The board
  is a read-only window while this split takes hold.
- Decomposition is an agent skill, human-triggered. One GitHub issue, a
  sub-issue under an epic, becomes one Beads epic, a lane. The skill maps
  type, labels, milestone, parent and blocked-by onto Beads, and writes the
  backlinks in §4. Re-running it on an issue that already has a lane changes
  nothing. Nothing runs automatically on issue creation, and there is no
  daemon between the two trackers.
- The ready signal is the organisation Project's Status field, set to `Ready`
  only by a person. The factory refuses items blocked by an open item and
  refuses epics, as the Beads rule already does.
- The Beads remote stays one shared copy, as today. A lane pulls when it
  starts and pushes when it completes. Sync conflicts are resolved by a
  person, as `task-tracker.md` already describes.

## 4. The link between the two

No sync engine. The two trackers do not mirror each other.

- A Beads epic names the GitHub issue it implements, by URL.
- A GitHub issue names the Beads epic that implements it, by id, when one exists.
- Delivery status is set in GitHub Issues. Execution state is set in Beads.
  When they disagree, GitHub Issues is what a human reads, and Beads is what
  an agent resumes from.
- A merged pull request closes its GitHub issue with a closing keyword, as
  today. The Project Status moves with the lane, set by a person or by the
  decomposition skill when the lane completes.

## 5. Approaches considered

| Approach | What it gives | What it costs | Decision |
| --- | --- | --- | --- |
| GitHub Issues and Projects | Planning, hierarchy, dependencies, PR-linked closing, zero operations | No Gantt, no scheduling, no true epic entity | **Picked, for starters.** |
| Self-host Plane | Linear-like UX, cycles, docs, on our infrastructure | About ten services to operate: backups, upgrades, mail, one host | Next, if GitHub Issues planning pain appears. |
| Self-host OpenProject | Jira-shaped planning, Gantt, governance, time tracking | Heavier, dated UX, assumes a process exists | Only if planning becomes Gantt or portfolio-shaped. |
| Build our own tracker | Full control, fits the existing Cloudflare stack | A product to own forever: auth, cycles, search, notifications, imports | Last resort, not a plan. |

## 6. What does not change yet

These are deferred to separate work, on purpose.

- `AGENTS.md` invariant 10 still names Beads as the tracker for every repo.
  It is true today. Revising it waits for this split to be in use.
- `docs/2-engineering/task-tracker.md` still describes the DoltHub shared copy
  as canonical. It is revised when the Beads flow in §3 is in use.
- Enforcing read-only in the board code is separate work. This doc records the
  decision; it does not change the board. The board keeps reading Beads
  execution state until a later architecture change points it elsewhere.
  Disabling its writes is the first follow-on.
- Existing Beads items are not migrated to GitHub Issues. New planning work
  starts in GitHub Issues.

## 7. Calls left to the builder

Settled here as calls, not decisions. Change them when the first pilot shows
they are wrong.

- Where planning issues live. Issues in the repo they affect, epics in the
  umbrella, one organisation-level Project. Sub-issues and blocked-by
  dependencies work across repos, so a cross-repo epic keeps one parent.
- The issue-type taxonomy. `Epic`, `Task`, `Bug`, `Feature`. Confirm before
  the types are set at the organisation level, because changing them later
  touches the factory's type mapping.
- Who marks work ready. Only a person sets the Project Status to `Ready`.
  The factory refuses blocked items and epics, as in §3.

## 8. Success criteria

- A reader can say, without asking, where planning happens and where agent
  execution happens.
- The factory decomposes a GitHub issue into a Beads lane without a sync
  engine between them.
- No human writes to Beads through the board, and the board's slow writes
  stop mattering because it no longer writes.
