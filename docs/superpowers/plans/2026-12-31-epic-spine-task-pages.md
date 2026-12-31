# Epic Spine and Task Record Pages Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an Epics front door (index + recursive tree) and a dedicated task page at `#/issue/<id>`, with the drawer promoted to an actions-first peek.

**Architecture:** Pure model helpers in `board/ui/js/model.mjs` derive epic trees, descendant progress, orphans and dependency direction from the one unfiltered `GET /api/issues` fetch. `board/ui/js/page.js` renders the new `epics` view and `issue` view from `state.issues`/`state.byId`; hash routing selects the issue view. Writes stay on the five contract routes through `performAction`.

**Tech Stack:** No-build static HTML/CSS/JS; `node --test` for pure helpers; brand tokens only; Lucide sprite already in `index.html`.

**Spec:** Direction A locked in the shape round (2026-12-31), recorded in tracker item `ou-9s6.6`. Grounding: `board/api-contract.md`, `board/PRODUCT.md`, `board/DESIGN.md`.

## Global Constraints

- No hex colours in `page.css`; brand tokens only (`scripts/tokens-copy.sh --check board/ui/tokens.css` and `python3 -I scripts/brand_copy.py --check --source . --tokens board/ui/tokens.css board/DESIGN.md` must pass).
- No new runtime dependencies; no build step; no backend or Worker changes.
- One unfiltered `GET /api/issues` fetch; all derivation client-side. The dedicated page may fall back to `api.show(id)` only when the id is absent from the list.
- Writes go through `performAction`; never render a write's payload, always re-fetch.
- Brand-approved icons only: reuse the `#icon-*` sprite in `index.html`.
- WCAG 2.2 AA: dialog roles and Tab trap as today; every control labelled; status never by colour alone.
- Landing view stays Board. Epic grouping uses the `parent` field. Closed tasks appear dimmed in epic sublists.

## Review Focus

1. Cyclic `parent` chain (A's parent is B, B's parent is A): tree walks and ancestor walks must terminate, not loop or stack-overflow.
2. Issue whose `parent` id is absent from the list: treated as an orphan, no crash, no broken link.
3. Deep link `#/issue/<unknown>`: not-found state, not a blank page or console error.
4. Hash change while the drawer is open: the issue page renders from state; the drawer is not destroyed by the render.
5. Issue with no description, notes or labels: those sections are omitted, not empty boxes.

---

### Task 1: Model helpers — epic tree, progress, orphans, dependency direction

**Files:**

- Modify: `board/ui/js/model.mjs`
- Test: `board/ui/test/model.test.mjs` (append)

**Interfaces:**

- Consumes: existing `descendantsOf(epicId, issues)`, `displayStatus(status)`, `columnOf` ordering via `COLUMNS`.
- Produces:

  - `epicDescendantProgress(epicId, issues) -> { closed, total }` — over all descendants via `descendantsOf`, not just direct children.
  - `childrenOf(parentId, issues) -> Issue[]` — direct children by `parent`, sorted by `priority` ascending (missing priority last), then `id`.
  - `epicTree(epicId, issues) -> { issue, children }` — recursive nesting from `childrenOf`, cycle-guarded by a visited set; the root `issue` is looked up from `issues`.
  - `ancestorChain(issue, byId) -> Issue[]` — parents from the immediate parent up to the root, cycle-guarded; empty when no parent or parent absent from `byId`.
  - `isOrphan(issue, byId) -> boolean` — true when the issue is not an epic and `ancestorChain` reaches no epic.
  - `issueDependencies(issue, issues) -> { blockers, dependents }` — blockers: this issue's own `dependencies` of blocking type (`blocks`, `conditional-blocks`, `waits-for`), each `{ id, title, kind }` sorted by `id`, closed targets included; dependents: every other issue whose `dependencies` record has `depends_on_id === issue.id` and a type other than `parent-child`, each `{ id, title, kind, status }` sorted by `id`.

- [ ] **Step 1: Write the failing tests** in `board/ui/test/model.test.mjs` for each helper, including: descendant progress counts grandchildren; `childrenOf` sorts P0 before P2 before missing priority, ties by id; `epicTree` nests two levels and terminates on a parent cycle; `ancestorChain` stops at a missing parent and on a cycle; `isOrphan` is false for a task under an epic, true for a task under a plain task and for a parentless task, false for an epic; `issueDependencies` separates blockers from dependents, excludes `parent-child` from dependents, and includes a closed blocker.

- [ ] **Step 2: Run the tests and confirm they fail**

Run: `node --test "board/ui/test/model.test.mjs"`
Expected: FAIL — helpers not exported.

- [ ] **Step 3: Implement the helpers in `board/ui/js/model.mjs`** with the signatures above, reusing `descendantsOf` and the blocking-type set already in the file.

- [ ] **Step 4: Run the full suite**

Run: `node --test "board/ui/test/*.test.mjs"`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add board/ui/js/model.mjs board/ui/test/model.test.mjs
git commit -m "Add epic tree, orphan and dependency-direction model helpers (ou-9s6.6)"
```

---

### Task 2: Epics view — index and recursive tree

**Files:**

- Modify: `board/ui/index.html` (sidebar button first, `<section id="view-epics">` with `<div id="epics" class="panel">`)
- Modify: `board/ui/js/page.js` (`renderEpics`, `state.epicsId`, wire `render()`, `showView`, `viewControls`, `VIEW_SUBTITLES`, keyboard `4`)
- Modify: `board/ui/page.css` (`.epic-row`, `.epic-tree`, `.epic-group`, `.task-row`, `.dimmed`, breadcrumb)
- Test: `board/ui/test/render.test.mjs` (append `viewControls('epics')` assertion)

**Interfaces:**

- Consumes from Task 1: `epicDescendantProgress`, `epicTree`, `childrenOf`, `isOrphan`.
- Produces: `export function renderEpics(container, issues, byId)`; `state.epicsId` (open epic id or `undefined`); `viewControls('epics')` returns `{ board: false, graph: false }`.

- [ ] **Step 1: Write the failing test** — `viewControls('epics')` deep-equals `{ board: false, graph: false }` (and existing views unchanged).

- [ ] **Step 2: Run it and confirm it fails** (`viewControls` currently falls through to board controls).

- [ ] **Step 3: Add the markup and `renderEpics`.** Index mode (`state.epicsId` unset): one row per epic (`issue_type === 'epic'`), sorted by id, showing title, id, descendant progress `closed/total` with a `.progress` bar; clicking a row sets `state.epicsId` and re-renders. Tree mode: breadcrumb "Epics / `<epic title>`" (Epics link clears `state.epicsId`); children rendered recursively via `epicTree`, grouped by `displayStatus` in the order Backlog, Pinned, Ready, Blocked, In progress, In review, Done, then unknown words; each child is a `.task-row` button (title, id, status, priority) that opens the drawer; closed rows get the `.dimmed` class. A "No epic" section lists `isOrphan` issues the same way. Empty index shows `emptyState('No epics yet')`.

- [ ] **Step 4: Wire it.** `render()` calls `renderEpics` on `#epics` when loaded (and `emptyState` while loading, matching the board). `showView` handles `epics` heading/subtitle; sidebar button and `4` shortcut switch to it; footer keyboard line gains `4` Epics. `render()`'s focus preservation already keys on `data-id` — task rows carry `data-id`.

- [ ] **Step 5: Run the suite, brand checks, and verify headlessly** — restart the dev server on `BOARD_UI_DIR` pointing at this worktree; screenshot Epics index and an open epic tree at 1280 and 390; confirm no console errors and no horizontal overflow.

- [ ] **Step 6: Commit**

```bash
git add board/ui/index.html board/ui/js/page.js board/ui/page.css board/ui/test/render.test.mjs
git commit -m "Add Epics view: index and recursive tree (ou-9s6.6)"
```

---

### Task 3: Drawer becomes an actions-first peek

**Files:**

- Modify: `board/ui/js/page.js` (`renderDrawer` action bar; move the status select out of the edit form)
- Test: `board/ui/test/drawer.test.mjs` (assert `drawerStatusOptions` unchanged — the bar reuses it; no new pure helper)

**Interfaces:**

- Consumes: `drawerStatusOptions`, `patchBody`, `performAction`, `DRAWER_STATUSES`.
- Produces: drawer action bar with the Move-to select, a Move button, and an "Open full task" button linking to `#/issue/<id>`.

- [ ] **Step 1: Restructure `renderDrawer`.** Above the gate banner (or directly under the head), render an action bar: the Move-to `select#drawer-status` (same options and initial value as today) + a primary "Move" button, and an "Open full task" button that sets `location.hash = '#/issue/<id>'`. The edit form below keeps Labels and Assignee only, with "Save changes" sending only those fields. Move submits `patchBody({ status }, { status: issue?.status })`; a no-op shows the existing "No changes to save." note; success uses `performAction` with the same undo pattern as today.

- [ ] **Step 2: Run the suite and confirm no regressions** (drawer tests pin `drawerStatusOptions` and `patchBody`).

- [ ] **Step 3: Verify headlessly** — open a card, confirm the action bar is first, Move changes the status (write-through actor `local-dev`), and "Open full task" lands on the issue page once Task 4 exists; if Task 4 is not yet built, verify the hash is set and defer the landing check to Task 4.

- [ ] **Step 4: Commit**

```bash
git add board/ui/js/page.js
git commit -m "Make the drawer an actions-first peek with a full-task link (ou-9s6.6)"
```

---

### Task 4: Dedicated task page at `#/issue/<id>`

**Files:**

- Modify: `board/ui/index.html` (`<section id="view-issue">` with `<div id="issue-page">`)
- Modify: `board/ui/js/page.js` (`parseIssueHash`, `renderIssuePage`, hash handling in `init`/`render`, `showView('issue')` path)
- Modify: `board/ui/page.css` (`.issue-page`, `.breadcrumb`, `.issue-facts`, `.issue-section`, prose)
- Test: `board/ui/test/render.test.mjs` (append `parseIssueHash` cases)

**Interfaces:**

- Consumes from Task 1: `ancestorChain`, `childrenOf`, `issueDependencies`, `epicDescendantProgress` (progress line for epics); existing `drawerFields`, `depKindLabel`, `relativeTime`, `displayStatus`, `priorityLabel`, `typeLabel`.
- Produces: `export function parseIssueHash(hash) -> string | null` (`'#/issue/ou-1'` → `'ou-1'`, anything else → `null`); `renderIssuePage(container, issue, issues, byId)`; hash state `state.issueId`.

- [ ] **Step 1: Write the failing tests** for `parseIssueHash`: `'#/issue/ou-9s6.6'` → `'ou-9s6.6'`; `'#/issue/'`, `'#'`, `''`, `'#/graph'` → `null`.

- [ ] **Step 2: Run and confirm failure.**

- [ ] **Step 3: Implement routing.** `init` adds a `hashchange` listener: when `parseIssueHash` matches, set `state.issueId`, show `view-issue` (all other sections hidden, sidebar `aria-current` cleared, heading = issue title once known, else "Task"); when the hash is cleared, restore the last non-issue view. `render()` calls `renderIssuePage` when `state.issueId` is set: from `state.byId` when present; when absent and loaded, try `state.api.show(id)` once (loading state first, not-found state on 404, error state otherwise).

- [ ] **Step 4: Implement `renderIssuePage`.** Breadcrumb from `ancestorChain` (each ancestor a link to its `#/issue/<id>`; last crumb is the title). Facts: ID, type, status, priority, assignee, created/updated/started/closed (existing `relativeTime` rows). Gate banner when the issue is a gate, reusing the drawer's copy. Sections, each omitted when empty: Description, Notes (prose, `white-space: pre-wrap`), Blockers, Dependents, Children (via `childrenOf`, priority-then-id), Close reason (via `drawerFields`). Epic issues get a descendant-progress line. An "Edit" button opens the drawer for the issue.

- [ ] **Step 5: Run the suite, brand checks, verify headlessly** — deep link `#/issue/ou-9s6.6` (real data), `#/issue/does-not-exist`, a closed issue with a close reason, and a write from the page's Edit → drawer → Save, confirming the page re-renders. Screenshots at 1280 and 390.

- [ ] **Step 6: Commit**

```bash
git add board/ui/index.html board/ui/js/page.js board/ui/page.css board/ui/test/render.test.mjs
git commit -m "Add the dedicated task page at #/issue/<id> (ou-9s6.6)"
```

---

### Task 5: Verify, record and open the pull request

**Files:**

- Modify: none expected (fix only on failure).

- [ ] **Step 1: Full verification.** `node --test "board/ui/test/*.test.mjs"`, `node --check board/ui/js/page.js`, brand checks, and a headless pass over Board, Epics, Graph and a task page at 1280 and 390 (no console errors, no horizontal overflow).

- [ ] **Step 2: Push and open the PR** via `scripts/as-bot.sh ouroboric git push origin ou-9s6.6-epic-spine`, then `scripts/pr-open.sh ouroboric --base main --head ou-9s6.6-epic-spine --title "Add epic spine and task record pages (ou-9s6.6)" --body-file <body>`.

- [ ] **Step 3: Mark `ou-9s6.6` review** (`scripts/beads.sh update ou-9s6.6 --status review` or the equivalent the tracker page prescribes) and report the PR URL. Do not merge.
