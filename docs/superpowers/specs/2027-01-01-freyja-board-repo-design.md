---
title: Freyja — the board as a standalone product repo
status: draft
date: 2027-01-01
related: [../../../board/api-contract.md, ../../7-branding/story/naming-and-mythology.md]
style: design
---

# Freyja — the board as a standalone product repo

## Intent

The board (React UI, Worker, and bridge Container) is a standalone
product, not a folder of the umbrella. It gets its own repository,
`ouroboric-dev/freyja`, as a submodule at `products/freyja`, so it
deploys and releases independently of the umbrella and the factory.
Its deployment — by hand first, then automated on merge — moves
under a new epic of its own.

## Goals

- `products/freyja` is a submodule of the umbrella, bound by the
  layer above it (`ouroboric-dev/ouroboric`).
- The board lives only in `freyja`; `board/` is gone from the
  umbrella.
- A new epic holds both deployment items (`ou-9s6.3` by hand and
  `ou-9s6.8` automated) and the work that deployment depends on.
- `Freyja` is recorded in the naming record with its reason.

## Non-goals

- No live deploy in this work (that is `ou-9s6.3`, by hand).
- No API contract, Worker or bridge behaviour changes.
- No preview deployments, no change to the 30 second Worker read
  cache.
- No preservation of the board's 13-commit history in the umbrella
  (decided: fresh history; see Approaches).
- The umbrella's `.impeccable/records/` and `judged/` tags stay in
  the umbrella; they record the UI work, not the product repo.

## Constraints

- Creating a repository is founder-only: `scripts/new-repo.sh`
  needs the org admin token. The pr-bot cannot create repos.
- Pushes go through `scripts/as-bot.sh` only; pull requests open
  through `scripts/pr-open.sh`.
- The board's Container builds from the `bd` base image, which
  `scripts/beads.sh setup` builds from Yggdrasil's dashboard.
  A standalone `freyja` cannot depend on a local umbrella build,
  so the base image must be published to a registry (GHCR) and
  named in `wrangler.toml`'s `build_vars`.
- Naming rules (`docs/7-branding/story/naming-and-mythology.md`):
  a name is earned by a separately versioned module with its own
  interface (a dedicated repo qualifies); the myth must explain
  the job in one sentence; ASCII only in repos; check collisions
  before adopting. Realm leaves are `<realm>-<flavor>`; a product
  crossing domains (Midgard frontend, Helheim backend, Niflheim
  deploy) takes a myth name, not a realm name.

## Approaches

### Moving the code

1. **Fresh history (decided).** The founder runs
   `scripts/new-repo.sh --org ouroboric-dev --parent
   ouroboric-dev/ouroboric freyja "<description>"` (first commit:
   README, licences, base CI). The agent copies the `board/` tree
   into `freyja` on a branch as one commit, pushes through
   `as-bot.sh`, and opens a `freyja` PR (never a direct push to
   its `main`). A second, umbrella PR then adds `products/freyja`
   as a submodule — `git submodule add` checked out at the exact
   pushed commit — and deletes `board/`.
   Simplest, no history tooling, and the 13 commits are
   recoverable from the umbrella's history if ever needed.
   Cost: `freyja`'s own history starts at the move.
2. **History extraction with `git filter-repo`.** Clone the
   umbrella, extract `--path board/`, push the rewritten history
   to `freyja`. Preserves messages and dates; rewrites every
   commit hash. Rejected: tooling the tree does not already use,
   for history nobody has asked to keep.
3. **`git subtree split --prefix=board`.** Same result as 2,
   slower and with messier metadata. Rejected for the same
   reason.

### The epic

1. **New top-level epic (decided).** A new epic, like `ou-9s6`,
   takes `ou-9s6.3` and `ou-9s6.8` under it by reparenting.
   `ou-9s6.8` keeps its `blocked-by: ou-9s6.3` link. New children:
   the repo move (blocks both deploy items, since they deploy
   from `freyja`, not `board/`), and publishing the `bd` base
   image to GHCR (blocks `ou-9s6.8`, which needs a registry
   image, not a local build).
2. **Keep the deploy items under `ou-9s6`.** Rejected: the
   founder asked for both deployments on the new epic.

## Decided

- **2027-01-01 (founder):** the repo is a submodule at
  `products/freyja`; the name is not `board`.
- **2027-01-01 (founder):** the name is **Freyja** — the goddess
  who practises seiðr, seeing what is hidden. The board brings
  hidden work into the open. Collision screening (2027-01-01,
  web search, not a clearance search): npm `freyja` is a React
  styles library, PyPI and Docker Hub names exist; no
  software mark found for Freyja in the board's domain. Like
  `Odin` and `Yggdrasil`, the name is common and taken
  everywhere, and works under the `ouroboric-dev` umbrella.
- **2027-01-01 (founder):** fresh history, not a history
  extraction.
- **2027-01-01 (founder):** both `ou-9s6.3` and `ou-9s6.8`
  move under the new epic.

## The work, in order

1. Founder: `scripts/new-repo.sh --parent ouroboric-dev/ouroboric
   freyja "…"`, then add the repo to the pr-bot as the script's
   after-create message says.
2. Agent: copy `board/` into `freyja` on a branch as one commit
   and open the `freyja` PR. Re-rooting is a no-op for paths:
   `wrangler.toml.example` already names `./ui-react/dist`,
   `./worker/src/entry.ts` and `./container/Containerfile`
   relative to `board/`. Only prose that prefixes `board/`
   changes. The Container mechanism is settled by `ou-9s6.11`:
   the copied `[[containers]]` config and `build_vars` GHCR
   example deploy as-is, once the base image is published.
3. Agent: umbrella PR adding the `products/freyja` submodule at
   the pushed commit and deleting `board/`; record `Freyja` in
   `docs/7-branding/story/naming-and-mythology.md`; update
   `docs/1-company/repos.md` and any umbrella docs that point at
   `board/` paths.
4. Founder: `ou-9s6.3` by hand, from `products/freyja`.
5. Agent: publish the `bd` base image to GHCR, then `ou-9s6.8`
   automation in `freyja`'s own `.github/workflows/`. The build
   recipe is `scripts/beads.sh build_image`: Scotty's Dockerfile
   at a pinned commit with `scotty-local.patch` and
   `scotty-pins.patch` applied, producing the intermediate
   `localhost/ouroboric-beads-base:<recipe-id>` — the publish
   step tags and pushes that intermediate image (not the final
   `ouroboric-beads` image) as
   `ghcr.io/ouroboric-dev/board-beads-base:bd1.4.2-<recipe-id>`.
   `beads.sh setup` never pushes anything, so the publish step
   is new. Where it runs — an umbrella script or a `freyja`
   workflow — is decided when the item is planned, not here.

## Left to the builder

- The exact `new-repo.sh` description and `--ci` pieces.
- Whether `freyja`'s README keeps the umbrella's deploy outline
  verbatim or rewords it for the standalone repo.
- The GHCR tag scheme for the base image (the README already
  proposes `bd1.4.2-<recipe-id>`).
