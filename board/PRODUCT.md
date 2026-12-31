# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack

delegated: no-build static HTML, CSS and JavaScript in `board/ui/`, served
by the Cloudflare Worker as static assets. No runtime dependencies, no
package manager. The Worker verifies Cloudflare Access assertions and
proxies `/api/*` to a Node Container bridge that shells out to the
pinned `bd` 1.4.2. Chosen to match the dependency-free board backend
and Odin's embedded `graphserve` pages.

## Users

- **Guests** — anyone on the custom domain, arriving without signing in,
  wanting to follow what is being worked on and how it is progressing.
  They read only.
- **Signed-in users** — people who sign in with GitHub through
  Cloudflare Access. They work the same board: create, move, edit and
  close tasks through the write routes. There is no per-user role
  system; authenticated means may write, guest means read-only.

## Product Purpose

The company tracker is the one place for the company's tasks, and it
was only reachable from operator machines. The board makes the tracker
public: a stranger follows open, ready and in-progress work without an
account, and signed-in users change the tracker from the board. The
tracker (`bd`, synced against a public DoltHub database) stays the
source of truth; the board adds no persisted state of its own. It
replaces the Scotty dashboard.

Success: a stranger opens the board, follows what is being worked on,
and makes no change; a signed-in user works the board through the
merged API, with no backend change needed beyond the one `--all` fix
in `ou-b7s.13`.

## Positioning

A neighboring product could copy a task board. This one is the
company's own tracker made public in place: the same `bd` JSON the
factory's tools use, read by anyone and written only behind Cloudflare
Access, with the Worker — not the page — enforcing the read/write
split. Hiding a button is not enforcement; an unauthenticated write
gets `401` before the Container is called.

## Operating Context

- The board is served on the custom domain behind Cloudflare Access
  (GitHub sign-in). Reads are public; writes need a verified Access
  assertion, mapped by the Worker to a public actor name.
- The Container pulls the tracker before every request and pushes
  after every write; read responses are cached briefly by the Worker.
- The tracker is synced locally with `scripts/beads.sh` and inside
  factory runs through the bifrost beads adapter.
- Design decisions live in
  `docs/superpowers/specs/2026-12-31-board-ui-design.md`; the API
  surface is fixed by `board/api-contract.md`.

## Capabilities and Constraints

- Board, graph and Needs You views, all derived from one unfiltered
  `GET /api/issues` fetch; filtering, Ready/Blocked derivation and
  epic progress happen client-side.
- Writes: create, update status/labels/assignee, close with a reason,
  and respond to or dismiss human flags (`ou-b7s.14`). No comment or
  dependency-edit routes exist yet; answering Needs You from the board
  is out of v1.
- The UI cannot observe sign-in state: there is no identity route.
  Write controls are shown to everyone; a `401` becomes a sign-in
  prompt with a manual retry.
- The UI calls only the seven routes in `board/api-contract.md`, with
  only the query parameters and request fields the contract lists.
- Undecided: the sign-in URL for the `401` prompt is deployment
  configuration, set by `ou-9s6.3`.

## Brand Commitments

- Ouroboric identity: the palette, type and logo in
  `docs/7-branding/identity/` (tokens copied with
  `scripts/tokens-copy.sh`, never re-declared), and the house voice in
  `docs/7-branding/voice/`.
- Interface mode: Operate — scanability and consistency over
  expression. Brand faces are used for headings and the logo; ids,
  statuses and counts use the mono face.
- Bead Me Up, Scotty, pinned at `ab2fd96` (v0.5.0), is a design
  reference for screens and interactions only. No Scotty code is used.

## Evidence on Hand

- Accepted design: `docs/superpowers/specs/2026-12-31-board-ui-design.md`.
- API contract and backend: `board/api-contract.md`, `board/README.md`,
  `board/worker/`, `board/container/`.
- Brand board and contrast minima: `docs/7-branding/identity/board.md`.
- No rendered build exists yet; there are no screenshots or user
  evidence to record.

## Product Principles

- Public reading is a goal, not a leak: no sign-in wall on reads.
- Enforcement lives in the Worker, never in the page.
- `bd` stays the source of truth; the UI invents no status, endpoint
  or field.
- Every board view derives from the one unfiltered fetch, so filters
  and derivations cannot disagree.
- Guests and signed-in users see the same board; only the write
  outcome differs.

## Accessibility & Inclusion

WCAG 2.2 AA. Every write action has a non-drag, keyboard-operable
equivalent in the detail drawer; touch targets are at least 44 pixels;
status and label meaning never rests on colour alone.
