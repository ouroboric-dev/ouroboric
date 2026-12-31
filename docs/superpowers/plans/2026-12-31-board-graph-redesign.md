# Board Graph Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Mirror Scotty's graph page (card nodes, two layouts, Spotlight and Live dependencies only) and make board columns scroll independently.

**Architecture:** Pure layout and filtering decisions go in `board/ui/js/model.mjs`; `board/ui/js/page.js` renders card nodes as HTML inside `<foreignObject>` in the existing SVG pan/zoom viewport, with a graph header (scope select, two checkboxes, Center) built by JS. Board scrolling is a flex/overflow change in `page.css` plus a `.column-cards` wrapper in `columnElement`.

**Tech Stack:** Static HTML/CSS/ES modules, no build step, Node 22 `node:test`, headless Chromium for visual verification. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-31-board-graph-redesign-design.md`

## Global Constraints

- `model.mjs` stays pure: no DOM, no fetch.
- `page.css` declares no colour of its own: every colour comes from `tokens.css` via `var()`; no hex literals.
- `bd` 1.4.2 `list --json` guarantees only `id`, `title`, `status`; read every other field defensively.
- Graph stays read-only against `GET /api/issues`; no drag-to-link, no new API routes.
- Test command: `node --test "board/ui/test/*.test.mjs"` (glob form; the directory form throws on Node 22).
- Brand checks must stay green: `scripts/tokens-copy.sh --check board/ui/tokens.css` and `python3 -I scripts/brand_copy.py --check --source . --tokens board/ui/tokens.css board/DESIGN.md`.
- Work in this worktree on branch `ou-9s6.5-graph-redesign`; commit by path; never push to `main`.

## Review Focus

- A `foreignObject` card whose estimated height is shorter than its wrapped text clips the title. The estimate (`82 + 18 * lines`) is conservative at 16 chars/line; a very long unbroken word must still wrap (`overflow-wrap: anywhere`) and not break the layout. Pinned by Task 3 screenshot of the live tracker plus the `graphNodeSize` tests in Task 1.
- A cycle in `parent-child` edges (epic containing itself) must not hang `graphChildren` or `graphLayers`. Pinned by a cycle test in Task 2.
- An epic id in the scope select that is not an epic in the data must fall back to the unscoped layout, not render empty. Pinned by a Task 2 test.
- Switching to the graph view while it was rendered hidden must fit once visible, not stay at `k = 1` with content off-screen. Pinned by Task 3's `showView` re-render and a headless screenshot.
- A write (create/update/close) must not leave the graph showing the pre-write layout. `render()` re-renders the graph on `load()` after writes, as today; Task 3 keeps that call path intact.

---

### Task 1: Model — layering, live-only, spotlight neighbourhood, node size

**Files:**

- Modify: `board/ui/js/model.mjs`
- Test: `board/ui/test/graph.test.mjs`

**Interfaces:**

- Produces: `graphLayers(nodes, edges)` (now counts `parent-child` edges), `liveOnlyBeads(issues, alwaysVisible)` → array, `graphNeighborhood(issues, visibleIds, focusId)` → `{ all: Set, up: number, down: number, edgeIds: Set }`, `graphDisplayTitle(title)` → string, `graphNodeSize(issue, outside)` → `{ width: 170, height: number }`, `graphChildren(parentId, issues)` → array.
- Consumes: existing `BLOCKING_TYPES`, `dependencyEdges`.

- [ ] **Step 1: Write the failing tests**

Add to `board/ui/test/graph.test.mjs` (imports extended with `liveOnlyBeads, graphNeighborhood, graphDisplayTitle, graphNodeSize, graphChildren`):

```js
test('graphLayers counts parent-child edges for layering', () => {
  const layers = graphLayers(['parent', 'child'], [{ from: 'parent', to: 'child', type: 'parent-child' }]);
  assert.equal(layers.get('parent'), 0);
  assert.equal(layers.get('child'), 1);
});

test('graphDisplayTitle strips parentheticals', () => {
  assert.equal(graphDisplayTitle('Fix the thing (see ou-1) now'), 'Fix the thing  now');
  assert.equal(graphDisplayTitle('Plain title'), 'Plain title');
  assert.equal(graphDisplayTitle(undefined), '');
});

test('graphNodeSize reserves height per title line and for the outside chip', () => {
  assert.deepEqual(graphNodeSize({ title: 'Short' }, false), { width: 170, height: 100 });
  assert.equal(graphNodeSize({ title: 'x'.repeat(33) }, false).height, 82 + 18 * 3);
  assert.equal(graphNodeSize({ title: 'Short' }, true).height, 100 + 24);
});

test('graphChildren returns parent-child children in input order', () => {
  const issues = [
    issue({ id: 'c2', dependencies: [{ depends_on_id: 'p', type: 'parent-child' }] }),
    issue({ id: 'other', dependencies: [{ depends_on_id: 'p', type: 'blocks' }] }),
    issue({ id: 'c1', dependencies: [{ depends_on_id: 'p', type: 'parent-child' }] }),
  ];
  assert.deepEqual(graphChildren('p', issues).map((i) => i.id), ['c2', 'c1']);
});

test('liveOnlyBeads drops closed and unlinked beads, keeps epics and linked work', () => {
  const issues = [
    issue({ id: 'done', status: 'closed' }),
    issue({ id: 'lonely', status: 'open' }),
    issue({ id: 'epic', issue_type: 'epic', status: 'closed' }),
    issue({ id: 'work', status: 'open', dependencies: [{ depends_on_id: 'prereq', type: 'blocks' }] }),
    issue({ id: 'prereq', status: 'open' }),
    issue({ id: 'kid', status: 'open', dependencies: [{ depends_on_id: 'epic', type: 'parent-child' }] }),
  ];
  assert.deepEqual(liveOnlyBeads(issues).map((i) => i.id), ['epic', 'work', 'prereq', 'kid']);
});

test('liveOnlyBeads keeps an always-visible closed bead', () => {
  const issues = [issue({ id: 'epic', issue_type: 'epic', status: 'closed' })];
  assert.deepEqual(liveOnlyBeads(issues, new Set(['epic'])).map((i) => i.id), ['epic']);
});

test('graphNeighborhood walks flow types only and excludes closed beads', () => {
  const issues = [
    issue({ id: 'a', status: 'open' }),
    issue({ id: 'b', status: 'open', dependencies: [{ depends_on_id: 'a', type: 'blocks' }] }),
    issue({ id: 'c', status: 'open', dependencies: [{ depends_on_id: 'b', type: 'parent-child' }] }),
    issue({ id: 'd', status: 'closed', dependencies: [{ depends_on_id: 'b', type: 'blocks' }] }),
    issue({ id: 'e', status: 'open', dependencies: [{ depends_on_id: 'b', type: 'blocks' }] }),
  ];
  const visible = new Set(issues.map((i) => i.id));
  const focus = graphNeighborhood(issues, visible, 'b');
  assert.deepEqual([...focus.all].sort(), ['a', 'b', 'e']);
  assert.equal(focus.up, 1);
  assert.equal(focus.down, 1);
  assert.deepEqual([...focus.edgeIds].sort(), ['b->a:blocks', 'e->b:blocks']);
});
```

Note the first `graphDisplayTitle` expectation: stripping `\s*\([^)]*\)\s*` from `'Fix the thing (see ou-1) now'` leaves two spaces; keep the test as written (mirror Scotty exactly) or trim in implementation and adjust — decide in implementation, but the test must pin whatever is chosen before the code lands.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `node --test board/ui/test/graph.test.mjs`
Expected: FAIL — `graphLayers` gives `child` layer 0, and the new exports are `undefined`.

- [ ] **Step 3: Implement in `board/ui/js/model.mjs`**

- Add `const LAYERING_TYPES = new Set([...BLOCKING_TYPES, 'parent-child']);` and use it in `graphLayers` (replace the `BLOCKING_TYPES` check there only; `blockingDeps` keeps `BLOCKING_TYPES`).
- Add a `depRecords(issue)` helper returning normalized `{ dependsOnId, type }` from `issue.dependencies` (`type ?? dependency_type`, `depends_on_id ?? id`), skipping records without an id.
- `graphDisplayTitle(title)`: `String(title ?? '').replace(/\s*\([^)]*\)\s*/, '')`.
- `graphNodeSize(issue, outside = false)`: `{ width: 170, height: 82 + 18 * Math.max(1, Math.ceil(graphDisplayTitle(issue?.title).length / 16)) + (outside ? 24 : 0) }`.
- `graphChildren(parentId, issues)`: filter `issues` by `depRecords` containing `{ dependsOnId: parentId, type: 'parent-child' }`, input order.
- `liveOnlyBeads(issues, alwaysVisible = new Set())`: exactly the Scotty algorithm in the spec's Live dependencies only section, built on `depRecords`.
- `graphNeighborhood(issues, visibleIds, focusId)`: exactly the Scotty algorithm in the spec's Spotlight section, using `BLOCKING_TYPES` as flow types and `depRecords`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `node --test board/ui/test/graph.test.mjs` — Expected: all pass, including the pre-existing `graphLayers` tests (the `related` edge is still ignored).

- [ ] **Step 5: Commit**

```bash
git add board/ui/js/model.mjs board/ui/test/graph.test.mjs
git commit -m "Add graph layering, live-only and spotlight model helpers (ou-9s6.5)"
```

---

### Task 2: Model — `graphLayout` with both layouts

**Files:**

- Modify: `board/ui/js/model.mjs` (add `graphLayout`; extend `graphScope` return with `insideIds`/`outsideIds`)
- Modify: `board/ui/js/page.js` (remove the local `graphLayout`, `GRAPH_LAYER_X`, `GRAPH_ROW_Y`, `GRAPH_MARGIN`; import `graphLayout` from `model.mjs` — render is rewritten in Task 3, but keep the import so nothing references a removed export)
- Test: `board/ui/test/graph.test.mjs` (replace the old `graphLayout` test)

**Interfaces:**

- Consumes: `graphScope`, `graphLayers`, `graphNodeSize`, `graphDisplayTitle`, `liveOnlyBeads`, `graphChildren`, `dependencyEdges`.
- Produces: `graphLayout(issues, options = {})` → `{ nodes, edges, considered, hidden }` where `options = { epicId, liveOnly }`; node = `{ issue, id, x, y, width, height, outside, layer? }`; edge = `{ from, to, type, kind, x1, y1, x2, y2 }` with `kind` in `'blocking' | 'related' | 'other'`. `graphScope` now also returns `insideIds` and `outsideIds` (Sets).

- [ ] **Step 1: Write the failing tests**

Replace the existing `graphLayout places prerequisites left of dependents, deterministically` test with:

```js
test('scoped graphLayout layers prerequisites left of dependents and flags outside nodes', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic' }),
    issue({ id: 'child', parent: 'epic', dependencies: [{ depends_on_id: 'epic', type: 'parent-child' }, { depends_on_id: 'outside', type: 'blocks' }] }),
    issue({ id: 'outside', status: 'open' }),
  ];
  const layout = graphLayout(issues, { epicId: 'epic' });
  const byId = new Map(layout.nodes.map((n) => [n.id, n]));
  assert.equal(layout.considered, 3);
  assert.equal(layout.hidden, 0);
  assert.equal(byId.get('epic').outside, false);
  assert.equal(byId.get('outside').outside, true);
  assert.ok(byId.get('outside').x < byId.get('child').x);
  assert.equal(byId.get('epic').layer, 0);
  assert.equal(byId.get('child').layer, 1);
  const edge = layout.edges.find((e) => e.from === 'outside' && e.to === 'child');
  assert.equal(edge.kind, 'blocking');
  assert.equal(edge.x1, byId.get('outside').x + byId.get('outside').width);
  assert.equal(edge.x2, byId.get('child').x);
  assert.equal(edge.y1, byId.get('outside').y + byId.get('outside').height / 2);
});

test('scoped graphLayout with liveOnly hides closed and unlinked nodes', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic', status: 'closed' }),
    issue({ id: 'work', parent: 'epic', status: 'open', dependencies: [{ depends_on_id: 'prereq', type: 'blocks' }] }),
    issue({ id: 'prereq', status: 'open' }),
    issue({ id: 'lonely', parent: 'epic', status: 'open' }),
  ];
  const layout = graphLayout(issues, { epicId: 'epic', liveOnly: true });
  assert.deepEqual(layout.nodes.map((n) => n.id).sort(), ['epic', 'prereq', 'work']);
  assert.equal(layout.considered, 4);
  assert.equal(layout.hidden, 1);
});

test('unscoped graphLayout puts epics in columns and wraps loose beads in a grid', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic' }),
    issue({ id: 'child', dependencies: [{ depends_on_id: 'epic', type: 'parent-child' }] }),
    issue({ id: 'loose1', status: 'open' }),
    issue({ id: 'loose2', status: 'open' }),
  ];
  const first = graphLayout(issues);
  const second = graphLayout(issues);
  assert.deepEqual(first, second);
  const byId = new Map(first.nodes.map((n) => [n.id, n]));
  assert.equal(byId.get('epic').x, 0);
  assert.equal(byId.get('child').x, 0);
  assert.ok(byId.get('child').y > byId.get('epic').y + byId.get('epic').height);
  assert.equal(byId.get('loose1').x, 250);
  assert.equal(byId.get('loose2').x, 250);
  assert.ok(byId.get('loose2').y > byId.get('loose1').y);
  const edge = first.edges.find((e) => e.from === 'epic' && e.to === 'child');
  assert.equal(edge.kind, 'other');
  assert.equal(edge.y1, byId.get('child').y + byId.get('child').height);
  assert.equal(edge.y2, byId.get('epic').y);
});

test('graphLayout falls back to unscoped when the scope id is not an epic', () => {
  const layout = graphLayout([issue({ id: 'a' }), issue({ id: 'b' })], { epicId: 'nope' });
  assert.equal(layout.nodes.length, 2);
});

test('graphLayout terminates on a parent-child cycle', () => {
  const issues = [
    issue({ id: 'a', dependencies: [{ depends_on_id: 'b', type: 'parent-child' }] }),
    issue({ id: 'b', dependencies: [{ depends_on_id: 'a', type: 'parent-child' }] }),
  ];
  const layout = graphLayout(issues, { epicId: 'a' });
  assert.equal(layout.nodes.length, 2);
});
```

Also extend the existing `epic-scoped graphScope` tests only if the return-shape change needs it — adding fields does not break them.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `node --test board/ui/test/graph.test.mjs`
Expected: FAIL — `graphLayout` is not exported from `model.mjs` yet.

- [ ] **Step 3: Implement `graphLayout` in `board/ui/js/model.mjs`**

- Extend `graphScope` to also return `insideIds` (epic + descendants) and `outsideIds` (one-hop neighbours), keeping `nodes`/`edges` behaviour identical.
- `graphLayout(issues, options)`: archived filter first (`labels` includes `'archived'`); scoped only when `epicId` is present and some issue has that id. Scoped: `graphScope` on the archived-filtered list; `considered = scope.nodes.length`; `visible = liveOnly ? liveOnlyBeads(scope.nodes, new Set([epicId])) : scope.nodes`; `hidden = considered - visible.length`; layers via `graphLayers(visible, scope.edges filtered to visible both ends)`; group by layer, sort each group by `(priority ?? 2)` then `id`; place at `x = layer * 270`, `y` accumulating `graphNodeSize(issue, outsideIds.has(id)).height`; edges from `scope.edges` filtered to visible, deduped by `from\0to\0type`, kind via `BLOCKING_TYPES` / `related|relates-to` / other, anchors: `x1 = from.x + from.width, y1 = from.y + from.height / 2, x2 = to.x, y2 = to.y + to.height / 2`.
- Unscoped: `considered = nonArchived.length`; `visible = liveOnly ? liveOnlyBeads(nonArchived) : nonArchived`; `hidden = considered - visible.length`. Epics from `visible` (issue_type `epic`), sorted by `(priority ?? 2)` then `id`; place epic at `(ci * 250, 0)`, then `graphChildren(epic.id, visible)` stacked. Loose beads (non-epic, unplaced) in a grid: `rows = max(6, ceil(sqrt(loose.length * 2)))`, column `floor(index / rows)`, `x = (epics.length + column) * 250`, `y` accumulates per column. Edges from `dependencyEdges` over `visible`, deduped, kind as above, anchors: `x1 = to.x + to.width / 2, y1 = to.y + to.height, x2 = from.x + from.width / 2, y2 = from.y`.
- Remove the old `graphLayout` and its constants from `page.js`; import `graphLayout` from `./model.mjs`. Do not rewrite `renderGraph` yet (Task 3) — the old `renderGraph` reads `node.x/node.y` and `edge.x1...`; the new nodes carry those plus `width`/`height`, so it still runs, just with card-sized positions.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `node --test "board/ui/test/*.test.mjs"` — Expected: all pass (92 existing plus the new ones, minus the replaced test).

- [ ] **Step 5: Commit**

```bash
git add board/ui/js/model.mjs board/ui/js/page.js board/ui/test/graph.test.mjs
git commit -m "Lay out the graph as Scotty does: epic columns and layers (ou-9s6.5)"
```

---

### Task 3: Page — card nodes, graph header, spotlight, fit

**Files:**

- Modify: `board/ui/js/page.js` (rewrite `renderGraph`; add `state.graph`; `showView` refits the graph)
- Modify: `board/ui/page.css` (graph panel, header, canvas, card nodes, edges, legend)

**Interfaces:**

- Consumes: `graphLayout`, `graphNeighborhood`, `graphDisplayTitle`, `effectiveStatus`, `statusTone`, `openDrawer`.
- Produces: `state.graph = { scope: '', liveOnly: false, spotlight: false, focusId: null }`; `renderGraph(container, issues, byId)` (no `filters` argument). `render()` calls it without filters; `showView('graph')` re-renders the graph for the fit.

- [ ] **Step 1: Rewrite `renderGraph` in `board/ui/js/page.js`**

- Build the header first: `<h2>Dependency graph</h2>`, subtitle `<span class="graph-subtitle">`, scope `<select id="graph-scope" aria-label="Graph scope">` (option `All beads` plus epics excluding `archived`, sorted by `(priority ?? 2)` then `id`, text `${id} · ${title}`), checkbox labels `Spotlight dependencies` and `Live dependencies only` (ids `graph-spotlight`, `graph-live`), and a `Center` button. Subtitle strings exactly as in the spec's Spotlight/Live sections, followed by `· ${nodes.length} beads shown` and, when `hidden > 0`, `· ${hidden} hidden by filter` (that span gets `title="Turn off Live dependencies only to include closed and unlinked beads."`).
- When `state.graph.spotlight`, add a second header row: if `focusId` is set and present in the layout, a clear button `graph-spotlight-clear` showing `${focusId} · ${up} upstream · ${down} downstream`; otherwise the hint `Choose a bead to highlight its blocking chains.`
- Compute `layout = graphLayout(issues, { epicId: state.graph.scope || undefined, liveOnly: state.graph.liveOnly })`. When `layout.nodes.length === 0`, render the header plus an empty state in the canvas: heading `liveOnly && considered > 0 ? 'No live dependencies' : 'No beads to show'`, and a `Show all beads` button (sets `liveOnly = false`, re-renders) when `liveOnly && considered > 0`.
- Canvas: `<div class="graph-canvas">` containing the SVG (existing pan/zoom/wheel/keyboard handlers kept, `touch-action: none` via CSS) and a legend overlay (`blocks`, `parent-child`, `related` swatches).
- Nodes: `<g class="graph-node" data-id tabindex="0" role="button" aria-label="Open ${title}">` with a `<title>` child, then a `<foreignObject x y width height>` holding a `div.graph-node-card`:
  - top row: `span.dot.dot-${statusTone(effectiveStatus(issue, byId))}` (aria-hidden), `span.graph-node-id` (mono, id), type icon `<svg class="icon icon-16" aria-hidden="true"><use href="#icon-..."></use></svg>` (mapping: epic→star, bug→alert, feature→plus, task→circle, decision→file-text, spike→info, chore→minus, gate→clock, default→circle).
  - `div.graph-node-chip` `Outside epic` when `node.outside`.
  - `p.graph-node-title` with `graphDisplayTitle(issue.title)`.
- Spotlight: when on and `focusId` is in the layout, `focus = graphNeighborhood(issues, new Set(layout.nodes.map(n => n.id)), focusId)`. Dim non-active nodes with inline `style.opacity = '0.2'`; add class `is-selected` to the focus node; dim edges whose `${edge.to}->${edge.from}:${edge.type}` is not in `focus.edgeIds` with class `graph-edge-dim`. Blocking edges get class `graph-edge-blocking`; related get `graph-edge-related`; others `graph-edge` only.
- Activation: node click and Enter/Space → if spotlight, set `state.graph.focusId` and re-render the graph only; otherwise `openDrawer(id)`. Node `dblclick` → if spotlight, `openDrawer(id)`. Background click → if spotlight and `focusId`, clear it and re-render.
- Controls: scope select change, both checkboxes, and the clear button all update `state.graph`, clear `focusId`, and re-render the graph only (same `container`). Center re-runs the fit on the current layout.
- Fit: after appending the SVG, if `canvas.clientWidth > 0 && canvas.clientHeight > 0`, compute the node bounding box, set `view.k = clamp(min(w / bboxW, h / bboxH) * 0.8, 0.02, 1)`, centre with `view.x`/`view.y`, and apply the transform. If the canvas has no size (view hidden), leave `{ x: 0, y: 0, k: 1 }`.
- Update `render()` to call `renderGraph(graphContainer, state.issues, state.byId)`; update `showView` to re-render the graph when `view === 'graph'`.

- [ ] **Step 2: Style the new graph in `board/ui/page.css`**

- `#view-graph .panel`: `flex: 1; min-height: 0; display: flex; flex-direction: column;` (the `.panel` base keeps its surface/border).
- `.graph-header`: flex wrap, gap, padding, border-bottom. `.graph-canvas`: `flex: 1; min-height: 0; position: relative`. `.graph-svg`: `position: absolute; inset: 0; width: 100%; height: 100%;` (delete the old `min-height: 480px` rule).
- `.graph-node-card`: `width: 100%; height: 100%; overflow: hidden; display: flex; flex-direction: column; gap: var(--space-1); padding: 9px 11px; background: var(--color-bg); border: 1px solid var(--color-border); border-radius: var(--radius-md); box-shadow: var(--shadow-card); cursor: pointer;` plus `.graph-node.is-selected .graph-node-card { outline: var(--focus-width) solid var(--color-accent); outline-offset: 3px; }`.
- `.graph-node-top` flex row; `.graph-node-id` mono muted; `.graph-node-title` body-strong, `overflow-wrap: anywhere`; `.graph-node-chip` small uppercase muted pill (`background: var(--color-surface)`).
- Edges: `.graph-edge { stroke: var(--color-muted); stroke-width: 1.6; }`, `.graph-edge-blocking { stroke: var(--color-warn); stroke-width: 2; stroke-dasharray: 6 4; animation: graph-dash 1s linear infinite; }`, `.graph-edge-related { stroke: var(--color-accent); stroke-dasharray: 5 4; }`, `.graph-edge-dim { opacity: 0.12; }`, `@keyframes graph-dash { to { stroke-dashoffset: -10; } }`. Delete the old `.graph-dot*`, `.graph-node-hit`, `.graph-node-label`, `.graph-edge-label` rules.
- `.graph-legend`: absolute bottom-centre overlay, flex gap, surface background, border, radius, small text; swatch spans use border-top (solid warn / solid muted / dashed accent).

- [ ] **Step 3: Verify**

Run: `node --test "board/ui/test/*.test.mjs"` — Expected: all pass.
Then serve the worktree UI locally (dev server on port 4173, `BOARD_UI_DIR` pointed at this worktree's `board/ui`) and take headless screenshots at 1280×900 of the board view and the graph view (switch to graph via `--virtual-time-budget` is not interactive; verify the graph by dumping the DOM after `showView` is exercised through the page's own refresh — if the graph renders hidden, use a temporary local copy of the UI with the graph view unhidden for the screenshot only, never committed). Confirm: card nodes with wrapped titles, no overlapping labels, all seven board columns still rendering, no `fetch-error` banner.

- [ ] **Step 4: Commit**

```bash
git add board/ui/js/page.js board/ui/page.css
git commit -m "Render the graph as Scotty does: card nodes, header, spotlight, fit (ou-9s6.5)"
```

---

### Task 4: Board — column-level scroll

**Files:**

- Modify: `board/ui/js/page.js` (`columnElement` wraps cards in `.column-cards`)
- Modify: `board/ui/page.css` (fixed-height flex layout, `.column-cards` scrolls)

**Interfaces:**

- Consumes: none new. `columnElement` keeps `section.column[data-column][data-droppable]`, `.column-head` first child; cards and the `.column-empty` paragraph move into a new `.column-cards` div.

- [ ] **Step 1: Wrap the cards**

In `columnElement`, append the head, then a `div.column-cards` holding the empty paragraph or the cards. Drag-and-drop handlers use `closest('.column')` and are unaffected.

- [ ] **Step 2: Make columns scroll, not the page**

In `board/ui/page.css`:

- `body { display: flex; flex-direction: column; height: 100dvh; overflow: hidden; }` (keep `min-height: 100dvh`).
- `.bar { flex: none; }`
- `.page { flex: 1; min-height: 0; display: flex; flex-direction: column; }` (keep padding, max-width, margin).
- `.view { flex: 1; min-height: 0; display: flex; flex-direction: column; }`
- `.board { flex: 1; min-height: 0; }` (keep `display: flex`, `overflow-x: auto`, gap).
- `.column { flex: 1 1 0; min-width: 240px; min-height: 0; display: flex; flex-direction: column; }` (keep background/border/padding; remove `display: grid` / `align-content`).
- `.column-head { flex: none; }`
- `.column-cards { flex: 1; min-height: 0; overflow-y: auto; display: grid; gap: var(--space-2); align-content: start; }`
- `#view-needs-you .panel { flex: 1; min-height: 0; overflow-y: auto; }`

- [ ] **Step 3: Verify**

Run: `node --test "board/ui/test/*.test.mjs"` — Expected: all pass.
Headless check against the served worktree UI: dump the DOM and confirm every `.column` contains exactly one `.column-cards` wrapping its cards; take a 1280×900 screenshot and confirm the column heads stay at the top with cards filling the column height (scrollbars visible on the Done column).

- [ ] **Step 4: Commit**

```bash
git add board/ui/js/page.js board/ui/page.css
git commit -m "Scroll board columns independently, not the page (ou-9s6.5)"
```

---

### Task 5: Full verification, serve locally, open PR

**Files:** none (verification and delivery only).

- [ ] **Step 1: Run the full verification**

Run: `node --test "board/ui/test/*.test.mjs"`, `scripts/tokens-copy.sh --check board/ui/tokens.css`, `python3 -I scripts/brand_copy.py --check --source . --tokens board/ui/tokens.css board/DESIGN.md`. Expected: all pass / exit 0.

- [ ] **Step 2: Serve locally and screenshot both views**

Restart the dev server on port 4173 with `BOARD_UI_DIR` pointing at this worktree's `board/ui` (kill the previous instance by PID first). Headless Chromium at 1280×900: board view and graph view (unscoped and, via a temporary unhidden-graph copy in `/tmp`, epic-scoped). Confirm card nodes, legend, checkboxes, and column scrollbars; no console errors, no `fetch-error` banner.

- [ ] **Step 3: Push and open the PR**

```bash
scripts/as-bot.sh ouroboric git push origin ou-9s6.5-graph-redesign
scripts/pr-open.sh ouroboric --base main --head ou-9s6.5-graph-redesign --title "Redesign graph view like Scotty (ou-9s6.5)" --body-file <body.md>
```

Then mark the item `review`: `scripts/beads.sh update ou-9s6.5 --status review`. Do not merge.
