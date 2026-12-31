# Board graph redesign and column-level scroll

Tracker item: ou-9s6.5. Supersedes the graph portion of
`2026-12-31-board-ui-design.md` (spec §9 graph view).

## Intent

The graph view renders tickets as dots with single-line labels that run
into each other, opens at 100% zoom in a fixed 480 px panel, and has no
way to quiet closed and unlinked work. The board scrolls as a page
instead of column by column. Mirror what Bead Me Up Scotty does on its
graph page at the pinned commit `ab2fd96` (v0.5.0), in this repo's
no-build, token-only static UI.

## Goals

- Graph nodes are cards: status dot, id, type icon, wrapped title, and
  an "Outside epic" chip for nodes outside a scoped epic.
- Two layouts, as Scotty: unscoped, epic columns with a loose-bead
  grid; scoped to an epic, left-to-right dependency layers.
- Edges styled by type with a legend: blocking (warn, animated),
  related (accent, dashed), all other (muted).
- The two checkboxes, with Scotty's semantics: Live dependencies only
  and Spotlight dependencies, plus a shown/hidden count and a
  spotlight chip with upstream/downstream counts.
- The graph opens fitted to its panel. Pan, zoom and Center keep
  working.
- Board columns scroll independently under a fixed column head; the
  page does not scroll vertically.

## Non-goals

- Drag-to-link (no dependency write routes in `board/api-contract.md`).
- React Flow or any new dependency; the UI stays static HTML/CSS/JS.
- Backend changes; the graph still reads only `GET /api/issues`.
- The top-bar epic filter driving the graph. The graph gets its own
  scope select, as Scotty does.

## Anti-goals

- Hex colour literals in `page.css` (brand rule: tokens only).
- A layout that needs a physics loop or a second data fetch.

## Constraints

- `board/ui/js/model.mjs` stays pure: no DOM, no fetch. Layout and
  filtering decisions live there, testable with `node --test`.
- `bd` 1.4.2 `list --json` guarantees only `id`, `title`, `status`;
  every other field is read defensively.
- In the live data the `parent` field and `parent-child` dependency
  records agree exactly, so either may source a subtree; the graph
  scope keeps using `parent` (as the board epic filter does), the
  unscoped epic columns use `parent-child` records (as Scotty does).

## Approaches

1. **Mirror Scotty, SVG with HTML card nodes (chosen).** Keep the
   existing SVG pan/zoom viewport. Nodes are `<foreignObject>`
   elements holding HTML cards, so titles wrap with the same CSS as
   board cards. Layout, live-only and spotlight are pure model
   functions mirroring Scotty's `graph-epic.ts`,
   `graph-neighborhood.ts` and `graph-view.tsx`. No dependency, and
   the card structure is literal, not approximated.
2. **Pure SVG text with manual line breaking.** Estimate characters
   per line and break titles by hand. Rejected: fragile with real
   titles, and the node still would not be a card.
3. **HTML canvas of absolutely positioned divs over an SVG underlay.**
   Rejected: pan/zoom must transform two layers, and keyboard focus
   and click targets are harder to keep consistent than in one SVG.

## The decided parts

- **Layering.** `graphLayers` counts `parent-child` edges as well as
  `blocks`, `conditional-blocks` and `waits-for` (Scotty's
  `BLOCKING_DEP_TYPES`), so a scoped epic's children layer after
  their parent. Cycles keep the existing Kahn behaviour: members keep
  the layer their processed prerequisites gave them.
- **Node size.** Fixed width 170, height estimated as Scotty does:
  `82 + 18 * max(1, ceil(title length / 16))`, plus 24 for an
  Outside epic chip. Titles strip parentheticals, as Scotty does.
- **Unscoped layout.** Epics (excluding the `archived` label), sorted
  by priority then id, each in its own column at 250 px pitch: the
  epic, then its `parent-child` children. Remaining beads wrap into
  a grid starting after the epic columns, with
  `max(6, ceil(sqrt(n * 2)))` rows per column.
- **Scoped layout.** `graphScope` (epic, descendants, one hop
  outside), then layering at 270 px pitch, sorted by priority then
  id within a layer. Outside nodes carry the chip.
- **Edges.** Deduped by `from -> to : type`, drawn from the
  prerequisite's right edge to the dependent's left edge (scoped) or
  from the dependent's bottom to the prerequisite's top (unscoped).
  No per-edge type labels; the legend explains the styles.
- **Live dependencies only** (off by default). Drop `closed` beads
  unless always-visible (the scoped epic), then keep only
  always-visible beads, epics, beads linked by a non-`parent-child`
  dependency to another live bead, and beads with a `parent-child`
  dependency to a live bead. `archived`-labelled beads are excluded
  before this, as Scotty does. The header reports `N beads shown`
  and, when the filter hides any, `M hidden by filter`.
- **Spotlight dependencies** (off by default). Clicking a node
  spotlights instead of opening the drawer; double-click opens it.
  The lit set is the upstream and downstream reach over flow types
  only (`blocks`, `conditional-blocks`, `waits-for`), restricted to
  visible non-closed beads. Other nodes dim to 20% opacity, non-lit
  edges to 12%. A header chip shows `id · U upstream · D downstream`
  with a clear control; a pane click clears. Changing scope, live
  only or spotlight clears the focus.
- **Fit.** On render, if the canvas has a size, fit the layout
  bounding box into it at 80% scale, clamped to `[0.02, 1]`, and
  centre it. Switching to the graph view re-renders so the fit runs
  once the panel is visible. Center refits.
- **Board scroll.** `body` and `.page` become a fixed-height flex
  column; `.board` fills the remaining height; each `.column` is a
  flex column whose head is fixed and whose `.column-cards` scrolls
  vertically. Horizontal overflow of `.board` is unchanged.

## Left to the builder

- Exact token mapping for edge colours (warn / accent / muted) and
  the animated-dash CSS for blocking edges.
- Type-icon mapping onto the existing 18-symbol sprite, with a
  neutral fallback icon.
- Whether the spotlight dimming is applied via inline opacity or a
  class; either is acceptable if the lit set is correct.

## Follow-up after first feedback (same item)

- **Spotlight chains include `parent-child` and closed beads.** The
  first version followed Scotty's flow-only, closed-excluded walk, and
  on this tracker most beads (closed epics, children) lit only
  themselves with a "0 upstream · 0 downstream" chip. Spotlight now
  walks blocking types plus `parent-child` over the visible beads,
  closed included; `related` and `discovered-from` stay context.
- **Left panel decides the view, top bar controls it.** Board, Graph
  and Needs You moved into a left sidebar; the top bar shows the
  board search and filters only on the board, the graph scope,
  Spotlight and Live checkboxes and Center only on the graph, and
  neither on Needs You (`viewControls` in `page.js`).
