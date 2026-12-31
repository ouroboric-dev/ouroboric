---
target: board/ui-react/index.html
total_score: 23
max_score: 40
p0_count: 0
p1_count: 5
p2_count: 9
p3_count: 2
title: "Board · Ouroboric"
timestamp: 2026-12-31T15-06-31Z
slug: ui-react-index-html
---
# Critique — board/ui-react/index.html (React build, ou-9s6.7)

Degraded single-context run: Assessment A (design review) and Assessment B (detector evidence) done by one agent, sequentially. Console errors unmeasured (no console capture in the shot/detect harness); horizontal overflow measured via detector and visually. Epic tree, drawer and command palette inspected by code only (the shot tool cannot click; `epicsId` is in-memory only, so the tree is not URL-addressable).

Target: `http://localhost:5173/` (Vite dev server, `/api` proxied to the local tracker; 230 issues). Screenshots in the run's local folder: Board, Epics index, Graph, Needs You, `/issue/ou-9s6.6`, `/issue/ou-4rb`, each at 1280x900 and 390x844.

## Design Health Score

| # | Heuristic | Score | Key Issue |
| --- | --- | --- | --- |
| 1 | Visibility of system status | 3 | Updated time, counts, zoom %; drag and primary actions give no confirmation |
| 2 | Match system / real world | 3 | Status filter contradicts displayed Blocked/Ready |
| 3 | User Control and Freedom | 2 | New/Sign-in are dead ends; epic selection lost on refresh; drag to Done unconfirmed |
| 4 | Consistency and Standards | 2 | Drawer renders raw Markdown; three different "open" targets |
| 5 | Error Prevention | 2 | Two-step close/discard good; drag to Done closes immediately |
| 6 | Recognition Rather Than Recall | 2 | Shortcuts footer-only; no scroll affordance on the board rail |
| 7 | Flexibility and Efficiency | 2 | `n` dead; no sort, no bulk actions |
| 8 | Aesthetic and Minimalist Design | 2 | Fixed 192px sidebar squeezes 390px badly; empty rail wastes a column |
| 9 | Error Recovery | 3 | Plain-language errors, Retry, pending queue; Sign-in toggle falsely reports success |
| 10 | Help and Documentation | 2 | About dialog and footer legend good; nothing contextual on record pages |
| **Total** | | **23/40** | **Acceptable** |

## Design specificity verdict

Partly authored, mostly a competent generic tracker. The derivations are unmistakably this product's (epic descendant progress, derived Blocked, Needs You gates, mono `bd` ids, Literata headings on the brand palette). The chrome is stock shadcn/Tailwind, and orange is spent on every progress bar in the app, diluting the brand's "one gate = a human decides" meaning. The detector's only source finding is the brand-mandated Inter, a false positive.

## What's working

- Record pages are genuinely good: headings, paragraphs, ordered lists and inline code render properly — the vanilla raw-Markdown P1 is fixed on this surface. Facts are a clean definition list.
- Graph fits on desktop and its icons render: all 9 beads of the default smallest epic are visible at 1280x900 at 100% zoom; `computeGraphFit` has no zoom floor.
- Needs You is honest: the empty state is correct for the live data (the only `needs-human` item is closed; no open gates).

## Priority issues

- **[F3 · P1] `+ New` does nothing, anywhere.** `src/App.tsx` renders `<Shell />` with no `onNewIssue`; no create form exists; `useCreateIssue` is only wired into the pending-retry path. The header button, the `n` key and the palette's "New issue" entry are all no-ops. Fix: build the create form, or remove the affordance.
- **[F4 · P1] "Sign in" only flips a label.** `src/components/Shell.tsx` toggles a sessionStorage flag nothing else reads. Clicking it reads "Signed in" with no authentication. Fix: link to the real Access sign-in URL, or drop the button and rely on the 401/pending flow.
- **[F2 · P1] The Drawer shows raw Markdown.** Description/Notes render as `String(...)` — `## Why`, `- [ ]`, backticks and all — on every surface that opens a drawer. The record page uses the `Markdown` component; the drawer should too.
- **[F1 · P1] The 390px layout is squeezed, not responsive.** The sidebar is an unconditional `w-48`; the header wraps to three rows, leaving about 198px of main content. Graph `h1` overflows by 59px and issue pages by 28–58px. Fix: collapse the sidebar below 960px, `min-w-0`/`max-w-full` on selects, `break-word` on code.
- **[F11 · P1] Dragging a card to Done closes it with no confirmation and no undo.** `src/views/Board.tsx` closes immediately; Undo exists only inside the Drawer. Fix: confirm, or show a dismissible "Closed — Undo" banner.

## All findings

| ID | P | H | Where | What | Fix |
| --- | --- | --- | --- | --- | --- |
| F1 | P1 | 8, 6 | Shell, all pages @390 | Fixed `w-48` sidebar + wrapping header leaves ~198px main; controls clipped | Responsive nav below 960px; `min-w-0`/`max-w-full` on selects; `break-word` on code |
| F2 | P1 | 4 | `Drawer.tsx` | Description/Notes rendered as raw `String()` — Markdown symbols visible | Render with the `Markdown` component, as `Issue.tsx` does |
| F3 | P1 | 3, 7 | `App.tsx`, `Shell.tsx` | `+ New`, `n`, palette New all call an unset handler; no create form | Wire a create form, or remove the three affordances |
| F4 | P1 | 3, 9 | `Shell.tsx`, `store/ui.ts` | Sign-in toggles a local flag; button reads "Signed in" with no auth; flag consumed nowhere | Link to Access sign-in, or remove the toggle and rely on the 401/pending flow |
| F5 | P2 | 2, 4 | `Board.tsx`, `model.ts` | Status filter uses raw `displayStatus`; columns/cards use derived `effectiveStatus`. "Blocked" never offered; "Ready" includes blocked issues | Build options and filter from `effectiveStatus(issue, byId)` |
| F6 | P2 | 8, 6 | `Board.tsx` | Empty Backlog+Pinned merge into "Other" but still take a full `flex-1` `min-w-72` column; In-progress card cut at 1280 with no scroll affordance | Slim the empty rail; add scroll-edge fade/peek |
| F7 | P2 | 3, 8 | `Epics.tsx` | Epic tree has no H1, title or progress — breadcrumb only; "No epic" repeats all no-epic-ancestor issues under every epic | Add H1 + progress; show orphans once |
| F8 | P2 | 8 | `Graph.tsx` | Edges converge on each node's midpoint; "Child of" repeated on every parent-child edge and overlapping the fan | Orthogonal/curved routing; label each edge kind once |
| F9 | P2 | 2, 8 | `Markdown.tsx` | Subset drops bold/italic, blockquotes, tables, nested lists; every line becomes its own `<p>`; unbroken code overflows at 390 | Add bold/italic + `break-word`; join wrapped lines into paragraphs |
| F10 | P2 | 4 | Cards/Graph/Epics rows → Drawer; palette + breadcrumbs → full page | Same action ("open an issue") does different things depending on entry point | Pick one primary target per context and label it |
| F11 | P1 | 5, 3 | `Board.tsx`, `model.ts` | Drag to Done = immediate close, no confirm, no board-level undo | Confirm dialog or Undo banner after a drag-close |
| F12 | P2 | 8, 6 | `Board.tsx` | Seven filters + Show Done at once; the active-filter count line starts with a stray " · " | Group filters; fix the stray separator |
| F13 | P2 | 6, 10 | `Shell.tsx`, `CommandPalette.tsx` | Shortcuts footer-only; nav buttons show no key hints; palette `inputRef` never focuses the input | Add visible hints / `aria-keyshortcuts`; focus the palette input on open |
| F14 | P3 | 4 | `Issue.tsx` | Root issues render their own title as plain text above the H1 — the title appears twice | Hide the breadcrumb nav when there are no ancestors |
| F15 | P3 | 8 | `Epics.tsx` | Epics index sorted by id only; closed and open epics indistinguishable apart from the bar | Sort open epics first, or show a status label |
| F16 | P3 | 1 | `NeedsYou.tsx` | Needs You cards render the raw description string — same latent Markdown bug as F2, unobserved because the list is empty | Render an excerpt or `Markdown` |

## Persona red flags

- **Alex (power user):** shortcuts 1–4, `/`, `r`, `t`, graph arrows/`+`/`−`/`0` are real, but `n` (New) is dead, the palette lists all 230 issues ungrouped, and there is no sort or bulk action.
- **Jordan (first-timer):** About is a genuine glossary and the board copy is plain, but "Sign in" flipping to "Signed in" and a `+ New` that does nothing teach distrust; seven filters compete with the actual board.
- **Sam (accessibility):** 44px targets, labelled controls, `aria-current`, skip link, status by text not dot colour alone — solid. But the Drawer focuses the Close (X) button first, graph nodes are `role="button"` inside SVG, and the skip link shifts layout by 135px on focus.
- **Casey (mobile):** the sidebar squeeze is the whole story — primary content is half-width, Graph controls are clipped, the header pushes the canvas below the fold.
- **Guest reader:** record pages and the Epics index are the front door the product promises; the Drawer they land in shows raw Markdown (F2).
- **Signed-in writer:** edit/move/close are present and the pending-queue design is thoughtful, but create and sign-in — the two entry points to writing — do not work (F3, F4).

## Since last run (vanilla, 30/40)

Fixed in this build: graph fit on desktop and node type icons; Markdown on record pages; Needs You empty state no longer mis-aligns. Repeated: the empty-rail width (vanilla F3, still F6 here); mobile graph fit problems persist in a different form (controls/sidebar squeeze, F1); Drawer focus-to-Close is a new instance of the vanilla drawer-focus finding. Raw Markdown now lives only in the Drawer and Needs You cards — one surface fixed, two not.
