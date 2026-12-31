---
title: Board UI design
status: accepted
date: 2026-12-31
related: [2026-12-30-public-tracker-board-design.md, ../../../board/api-contract.md, ../../../board/README.md, ../../../docs/7-branding/identity/tokens.css]
style: spec
---

# Board UI design

| | |
| --- | --- |
| **Tracker** | `ou-9s6.1` (epic `ou-9s6`) |
| **Builds on** | The accepted design of 2026-12-30 and the merged backend in `board/` |
| **Builds against** | `board/api-contract.md` only |
| **Reference** | Bead Me Up, Scotty, pinned at `ab2fd96` (v0.5.0): screens and interaction patterns only. No Scotty code is copied. |

Each choice below is marked. **Decided** is the founder's, said in the
session that produced this document. **My call** is the author's, with its
reason. Anything else is a requirement the build child must meet.

## 1. Intent and why

A stranger opens the board and follows what is being worked on, without
signing in. A signed-in user works the same board: create, move, edit and
close tasks. The tracker stays the source of truth; the UI adds no persisted
state of its own.

The board replaces Scotty for this purpose. Scotty is a local, single-user
app that shells out to `bd` directly. The public board cannot do that: the
frontend talks only to the Worker, which talks only to the Container, and the
Worker enforces Cloudflare Access on writes. The design therefore copies
Scotty's *screens* — status columns, dense cards, a detail drawer, drag
between columns — and drops everything the API contract cannot reach.

## 2. Goals, non-goals and anti-goals

### Goals

- A stranger follows what is being worked on, without signing in.
- A signed-in user creates, moves, edits and closes tasks through the
  write routes, and sees the effect on the board.
- The board shows the shape of the work: status columns, epic progress,
  the dependency graph, and what is waiting on a person.
- The UI calls only routes and fields published in
  `board/api-contract.md`, with no persisted state of its own.

### Non-goals

- Granular per-user roles: authenticated users may write, guests read.
- Answering Needs You items from the board (until `ou-b7s.14`).
- Dependency editing, comments, Insights, archive/delete, multi-project
  switching, settings, live streaming, and human-versus-agent badges.
  Each needs a route the contract does not publish (§13).

### Anti-goals

What would make this a failure even if it worked:

- A sign-in wall on read routes, or hiding read features from guests.
- Faking a write the contract cannot express (for example, closing an
  item and calling it an answer).
- Inventing a status, an endpoint or a `bd` field, and letting the
  board silently misplace work because of it.
- A second source of truth: anything the UI stores that `bd` does not
  record.

## 3. Constraints

- The UI calls only `GET /api/issues`, `GET /api/issues/:id`,
  `POST /api/issues`, `PATCH /api/issues/:id` and
  `POST /api/issues/:id/close`, with only the query parameters and
  request fields the contract lists.
- Response bodies are `bd` 1.4.2 `--json` output passed through
  unchanged; field names are `bd`'s (§7, §10).
- Writes require a Cloudflare Access assertion; the Worker enforces
  this and the UI cannot observe sign-in state (§8).
- The UI is no-build static HTML, CSS and JavaScript with no runtime
  dependencies, served by the Worker as static assets.
- Visuals come from the brand tokens (`docs/7-branding/identity/`),
  copied with `scripts/tokens-copy.sh`, in Operate mode (§11).
- The unfiltered list fetch omits closed and pinned issues until
  `ou-b7s.13` lands; `ou-9s6.2` depends on it (§10).

## 4. Decisions

- **Decided 2026-12-31:** guests read, authenticated users may write.
  Granular per-user roles are a non-goal. This supersedes the accepted
  design's "founder only, one writer" (§2 of
  `2026-12-30-public-tracker-board-design.md`); the backend already enforces
  the newer rule through `BOARD_ACTORS`.
- **Decided 2026-12-31:** the UI cannot know whether a visitor is signed
  in. The contract has no identity route. Write controls are shown to
  everyone; a `401` on a write becomes a sign-in prompt, and the action
  retries after Cloudflare Access sign-in (§8).
- **Decided 2026-12-31:** drag-and-drop between columns, plus status
  editing in the detail drawer. Every drag action has a form equivalent.
- **Decided 2026-12-31:** the UI lives in `board/ui/` in the umbrella,
  next to the Worker and Container it calls.
- **Decided 2026-12-31:** the UI is no-build static HTML, CSS and JavaScript,
  with no runtime dependencies. The precedent is Odin's `graphserve`
  pages, which are embedded vanilla pages with no package manager.
- **Decided 2026-12-31:** the backend is fixed first for one gap the
  builder check found: an unfiltered `bd list` in bd 1.4.2 excludes
  `closed` and `pinned` issues, and the bridge passes neither `--all`
  nor a status. Item `ou-b7s.13` makes the bridge pass `--all` when no
  `status` parameter is given, and `ou-9s6.2` depends on it. The UI
  therefore fetches once, unfiltered, and sees every status.
- **Decided 2026-12-31:** the UI filters client-side. Every filter is
  applied over the one unfiltered fetch, so Blocked derivation and epic
  progress stay correct under any filter (§7, §9).
- **Decided 2026-12-31:** the board gains a read-only graph view and an
  epic filter (§9). Both derive from the one unfiltered fetch, so they
  need no new route. Editing dependencies by dragging in the graph is
  out of v1: the contract has no dependency write route.
- **Decided 2026-12-31:** the board gains a read-only Needs You view
  (§9) surfacing items a person must decide. Answering from the board
  is out of v1: the contract has no respond or dismiss route, and
  closing an item is not answering it. Item `ou-b7s.14` adds those
  routes; the view grows answer actions when it lands. Factory run
  gates keep being answered with `scripts/ygg-gate-send.sh`.
- **My call:** the landing view is the status board itself, in the column
  order of §6. A separate Focus or Insights view is not built: the
  In Progress, Blocked and Ready columns already answer "what is being
  worked on", and the contract has no throughput data to chart.
- **My call:** reads are refreshed after every write and by a refresh
  control, plus on a 60-second interval. The Worker caches reads for
  `BOARD_CACHE_TTL` seconds; §10 records the staleness this leaves.

## 5. Approaches

1. **No-build static, Scotty's screens in vanilla JavaScript (picked).**
   `board/ui/` holds `index.html`, `page.css`, `page.js` and a copied
   `tokens.css`. Drag uses native HTML5 drag-and-drop; the drawer is the
   keyboard path. Tests run with `node --test` against a stubbed `fetch`,
   as in `board/worker/test` and `board/container/test`.
2. **Vite + React, porting Scotty's patterns** (dnd-kit, TanStack Query).
   Rejected: it adds the umbrella's first package manager, lockfile and
   CI build step for five API routes, and the drawer already backstops
   drag's keyboard gap.
3. **Full kanban with one column per stored status.** Rejected: the
   tracker has eight or more statuses, most columns would be empty, and
   Blocked is derived, not a status (§6).

## 6. Columns

The board shows columns in this order. An issue appears in the first
column whose test matches; an issue matching no column appears in its
own column, named after its status, placed after Review and before
Blocked.

| Column | Test | Droppable | Drop action |
| --- | --- | --- | --- |
| Backlog | `status === "deferred"` | Yes | `PATCH` with `status: "deferred"` |
| Pinned | `status === "pinned"` | Yes | `PATCH` with `status: "pinned"` |
| Ready | `status` is `"ready"`, or `"open"` and not blocked (§7) | Yes | `PATCH` with `status: "open"` |
| In Progress | `status` is `"in_progress"` or `"hooked"` | Yes | `PATCH` with `status: "in_progress"` |
| Review | `status === "review"` | Yes | `PATCH` with `status: "review"` |
| Blocked | blocked (§7), and not Backlog, Pinned, Ready, In Progress, Review or Done | No | — |
| Done | `status === "closed"` | Yes | `POST /api/issues/:id/close` with an empty body |

A drop onto Ready writes `"open"`, never `"ready"`: marking an issue
`ready` is a person's act in this tracker, and the board does not take
it on the visitor's behalf. The same applies to `review`: the column
shows it, the drawer edits it, and a drop writes the status shown.
The status set above is the built-in set plus this tracker's configured
custom statuses (`ready`, `review`, from `umbrella.yaml`'s stage map);
any other status value renders as its own column with the stored value
as its label, and is editable only in the drawer (§9). The contract has
no statuses endpoint, so the UI cannot discover custom statuses.

Each column header shows the column name and its issue count. An empty
column shows “No issues” and stays visible: an empty In Progress column
is information, not an error.

## 7. Deriving Ready and Blocked

`bd list --json` in bd 1.4.2 returns a raw JSON array (no envelope
unless `BD_JSON_ENVELOPE` is set, which the bridge does not set). Each
issue carries the required fields `id`, `title`, `status`, `priority`,
`issue_type` and `created_at`, and the optional fields `description`,
`owner`, `updated_at`, `closed_at`, `labels`, `dependencies`,
`dependency_count`, `dependent_count`, `comment_count` and `parent`
(a string or `null`). `dependencies` are flat links (`issue_id`,
`depends_on_id`, `type`); the counts count `blocks` edges only.
The UI derives, from one unfiltered list fetch (unfiltered so every
blocker and child is present, §9):

- An issue is **blocked** when its `status` is `"blocked"`, or when its
  `status` is `"open"` and it has a blocking dependency on an issue that
  is not closed. Blocking dependency types are `"blocks"`,
  `"conditional-blocks"` and `"waits-for"`. `"parent-child"` is not
  blocking: a child does not wait on its parent epic.
- A dependency target that is not in the fetched list is treated as not
  closed. A dependency target that is closed does not block.
- An issue with no `dependencies` field is blocked only by
  `status === "blocked"`.

The UI MUST NOT call a ready or blocked endpoint: none exists. If a
future `bd` version omits `dependencies` from list output, the board
degrades to status-only placement and still renders.

## 8. Guest and signed-in behaviour

Read routes are public. The UI MUST NOT hide, disable or gate any read
feature by sign-in state, because the UI has no sign-in state to read.

Write controls (New, drag, drawer editing, Close) are shown to everyone.
The Worker returns `401` itself when a write arrives without a verified
Access assertion, so the deployment MUST configure Cloudflare Access to
bypass unauthenticated requests (no assertion header) and to add the
assertion for signed-in ones; blocking unauthenticated requests at the
edge would turn reads into login redirects and break this flow.
`ou-9s6.3` records that configuration.

On a `401` from a write route — or on a non-JSON response, which is
what an Access login redirect looks like after `fetch` follows it —
the UI:

1. stores the attempted action (form values, or the drag's target
   column) in `sessionStorage`, so it survives leaving the page;
2. shows a sign-in prompt naming GitHub as the sign-in method, with a
   sign-in link taken from deployment configuration (a
   `data-signin-url` attribute set when the board is deployed, by
   `ou-9s6.3`). When no sign-in URL is configured, the prompt instead
   asks the visitor to sign in through Cloudflare Access and return;
3. on return, shows a banner offering one manual **Retry** of the
   stored action with the same payload. The UI MUST NOT auto-retry or
   poll for sign-in: it cannot observe sign-in, and a retry before the
   visitor has signed in would just fail again;
4. on a second `401` after Retry, reports that sign-in did not grant
   write access, clears the stored action, and leaves the board
   unchanged.

The prompt MUST NOT claim the visitor is signed in or out. The UI shows
no identity, no avatar and no sign-out control: the contract returns no
identity, and the email is never forwarded to the Container. On `422`
the UI shows the error message returned in `{"error": ...}` and keeps the
form. On `502` the UI reports that the tracker could not be reached and
keeps the board as it was.

## 9. Screens

### Board

- Top bar: search field, status filter, type filter, epic filter,
  view switcher (Board, Graph, Needs You, with the Needs You count),
  refresh control, New control, and the Ouroboric logo. The board fetches `GET /api/issues` **unfiltered, once**, and
  applies every filter client-side over that list: search, status,
  type, priority, assignee, labels and epic. The contract's `status`,
  `type` and `q` query parameters are valid but unused in v1:
  filtering server-side would hide the blockers and children that §7
  and the epic bar derive from, and make Ready and Blocked placement
  wrong whenever a filter is active.
- The epic filter lists the epics of the fetched list
  (`issue_type` is `"epic"`). Selecting one shows that epic and its
  recursive descendants, reached by walking `parent` links; “All
  epics” clears it. Filtering happens after §7 derivation and epic
  progress are computed, so a filtered board still places Blocked and
  Ready correctly.
- Cards show, in order: title, id, type, priority, assignee (when set),
  label chips (when set), and dependency counts (`dependency_count` and
  `dependent_count`, when present; in `bd list` these count `blocks`
  edges only, whatever their status, so the card presents them as
  counts, not as open work). A card with a `parent` shows the parent
  id. Cards for epics (`issue_type` is `"epic"`) show a progress bar:
  closed children over total children, computed client-side from
  `parent` on the fetched list. An epic with no children shows no bar.
- Keyboard: `n` opens the New form, `/` focuses search, `Escape` closes
  the drawer or form. Keyboard users change status in the drawer.

### Graph view

The Board/Graph toggle shows the same fetched list as a graph:
one node per issue, one edge per dependency record, with the edge's
kind (`blocks`, `conditional-blocks`, `waits-for`, `parent-child` and
any other type) shown in its label. **My call:** layout is layered
left-to-right by dependency depth (prerequisites left, dependents
right), not force-directed: it is deterministic, needs no physics
loop, and matches how work actually flows. Pan and zoom work by
pointer and keyboard; selecting a node opens the detail drawer.
When an epic filter is active, the graph scopes to that epic's
recursive subtree plus one hop of outside context: an issue that is
connected to the subtree by a dependency, in either direction. With
no epic filter, the whole list is shown. The graph is read-only: it
MUST NOT offer adding, removing or retyping a dependency, because
the contract has no such route. An empty graph (no issues, or a
filter matching none) shows the same empty state as the board.

### Needs You view

The Needs You view lists, from the one unfiltered fetch, the items a
person must decide. It ignores the board's search, status, type,
priority, assignee, label and epic filters: it is an inbox, not a
filtered board. Two kinds, in this order:

1. **Human-approval gates:** `issue_type` is `"gate"`, `await_type`
   is `"human"`, the status is not `"closed"`, and the gate is not
   blocked (§7). Each card names what it blocks.
2. **Flagged items:** the `labels` include `"needs-human"` or
   `"human"`, and the status is not `"closed"` or `"deferred"`.
   `"needs-human"` is this tracker's convention for a blocking item a
   person must decide first; `"human"` is `bd human`'s flag.

Each card shows id, title, type, status, assignee (when set), labels
and description (when set). Selecting a card opens the detail drawer.
The view is read-only: it MUST NOT offer respond, dismiss or approve
actions, because the contract has no route whose semantics match
them — closing an item from the drawer is a decision recorded as a
close, not an answer. When nothing waits, the view says so and names
the two ways work arrives here: a `needs-human` flag and a human
gate. The top bar shows the count of waiting items.

### Detail drawer

Opened by selecting a card. It fetches `GET /api/issues/:id` and shows
the full record: id, title, `issue_type`, `status`, `priority`,
`assignee`, `created_by`, `description`, `notes`, labels, `created_at`,
`updated_at`, `started_at`, `closed_at` and `close_reason` (when
present). `close_reason` equal to `"Closed"` is treated as no reason.
Blockers are listed by id, and by title when the fetched record
expands its dependency targets.

The drawer edits only what `PATCH /api/issues/:id` accepts: `status`,
`labels` (replacing all existing labels) and `assignee`. The status
options are `open`, `ready`, `in_progress`, `hooked`, `blocked`,
`deferred`, `pinned` and `review`; `closed` is not an option, because
closing goes through Close, with a reason. It MUST NOT offer editing
of title, description, type, priority or notes: the contract has no
write route for them. Close takes an optional `reason` and calls
`POST /api/issues/:id/close`. A successful write re-fetches the
drawer record and the board list, and the UI renders from the
re-fetched data, never from the payload it sent. Whether
`PATCH` with `labels: []` clears all labels, and whether
`PATCH` with `assignee: ""` clears the assignee, is not verified
against a real `bd`: the drawer sends the value, surfaces a `422`
verbatim, and lets the re-fetch show the truth, instead of claiming
success from the status code alone. Dependency records in the drawer
record are read from either shape: `type` or `dependency_type` for the
kind, `depends_on_id` or `id` for the target.

### New form

Fields: `title` (required, non-empty), `description`, `type`,
`priority`, `labels`, `assignee`, `notes` — exactly the request fields
of `POST /api/issues`. The form creates the issue as `open`; deferring
it to Backlog is a follow-up status edit in the drawer. The form shows
the `422` message from the API when the create is refused.

## 10. Data handling and known limits

- Response bodies are `bd --json` output passed through unchanged.
  Field names are `bd`'s, not the contract's. The UI MUST read fields
  defensively: every field except `id`, `title` and `status` is
  optional, and an absent field renders as nothing, never as an error.
  Unknown fields are ignored.
- The Worker caches successful reads for `BOARD_CACHE_TTL` seconds
  (default 30). A write is not followed by a cache invalidation, so a
  re-fetch may show pre-write state for up to that TTL. After a write
  the UI re-fetches immediately and again after the TTL has passed, so
  the board converges without the visitor refreshing by hand. This
  limit is recorded here, not hidden: it is a property of the merged
  backend, and fixing it is a backend task, not a UI one.
- `bd show --json` reports dependency kinds as `dependency_type` and
  may expand targets, while `bd list --json` returns flat links with
  `type` and `depends_on_id`. The UI MUST handle both shapes (§9) and
  MUST NOT assume one shape in both places.
- The board depends on `ou-b7s.13`: without the bridge's `--all`, the
  unfiltered fetch that every column derives from omits closed and
  pinned issues, and Done and Pinned would be empty by construction.
- A `404` from `GET /api/issues/:id` closes the drawer and reports that
  the issue was not found. A `405` never reaches the UI: it fetches only
  the methods the contract defines.

## 11. Visual system

Mode: **Operate** — the visitor completes a task, so scanability and
consistency lead over expression.

- The UI uses the company brand (`docs/7-branding/`) and reinvents
  none of it. Colours, type, spacing, radii, motion, shadows, focus
  and target sizes come only from the brand tokens, copied with
  `scripts/tokens-copy.sh` into `board/ui/tokens.css`, never
  re-declared by hand. `board/DESIGN.md` carries the brand blocks
  written by `scripts/brand_copy.py`. Light is the default; dark
  applies under `prefers-color-scheme: dark` and under
  `data-theme="dark"`, with a manual toggle stored in `localStorage`.
  The toggle follows the `mode.js` pattern of Odin's graphserve pages.
- Fonts are the brand's self-hosted variable woff2 files (Inter,
  JetBrains Mono, Literata), copied into `board/ui/fonts/` and
  declared with `@font-face`; never a font CDN and never a
  fallback-only stack. No Cinzel file is shipped: the wordmark face
  is used only through the logo SVG. Headings use the heading face;
  body text uses the body face; ids, statuses and counts use the
  mono face. The accent colour marks the primary action (New) and
  the active view and column; it is not used as decoration on cards.
- Icons are Lucide 1.89.0 outline SVGs copied verbatim from
  `docs/7-branding/identity/icons/`, rendered at 16, 20 or 24 px
  in the colour of the surrounding text and hidden from assistive
  technology. No emoji, no character standing in for an icon, no
  hand-drawn icon, no other icon set. The logo is the horizontal
  light/dark files and the favicon files from
  `docs/7-branding/identity/logo/`, used as they are.
- The brand's named rules bind the build: Midnight-on-Orange (text
  and icons on an accent fill use `on-accent`, never white; orange
  text uses `accent-text`); the One Gate Rule (orange marks the
  brand, the primary action and the active view/column only —
  errors use `crit`, warnings `warn`, passed `ok`); the Masthead
  Rule (no Cinzel in headings, controls or running text); the
  No-Fake-Style Rule (`font-synthesis: none`); the Scale Rule
  (only token spacing, radii, motion and breakpoints — no 4 px
  step, no pills); the Floor Rule (pointer targets at least 32 px,
  touch targets at least 44 px, a 2 px focus ring, reduced motion);
  the Tone-First Rule (cards rise to `surface` with `shadow-card`;
  only floating elements take `shadow-overlay` plus a border); the
  Latin-First Rule (no runes in the UI).
- Status colours follow the category, not the hex values of any
  other tool: done (closed) → `ok`; blocked → `warn` (blocked is
  not failed, so never `crit`); wip (in progress, hooked, review)
  → `accent-text`; frozen (deferred, pinned) and active (open,
  ready and unknown statuses) → `muted`. A dot is decorative: the
  status text is always rendered beside it. Colours are chosen
  from the token palette so every text-on-surface pair passes the
  contrast minima recorded in `docs/7-branding/identity/board.md`.
- The layout is responsive: columns scroll horizontally below the
  width where five columns fit, and the drawer becomes a full-screen
  sheet on narrow screens. Pointer targets are at least 32 pixels
  and touch targets at least 44 pixels.

## 12. Delivery and tests

- `board/ui/` holds only static files. The Worker serves them through
  Wrangler static assets with `/api/*` routed to the Worker first; the
  example `wrangler.toml` gains that configuration in `ou-9s6.2`.
  Deployment itself is `ou-9s6.3`, by hand.
- Tests live in `board/ui/test/` and run with
  `node --test board/ui/test/`, using only the Node.js standard
  library and a stubbed `fetch`. They cover: column placement for each
  status including `ready`, `review`, `pinned` and unknown statuses;
  Ready/Blocked derivation (§7); epic progress; one unfiltered fetch
  with all filtering client-side, including the recursive epic filter;
  graph nodes, edges and epic scoping from the same fetch; Needs You
  selection (both labels, gates, and exclusion of closed, deferred and
  blocked items); guest reads
  with no write attempted;
  the `401` sign-in, stored-action and manual-retry flow (§8); `422`
  keeping form values; and the rule that no request is made to a route
  outside `board/api-contract.md`.
- The UI MUST make requests only to `GET /api/issues`,
  `GET /api/issues/:id`, `POST /api/issues`,
  `PATCH /api/issues/:id` and `POST /api/issues/:id/close`, with only
  the query parameters and request fields the contract lists. In v1
  the only list request is the unfiltered `GET /api/issues`.

## 13. Not part of this

Comments and comment threads; dependency editing, including
drag-to-link in the graph; respond, dismiss and approve actions in
Needs You (until `ou-b7s.14`); Insights, throughput and aging
charts; a separate Focus view; archive and delete; multi-project
switching; settings; live streaming; human-versus-agent attribution
badges; priority, type, description and title editing; custom-status
discovery; identity display and sign-out. Each needs a route the
contract does not publish. A need for one is filed as a task against
the contract, not built around it.

## 14. Left to the builder

Exact spacing, column minimum widths, drag ghost styling, the graph's
pan and zoom gestures and node sizing, the refresh interval's exact
value within 30–120 seconds, and whether the second post-write
re-fetch uses the configured TTL or a fixed 31 seconds.
None of these changes what a visitor can do.

## 15. Acceptance of this item

- This spec exists under `docs/superpowers/specs/` and is linked from
  `ou-9s6.1`.
- It covers guest and signed-in views, empty, loading and error
  states, and every route in `board/api-contract.md` the UI uses.
- It uses only routes and fields published in `board/api-contract.md`.
- Impeccable `init` has run: `board/PRODUCT.md` records the product
  truth the build works from.
- Impeccable critique and audit run **after the first build exists**
  (in `ou-9s6.2`), against the rendered board, and are recorded in
  `.impeccable/records/` passing
  `python3 -I scripts/impeccable-record.py --check`. They are not run
  against this design document: critique and audit judge a rendered
  build, not a spec.
