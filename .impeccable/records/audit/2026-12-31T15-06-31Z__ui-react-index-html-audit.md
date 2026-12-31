---
target: board/ui-react/index.html
total_score: 12
max_score: 20
p0_count: 0
p1_count: 6
p2_count: 6
p3_count: 3
title: "Board · Ouroboric"
timestamp: 2026-12-31T15-06-31Z
slug: ui-react-index-html
---
# Audit — board/ui-react/index.html (React build, ou-9s6.7)

Read-only audit. Target: `http://localhost:5173/` — `board/ui-react/` at `60af534` (branch `ou-9s6.7-react`), real tracker data (230 issues). Screenshots: Board, Epics, Graph, Needs You, Issue at 1280x900 and 390x844. Dark mode, drawer/palette open states, open epic tree and Needs You with data were code-audited only (no interaction automation; the live tracker has zero gates/flagged issues).

## Audit Health Score

| # | Dimension | Score | Key Finding |
| --- | --- | --- | --- |
| 1 | Accessibility | 3 | All text pairs pass AA, but graph nodes have no focus indicator and input borders are 1.3:1 |
| 2 | Performance | 2 | Single 628.67 kB chunk, no route code-splitting; virtualization only in Epics |
| 3 | Theming | 3 | Token-only colours, both modes work; focus ring deviates from the brand `text` floor |
| 4 | Responsive Design | 2 | At 390 px, filters and Graph controls overflow the viewport; sidebar eats half the screen |
| 5 | Implementation Integrity | 2 | "New" is dead and "Sign in" is a local toggle; detector findings mostly false positives |
| **Total** | | **12/20** | **Acceptable** |

## Implementation Integrity Verdict

Pass, with two functional holes. The system is coherent and product-specific: one shared `["issues"]` query, token-only styling (zero hex literals in `src/**/*.tsx|ts`), Radix primitives, `bd` JSON in → five derived views out. The detector's findings are mostly false positives (column/card hierarchy, brand Inter, skip-link reveal). But two shipped controls do nothing at all (New, Sign in), which is a real integrity failure, not a detector artefact.

## Executive Summary

- Score: **12/20 (Acceptable).** Issues: P0: 0, P1: 6, P2: 6, P3: 3.
- Top issues: (1) "New" creates nothing — no create form exists anywhere; (2) 390 px filter/Graph controls overflow the viewport; (3) Graph at 390 px shows one column of four; (4) Graph nodes are keyboard-focusable with no visible focus; (5) input/select borders repeat the vanilla 1.3:1 contrast failure; (6) spotlight dimming repeats the vanilla dimmed-contrast failure in the graph.

## Comparison with the vanilla build

| Vanilla P1 (on disk) | React build |
| --- | --- |
| Graph initial fit | Fixed at 1280 — all 9 beads fitted; `computeGraphFit` has no floor. 390 px still shows one column. |
| Drawer initial focus | Fixed — Radix trap/restore plus `onOpenAutoFocus` on the close button. |
| Dimmed-row contrast | Fixed in Epics/Issue children (`text-muted`, 6.6:1 light). Repeated in Graph spotlight dimming, opacity 0.2. |
| Input-border contrast | Repeated — same token, 1.26–1.47:1. |
| No `h1` | Fixed — every view has an `h1`. |
| Graph edge labels overlap | Repeated — labels sit on the line at midpoint −6 px, no halo. |

## Detailed Findings by Severity

### P1 — Major

- **[P1] "New" issue button does nothing.** Location: `src/components/Shell.tsx` (`onClick={() => onNewIssue?.()}`), `src/App.tsx` (`<Shell />` — no handler passed). The `n` shortcut and palette "New" are equally dead. No create form exists in `src/`; `useCreateIssue` is used only by the pending-banner retry. Signed-in users cannot create issues from the board at all.
- **[P1] 390 px: filter controls and Graph controls overflow the viewport.** Location: `src/views/Board.tsx` filter grid (`sm:grid-cols-2`, default `minmax(auto, 1fr)`), `src/views/Graph.tsx` flex-wrap row with native `<select>` min-content width, `src/components/Shell.tsx` fixed `w-48` sidebar (about 49% of a 390 px viewport). Page-level horizontal overflow; WCAG 1.4.10 Reflow.
- **[P1] Graph at 390 px: only one column visible.** Location: `src/views/Graph.tsx` fixed `h-[560px]` canvas; `src/model/graph.ts` 4 layers × 270 px pitch, about 1,050 px bbox, so a true fit needs `k ≈ 0.14`, unreadable. The saved-view key has no viewport dimension.
- **[P1] Graph nodes: keyboard-focusable, no focus indicator.** Location: `src/views/Graph.tsx` (`<g tabIndex={0} role="button">`); no `:focus-visible` rule for `.graph-node` in `src/index.css`. Also no `aria-pressed` for selection, and in spotlight mode opening requires double-click — undiscoverable from the keyboard.
- **[P1] Input/select borders fail non-text contrast (repeated from vanilla).** Location: `src/tokens.css` (`--color-border` `#D8DCE3` light / `#2A303C` dark); consumers in `input.tsx`, `Board.tsx`, `Graph.tsx`, `Drawer.tsx`. Measured 1.38:1 (border on bg) / 1.26:1 (on surface) light, 1.47:1 / 1.35:1 dark, vs the 3:1 non-text minimum (WCAG 1.4.11).
- **[P1] Graph edge labels sit on the lines, no halo (repeated from vanilla).** Location: `src/views/Graph.tsx` (`y = midpoint − 6`, `fill: var(--color-muted)`, 11px, no `paint-order`/halo); no `.graph-edge-label` rule in `src/index.css`.

### P2 — Minor

- **[P2] "Sign in" is a fake local toggle.** Location: `src/components/Shell.tsx`; state in `src/store/ui.ts` (sessionStorage only). Clicking flips the label to "Signed in" but no write path ever reads it — the next write still 401s.
- **[P2] Spotlight dimming collapses contrast.** Location: `src/views/Graph.tsx` (edges `opacity: 0.15`, nodes `opacity: 0.2`). Dimmed node text drops to about 1.3:1 effective contrast while spotlight is active.
- **[P2] Single 628.67 kB JS chunk, no code-splitting.** All five views, dnd-kit, cmdk and Radix ship in one chunk (gzip 202.19 kB). TanStack Query caching itself is sound: one shared `["issues"]` key, `useIssue` show-fallback `staleTime: Infinity`.
- **[P2] Epics virtualization uses fixed estimates, no measurement.** Location: `src/views/Epics.tsx` (`estimateSize: () => 56` / `128`, no `measureElement`). Wrapped two-line rows exceed the estimate, causing overlap/gaps, and off-screen rows unmount, breaking sequential keyboard tabbing.
- **[P2] Markdown links unstyled; emphasis unsupported; Needs You renders raw markdown.** Location: `src/components/Markdown.tsx` (bare `<a>`, no `**bold**` parsing); `src/views/NeedsYou.tsx` prints the raw description.
- **[P2] Light-mode warning badge text is 3.62:1.** Location: `src/components/ui/badge.tsx` (`bg-warn text-on-accent`); same defect in the unused `destructive` button variant. Dark mode passes (5.03:1).

### P3 — Polish

- **[P3] Motion tokens are dead; `text-xs` (12 px) breaks the size floor.** Location: `src/tokens.css` zeroes `--motion-duration` under `prefers-reduced-motion`, but no component consumes the motion tokens; `text-xs` used in `CommandPalette.tsx` and `badge.tsx`, below the brand's 14 px `small` floor.
- **[P3] Board columns: last column cut mid-card at 1280, no scroll affordance.** Location: `src/views/Board.tsx` (`min-w-72`, `overflow-x-auto`). Horizontal scrolling is by design, but the clipped column shows no fade/indicator.
- **[P3] Open epic tree is not URL-addressable.** Location: `src/store/ui.ts` (`epicsId` in in-memory Zustand, no route param, not persisted). An opened epic can't be linked, shared, or restored on reload.

## Patterns & Systemic Issues

- Control definition relies on the one token that fails contrast — every input, select, card and column uses `border-border` (1.3:1) as its only outline.
- Focus rings use `ring-accent` everywhere, deviating from the design floor ("2 px ring in `text`, 2 px off the control"). It passes 3:1 only marginally in light mode and is invisible on graph nodes and native selects.
- Two shipped controls are inert (New, Sign in) because the `Shell` contract is optional and `RootLayout` passes nothing.

## Positive Findings

- Contrast of all text pairs passes AA in both modes (computed from `tokens.css`): worst case `warn`/`crit`/`ok` on surface at 4.60–4.92:1; `muted` ≥ 6.57:1; `accent-text` ≥ 4.93:1; on-accent on orange 5.90:1.
- Keyboard and ARIA basics are strong: skip link, landmarks, `h1` per view, `Label`/`htmlFor` on every form control, `role="alert"`/`aria-live` on errors, `aria-current` on nav, status conveyed by dot plus text everywhere.
- Drawer focus is genuinely fixed (Radix trap + initial focus + restore), and every view keeps a non-drag keyboard path.
- Performance hygiene elsewhere: one unfiltered fetch shared by all views, `useMemo` derivations, virtualization threshold in Epics, self-hosted variable fonts with `font-display: swap`, no hex colours outside `tokens.css`. Tests: 158/158 pass; build is clean.

## Unmeasured

Open epic tree rendered (no URL, no click in the shot tool); dark mode rendered (token computation only); drawer, command palette, About dialog and pending banner in their open states; Needs You with data (live tracker has none); keyboard drag-and-drop, touch pinch/pan, 200% text scaling; runtime performance (bundle figures from `npm run build` only).
