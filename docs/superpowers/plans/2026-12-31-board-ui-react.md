# Board UI in React + TypeScript, Vite, Tailwind and shadcn/ui Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the same board UI as `board/ui/` (Board, Epics, Graph, Needs You, task record pages, drawer peek) in a second stack for comparison, against the same five API routes, the same brand system, and the same behaviour, then critique and audit it.

**Architecture:** A Vite + React + TypeScript app in `board/ui-react/` emitting static assets for the same Cloudflare Worker. TanStack Router owns routes; TanStack Query owns the one unfiltered `GET /api/issues` fetch and all writes; Zustand holds client UI state (filters, graph prefs, pending-action queue, signed-in flag); TanStack Virtual renders large lists (epic tree); dnd-kit drives board drag-and-drop; cmdk provides the command palette. shadcn/ui components on Radix primitives, Tailwind CSS v4 with the brand tokens mapped as CSS variables. The pure model is ported from `board/ui/js/model.mjs` to TypeScript and pinned by vitest, failing-first.

**Tech Stack:** React 19, TypeScript, Vite, Tailwind CSS v4, shadcn/ui + Radix, TanStack Router/Query/Virtual, Zustand, dnd-kit, cmdk, lucide-react, vitest.

**Spec:** Tracker item `ou-9s6.7` (stack specified by the operator). Grounding: `board/api-contract.md`, `board/PRODUCT.md`, `board/DESIGN.md`, the merged vanilla build at `origin/main` (`808d030`), and the critique/audit of that build (`.impeccable/records/{critique,audit}/2026-12-31T14-32-58Z__ui-index-html*.md` — the React build must not repeat their P1/P2 findings).

## Global Constraints

- `board/ui/` is untouched; this is a comparison build. Do not delete or replace the shipped UI.
- No backend or Worker changes. The five routes in `board/api-contract.md` only; one unfiltered `GET /api/issues` fetch, all filtering/derivation client-side.
- Brand system pinned: tokens only, copied by `scripts/tokens-copy.sh` into `board/ui-react/src/tokens.css` (never hand-edit; `--check` must pass). No hex colours in component CSS or Tailwind theme — map Tailwind colours to the `var(--…)` tokens. Self-hosted variable woff2 for Inter, JetBrains Mono, Literata; logo and favicon as-is; Lucide icons only (lucide-react).
- WCAG 2.2 AA: Radix Dialog for the drawer (initial focus on open, focus trap), skip link, labelled controls, status never by colour alone, ≥44px targets on coarse pointers.
- Fixes from the vanilla critique/audit are requirements, not options: safe markdown subset on record pages (F2), one title on issue pages (F3), `justify-self: start` Edit button (F4), absolute dates + Labels fact + Back link (F8), keyboard order = sidebar order (F5), graph fit from canvas bounds with no zoom floor above the fit (F1), dimmed rows must keep ≥4.5:1 text contrast.
- Writes go through TanStack Query mutations; never render a write's payload, always invalidate/refetch. 401 stores the pending action in a localStorage queue (port the vanilla queue semantics), with manual Retry and Discard on return.
- Failing test first for every pure helper and every component behaviour that can be pinned without a browser. `npm run test` (vitest) and `npm run build` (tsc + vite) must pass.

## Review Focus

1. Graph fit on first paint at 1280 and 390 (the vanilla P1): fit zoom must be `min(w/bboxW, h/bboxH)` with padding, never floored above the fit; refit after data loads and on resize.
2. Drawer initial focus and trap (vanilla audit P1).
3. Markdown rendering must escape HTML (textContent-equivalent safety) — no `dangerouslySetInnerHTML` with unescaped input.
4. 401 pending-action queue survives a reload and replays in order.
5. Deep link `#/issue/<id>` — the React build uses path routing `/issue/<id>`; hash deep links from the vanilla build must still land (redirect `#/issue/<id>` → `/issue/<id>` on boot).
6. `npm run build` emits only static assets (no server runtime); the Worker serves `dist/` as-is.

---

### Task 1: Scaffold the Vite + React + TypeScript app and brand assets

**Files:**

- Create: `board/ui-react/` (package.json, vite.config.ts, tsconfig.json, index.html, src/main.tsx, src/App.tsx)
- Create: `board/ui-react/src/tokens.css` (via `scripts/tokens-copy.sh`)
- Copy: `board/ui/fonts/` → `board/ui-react/public/fonts/`; `board/ui/logo/` → `board/ui-react/public/logo/`
- Test: none yet (scaffold smoke: `npm run build` succeeds)

**Interfaces:** Produces the dev/build scripts and a router shell rendering a placeholder; Vite proxies `/api` to `http://127.0.0.1:4177` for local verification.

- [ ] **Step 1: Scaffold** with `npm create vite@latest` equivalents pinned in package.json (React + TS template), install the stack: react, react-dom, @tanstack/react-router, @tanstack/react-query, zustand, @tanstack/react-virtual, @dnd-kit/core, @dnd-kit/sortable, @dnd-kit/utilities, cmdk, lucide-react, class-variance-authority, clsx, tailwind-merge; dev: @tailwindcss/vite, tailwindcss, @types/react, @types/react-dom, vitest, @testing-library/react, @testing-library/jest-dom, jsdom, typescript, vite, @vitejs/plugin-react.
- [ ] **Step 2: Wire Tailwind v4** via `@tailwindcss/vite` and an `@import "tailwindcss"` stylesheet that maps Tailwind theme colours/fonts to the brand tokens (`@theme inline` with `var(--color-…)`), and copies tokens.css first with `scripts/tokens-copy.sh board/ui-react/src/tokens.css` (check the script's argument form; the copy header names the source commit).
- [ ] **Step 3: Fonts and logo** — `@font-face` rules pointing at `/fonts/…` in public; logo `<img>` with light/dark variants swapped by a `data-theme` script (port `board/ui/mode.js` behaviour into a small `theme.ts`).
- [ ] **Step 4: Router shell** — TanStack Router code-based routes for `/`, `/epics`, `/graph`, `/needs-you`, `/issue/$id` rendering placeholder pages; a hash-redirect on boot (`#/issue/<id>` → `/issue/<id>`).
- [ ] **Step 5: Verify** `npm install`, `npm run build` succeeds, `npm run dev` serves the shell. Commit by path: "Scaffold the React board UI (ou-9s6.7)".

### Task 2: Port the model and API layer, failing tests first

**Files:**

- Create: `board/ui-react/src/model/` (columns, status, dependencies, epics, needsYou, filtering — ported from `board/ui/js/model.mjs`, including `epicDescendantProgress`, `childrenOf`, `epicTree`, `ancestorChain`, `isOrphan`, `issueDependencies`, `blockingDeps`, `isBlocked`, `columnOf`, `filterIssues`, `displayStatus`, `priorityLabel`, `typeLabel`)
- Create: `board/ui-react/src/api/` (client with the five routes, ApiError with status, 401 pending-action queue in localStorage, show-unwrapping)
- Test: `board/ui-react/src/model/*.test.ts`, `board/ui-react/src/api/*.test.ts` (vitest)

**Interfaces:** Consumes raw `bd list --json` arrays defensively (only `id`, `title`, `status` guaranteed). Produces typed `Issue`/`Dependency` shapes and the helpers the views use; `useIssues`/`useIssue`/`useIssueMutations` hooks wrap the client with TanStack Query.

- [ ] **Step 1: Write failing vitest cases** porting the vanilla `model.test.mjs` and `api.test.mjs` assertions (cycle guards, closed-blocker inclusion, parent-child exclusion from dependents, priority-then-id sorting, descendant progress, column order, pending-queue head/tail semantics, non-JSON 2xx → 401, non-JSON non-2xx keeps status).
- [ ] **Step 2: Run and confirm failure.**
- [ ] **Step 3: Implement** the model and API client, then the Query hooks.
- [ ] **Step 4: Run `npm run test`** — all pass. Commit: "Port the model and API layer to TypeScript (ou-9s6.7)".

### Task 3: Shared shell, shadcn/ui components, and the store

**Files:**

- Create: `board/ui-react/components.json` (shadcn config), `board/ui-react/src/components/ui/` (button, select, input, checkbox, dialog, badge, label — shadcn on Radix), `src/components/Shell.tsx` (top bar, sidebar nav with aria-current, footer keyboard legend), `src/store/ui.ts` (Zustand: filters, graph prefs keyed by scope/liveOnly/node count/bounds, epicsId, signed-in flag, pending queue UI state), `src/components/CommandPalette.tsx` (cmdk: issue search by title/ID, view jumps, New/Refresh actions).

**Interfaces:** Produces `Shell` (nav → Router links), `useUiStore`, and the palette opened by `/` and Ctrl/⌘+K.

- [ ] **Step 1: Add shadcn components** with the CLI (`npx shadcn@latest add …`) or by hand from the shadcn source, themed to tokens only.
- [ ] **Step 2: Implement Shell + store + palette**; keyboard order in the footer matches the sidebar (Epics, Board, Graph, Needs You); skip link as first body element.
- [ ] **Step 3: Tests** for store reducers (filter clearing, graph-prefs keying) and palette filtering. Run `npm run test`. Commit: "Add shell, shadcn components, store and command palette (ou-9s6.7)".

### Task 4: Board view with dnd-kit and the drawer peek

**Files:**

- Create: `src/views/Board.tsx` (columns Backlog/Pinned/Ready/Blocked/In progress/In review/Unknown/Done, column-level scroll, drag via dnd-kit, drop rules matching the vanilla `dropAction`: Blocked non-droppable, Done = close route, Ready writes `open`), `src/components/Drawer.tsx` (Radix Dialog, actions-first: Move-to select + Move, Open full task → `/issue/<id>`, labels/assignee edit form, two-step Close naming the issue, Reopen, gate banner, undo banners, initial focus on open), `src/components/IssueCard.tsx`.

**Interfaces:** Consumes `useIssues` + model helpers; mutations invalidate the list and re-fetch (never render payloads).

- [ ] **Step 1: Failing tests** for drop-action mapping (port `drop.test.mjs`) and drawer status options.
- [ ] **Step 2: Implement Board + Drawer.** Drawer is a dialog whose initial focus lands on Close; Move no-op shows "No changes to save."; success shows Undo.
- [ ] **Step 3: Run tests + build.** Commit: "Add Board with dnd-kit and the actions-first drawer (ou-9s6.7)".

### Task 5: Epics view and task record page

**Files:**

- Create: `src/views/Epics.tsx` (index: every epic sorted by id with descendant progress; tree: recursive children via `epicTree`, grouped by display status in board order, closed dimmed with ≥4.5:1 meta contrast, "No epic" section; large trees virtualised with TanStack Virtual), `src/views/Issue.tsx` (`/issue/$id`: breadcrumb from `ancestorChain`, one title only, `<dl>` facts with absolute dates + Labels, gate banner, markdown-subset Description/Notes, Blockers, Dependents, Children, Close reason via `drawerFields` rule, Edit opens drawer, Back to last view, not-found and error states).

**Interfaces:** Consumes model helpers and `useIssue` (list first, `api.show` fallback once, cached in Query).

- [ ] **Step 1: Failing tests** for the markdown subset (escaping, headings, lists, checkboxes, inline code, links) and `drawerFields`-equivalent close-reason rule.
- [ ] **Step 2: Implement Epics + Issue views.**
- [ ] **Step 3: Run tests + build.** Commit: "Add Epics view and task record page (ou-9s6.7)".

### Task 6: Graph and Needs You views

**Files:**

- Create: `src/views/Graph.tsx` (two layouts ported from the vanilla build: unscoped epic columns + loose-bead grid; scoped dependency layers by longest path over blocking + parent-child; `<foreignObject>` card nodes; edge styling by type with legend; pan/zoom + Center; scope select excluding `archived`; Live dependencies only; Spotlight dependencies walking blocking + parent-child over visible beads, closed included; fit from canvas bounds with no floor above the fit, refit after load and on resize; zoom readout), `src/views/NeedsYou.tsx` (gates `issue_type: gate` + `await_type: human` unblocked first, then `needs-human`/`human` labels; read-only, drawer on click).

**Interfaces:** Consumes model helpers; graph prefs persisted in sessionStorage keyed as in the vanilla build.

- [ ] **Step 1: Failing tests** for graph layering, scope filtering, live-only visibility, and spotlight neighbourhood (port `graph.test.mjs`).
- [ ] **Step 2: Implement Graph + Needs You.**
- [ ] **Step 3: Run tests + build.** Commit: "Add Graph and Needs You views (ou-9s6.7)".

### Task 7: Verify, critique, audit, record, open the PR

- [ ] **Step 1: Full verification.** `npm run test`, `npm run build`, `node --check`-equivalent (tsc via build), `scripts/tokens-copy.sh --check board/ui-react/src/tokens.css`, and `python3 -I scripts/brand_copy.py --check --source . --tokens board/ui-react/src/tokens.css board/DESIGN.md` if the checker accepts the new tokens path (otherwise record the reason). Headless pass with the dev server proxying `/api`: Board, Epics index, an epic tree, Graph, Needs You, `/issue/ou-9s6.6`, `/issue/does-not-exist` at 1280 and 390; no console errors, no horizontal overflow.
- [ ] **Step 2: Impeccable critique and audit** of the React build (delegated, read-only), reports saved via `scripts/impeccable-record.py` with sidecars.
- [ ] **Step 3: Push and open the PR** via `scripts/as-bot.sh ouroboric` and `scripts/pr-open.sh ouroboric` with `ou-9s6.7` in the title; mark `ou-9s6.7` review. Do not merge.
