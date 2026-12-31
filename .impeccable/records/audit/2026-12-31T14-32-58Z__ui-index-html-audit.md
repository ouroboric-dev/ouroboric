---
target: ui/index.html
p3_count: 5
total_score: 13
max_score: 20
p0_count: 0
p1_count: 4
p2_count: 7
title: "Board · Ouroboric"
target_identity: "file:ui/index.html"
target_fingerprint: "sha256:2d6cc8ca76dd58027765e792cc3d118a729d866ae3ab053f79b62f54a7ba8d64"
target_path: ui/index.html
timestamp: 2026-12-31T14-32-58Z
slug: ui-index-html
---
# Impeccable Audit — Board UI, merged ou-9s6.6

**Target:** `board/ui` at `origin/main` `808d030` ("Add epic spine and task record pages"), served locally with real tracker data (230 issues, 377,666-byte unfiltered `/api/issues`).
**Method:** Read-only. Read `audit.md`, `board/PRODUCT.md`, `board/DESIGN.md`, and the full `index.html` / `page.css` / `tokens.css` / `js/api.mjs` / `js/page.js` / `js/model.mjs`. Screenshots via `impeccable shot` at 1280×900 and 390×844 for Board, Epics index, epic tree (4178 `?tree`), Graph and Needs You (4180 `?view=` probe — 4178 has no Graph/Needs-You URL), issue `ou-9s6.6`, and the drawer. Contrast computed from the token hex values. No files written into the repo (`git status` clean); shots are in `/tmp/opencode/board-local/audit-ou-9s6.6/`.

## Audit Health Score

| # | Dimension | Score | Key finding |
| --- | --- | --- | --- |
| 1 | Accessibility | **2** | Drawer never receives initial focus; dimmed-row and input-border contrast fail AA |
| 2 | Performance | **3** | Lean, dependency-free, one unfiltered fetch — but every render rebuilds all hidden views |
| 3 | Theming | **3** | No hard-coded colours anywhere; dark mode verified by calculation only, not visually |
| 4 | Responsive Design | **2** | Board/Epics/issue are solid at 390; Graph's initial fit clips nodes at both widths |
| 5 | Implementation Integrity | **3** | Coherent token/orange system, `textContent` everywhere; duplicate title, `<p>` facts |
| **Total** | | **13/20** | **Acceptable** — significant work needed |

**Counts: P0 0 · P1 4 · P2 7 · P3 5 — 16 issues.**

## Implementation Integrity Verdict

**Pass, with reservations.** The build expresses a coherent, product-specific system: every colour in `page.css` is a `var(--…)` token (grep: zero hex/rgb/hsl values in `page.css`/`index.html`/`js/*`), orange is reserved for the brand, primary actions, the Needs-You count only when non-zero (`page.js:1490–1494`) and drop-targets (`page.css:255–257`), status meaning is never colour alone (dots are `aria-hidden` beside text, `page.js:199–206`), and all DOM is built with `textContent`/`createElement` (no `innerHTML`). Drift is minor: a duplicated issue title, facts as `<p>` rows instead of a definition list, and Cinzel declared in tokens but never `@font-face`-loaded (headings use Literata, the wordmark is an SVG — harmless). Detector findings were not run (no CDP channel from the shot tool); all findings below are code-verified or screenshot-verified.

## Executive Summary

- **Top issue — Graph initial fit is broken.** On first load, 2 of 9 nodes are off-canvas at 1280 and the whole graph is clipped at 390 (P1-1). The `Center` button is a workaround; a first-time guest sees a broken view.
- **Top issue — the drawer is a modal that never takes focus** (P1-2), so the focus trap only engages if the user happens to tab in.
- **Two AA contrast failures** (P1-3, P1-4): dimmed closed rows in epic trees, and 1px input borders (brand-token owned).
- **What is genuinely good:** keyboard-operable everything (Enter/Space on cards/graph nodes, drawer Move/Close, `1–4`/`/`/`n`/`r`/`t`/`Esc`), focus-visible rings on every control, focus preservation across re-renders, labelled forms, and a single unfiltered fetch driving all five views.

## Detailed Findings by Severity

### P1 — Major

**[P1] Graph initial fit pushes nodes off-canvas**

- **Location:** `board/ui/js/page.js:1179–1215` (`fit()`), `:1296–1301` (rAF refit only when `!restored`), `:1435–1470` (`render()` re-renders the graph after load).
- **Category:** Responsive / Accessibility. **Impact:** At 1280×900 the epic node and first row sit above the canvas and the last child is clipped by the legend; at 390, nodes are cut on both sides. The default scoped view (smallest epic, 9 issues) looks broken until the user pans or presses Center. **Evidence:** dumped DOM shows `transform="translate(202 -135) scale(0.7)"` — first row 135px above the canvas, implying `fit()` measured a ~269px canvas, then the restored-view guard prevented correction after load. Reproduced with both the shot tool and Chromium `--virtual-time-budget`.
- **Recommendation:** Refit on `resize` and after `load()` completes (not only on first render); drop the 0.7 floor (`page.js:1200`) when the bbox needs a smaller scale, or fit to `min(w/bboxW, h/bboxH)` unclamped for ≤10-node scopes.
- **Suggested command:** `/impeccable adapt`

**[P1] Drawer never receives initial focus**

- **Location:** `board/ui/js/page.js:2107–2135` (`renderDrawerLoading` unhides the drawer), `:2145` + `:2360` (`wasHidden` therefore always `false`, so `close.focus()` never runs), `:2556–2566` (`trapTab` only acts when focus is already inside).
- **Category:** Accessibility. **Impact:** After clicking a card, focus stays on the background card while an `aria-modal` dialog is open; Tab is not trapped until the user tabs into the drawer. The New form and About sheet both focus correctly (`page.js:2541`, `:2706`) — the drawer is the outlier.
- **WCAG:** 2.4.3 Focus Order, 2.4.7 Focus Visible (in the dialog), 4.1.3 / dialog practice.
- **Recommendation:** Focus the Close button (or first control) in `renderDrawerLoading`/`renderDrawer` unconditionally on open, and make `trapTab` redirect focus into the overlay when an overlay is open and focus is outside it.
- **Suggested command:** `/impeccable harden`

**[P1] Dimmed closed rows fail text contrast**

- **Location:** `board/ui/page.css:240` (`.dimmed { opacity: 0.65 }`), `:239` (`.task-row-meta` in `var(--color-muted)`).
- **Category:** Accessibility / Theming. **Impact:** In epic trees every closed descendant is dimmed, including its 14px id/status/priority meta. Blended contrast: **3.12:1 light, 3.79:1 dark** — below 4.5:1. Titles still pass (5.94:1 / 7.10:1), so the failure is exactly the identifying metadata.
- **WCAG:** 1.4.3 Contrast (Minimum).
- **Recommendation:** Dim only the title, or use a dedicated dimmed-muted token whose blended value still passes 4.5:1 (e.g. opacity ≥0.85 on muted, or a separate `--color-muted-dim`).
- **Suggested command:** `/impeccable colorize`

**[P1] Input/control boundaries fail non-text contrast**

- **Location:** `board/ui/tokens.css:7,15` (`--color-border` #D8DCE3 / #2A303C; **1.38:1 light, 1.47:1 dark** vs bg) and `board/ui/page.css:61,72,152` (search/select/buttons bordered only). Surface-vs-bg in light mode is ~1.05:1.
- **Category:** Theming / Accessibility. **Impact:** Every control's boundary relies on a sub-1.5:1 border. This is brand-token-owned (DESIGN.md calls border "decorative only"), but in the UI those borders are the only control affordance.
- **WCAG:** 1.4.11 Non-text Contrast (3:1).
- **Recommendation:** Brand-level: darken `--color-border` (light) / lighten it (dark) to ≥3:1 against both `bg` and `surface`, or add a second indicator (e.g. control background contrast) for inputs. Do not fix locally in `page.css` — that would break the token rule.
- **Suggested command:** `/impeccable colorize`

### P2 — Minor

**[P2] No skip link** — `index.html:35–97`: ~15 tab stops (logo area, 5 filters, 5 actions, 4 nav buttons) precede `main`. **WCAG 2.4.1.** Add a visually-hidden "Skip to board" link as the first body element. `/impeccable harden`

**[P2] Graph edges have no non-visual equivalent** — `page.js:1274–1295`: the legend is `role="img"` with a one-line label; nodes are in DOM order but blocked-by/parent-child/related relationships exist only as SVG lines. Screen-reader users cannot reconstruct the graph. Add a visually-hidden list of edges, or per-node `aria-describedby` naming blockers/dependents (the model already derives these). `/impeccable clarify`

**[P2] Issue page duplicates its title; epic tree skips h2** — `page.js:2503` sets the page-head `<h1>` to the issue title and `page.js:668` renders the same as an `<h2>` inside the panel (visible in `issue-1280.png`); `renderEpicsTree` (`page.js:545–580`) goes h1 → h3 with no epic heading. Screen readers announce the title twice; heading navigation is uneven. `/impeccable typeset`

**[P2] Description/notes render raw Markdown** — `page.js:714–724` inserts `issue.description` via `textContent` with `white-space: pre-wrap`, so guests see literal `## Why`, `- …` etc. (visible in `issue-1280.png`). Faithful to the source, but poor for the "front door" page. Render a safe subset (headings/lists/links) or at minimum strip heading markers. `/impeccable clarify`

**[P2] Some touch targets stay 32px on coarse pointers** — `page.css:160–162` bumps `.btn/.view-btn/.search/.select` to 44px, but `.graph-check` (`:288`, native checkbox ~13px), `.breadcrumb-link` (`:228`) and `summary` (`:172`) are not included, despite PRODUCT.md's ≥44px promise. `/impeccable adapt`

**[P2] Every render rebuilds all hidden views; auto-refresh can steal focus** — `page.js:1435–1470` runs `renderGraph`/`renderBoard`/`renderNeedsYou`/`renderEpics` on every filter change and every 60s poll (`:2794`), even for hidden sections; focus restoration only covers elements with `id`/`data-id`, so focus on issue-page links is lost on refresh. Gate view rendering on the active view (plus graph controls) and widen the focus key to include hrefs. `/impeccable optimize`

**[P2] Cold `/api/issues` took 15–38s locally; UI shows only a static "Loading issues…"** — `page.js:1457`, `:1533`. Cached hits are ~1–4ms, so this is backend/cache behaviour (Container pulls per request; Worker caches briefly), but the UI consequence is real: several first shots caught the loading state. Add an elapsed indicator and a retry affordance after e.g. 10s. `/impeccable polish`

### P3 — Polish

**[P3] Global shortcuts fire while focus is on buttons/links** — `page.js:2720–2765` guards only `INPUT/SELECT/TEXTAREA`; pressing `r`/`n`/`1–4` with a card or button focused acts globally. Guard on interactive targets or require no-button focus. `/impeccable harden`

**[P3] Both 40 KB logo SVGs download** — `index.html:37–38`: one is `display:none` per mode, but `<img>` loads regardless. Use a single `<img>` with a `src` swapped by `mode.js`, or `<picture>`/CSS `content`. `/impeccable optimize`

**[P3] Issue facts are `<p>` rows, not a definition list** — `page.js:2050–2059` (`drawerRow`). Use `<dl>`/`<dt>`/`<dd>` for ID/status/priority/dates on the task page and drawer. `/impeccable typeset`

**[P3] Needs-You empty state has a large vertical void at desktop** — `needs-you-1280.png`: heading at top, explanatory note vertically centred inside the tall panel (`page.css:176,222`). Top-align `.empty` or centre the whole block. `/impeccable layout`

**[P3] Header "About" disappears ≤480px** — `page.css:157–159`. Harmless because the footer `<details>` retains the same content, but the two About surfaces are easy to drift apart (the sheet clones the footer paragraphs, `page.js:2700–2712`). `/impeccable polish`

## Patterns & Systemic Issues

- **Contrast is token-clean except where opacity/border do the work:** all direct text pairs pass AA in both modes (text 16.9–19.4:1, muted 6.6–7.6:1, accent-text 4.9–5.8:1, ok/warn/crit 4.6–5.4:1, on-accent 5.90:1), yet the two failures above both come from *compositing* (`.dimmed`) and *decorative* tokens used structurally (border). Audit future opacity/border uses against 4.5:1/3:1, not just raw tokens.
- **Focus handling is half-built:** visible rings, trap, and focus-preservation exist, but initial focus on open is inconsistent (New/About focus, drawer doesn't).
- **Graph is the weakest view** in three independent ways (fit, touch targets, non-visual edges) — it should be the next hardening pass, not Board.

## Positive Findings

- **Keyboard completeness:** cards and graph nodes are focusable with Enter/Space (`page.js:176–181, 1162–1164`), every write has a non-drag drawer equivalent (Move/Close, `page.js:2171–2193`), Esc closes overlays, graph pan/zoom is fully key-operable, and the shortcut map is printed in the footer.
- **Focus visibility:** 2px `text`-coloured ring, 2px offset, `on-accent` variant on primary buttons (`page.css:16–17`); search uses `:focus-within` so the input's own outline removal is safe (`:63–65`).
- **Single source of truth:** `api.mjs:40–42` does one unfiltered `GET /api/issues`; Board/Graph/Needs You/Epics all derive client-side; `refreshAfterWrite` (`page.js:1568`) re-fetches rather than trusting payloads.
- **Theming discipline:** zero hard-coded colours in `page.css`/`index.html`/`js/*`; dark/light logo switching is correct in CSS (`page.css:29–36`); reduced motion zeroes duration/animation (`tokens.css:104–109`, `page.css:378–380`) and the only animation is a 1s dash that preserves state when off.
- **Performance basics:** no runtime dependencies, no `package.json`, no external URLs (only `www.w3.org` SVG namespaces), self-hosted variable fonts with `font-display: swap`, `page.js` 114,787 bytes raw / 28,671 gzip. Both logo variants are the only duplicate download.
- **Responsive bones:** at 390 the header, filters (2-column grid) and sidebar (horizontal nav) reflow with no page-level horizontal scroll; the board's horizontal column scroll is intentional (`page.css:190`, columns `min-width: 190px`); graph canvas gets a 320px floor on phones (`page.css:374–375`).

## Unmeasured

- **Console errors / network failures:** the shot tool has no console-error channel. A populated Graph DOM dump and issue/board shots rendered, but JS errors during interaction were not observed. (One 390 drawer capture showed a fetch-error banner, but the 4180 probe server died mid-audit; that capture is **not** treated as a verified defect.)
- **Dark mode visually:** `--force-prefers-color-scheme=dark` was ignored by this Chromium build (shot stayed light, discarded). Dark is verified only by token contrast calculation and CSS inspection.
- **Needs-You populated state:** live data has 0 gates/flagged issues, so the Gates/Flagged card layout was not screenshot-verified (code path reviewed).
- **Mobile drawer populated:** probe server died before a clean 390 drawer shot; CSS says full-screen ≤640px (`page.css:352–354`), unconfirmed visually.
- **Touch gestures:** graph pinch/pan and board drag were code-reviewed only (`touch-action: none` on the SVG, `pointercancel` handled, `page.js:1242–1246`); no synthesized-touch test was run.
- **Runtime performance:** no profiling (render cost of rebuilding all views, 60s poll) — the P2 above is code-level, not measured.
- **Tests not run** (read-only audit; `node --test` suite exists under `board/ui/test/`).

## Recommended Actions

1. **[P1] `/impeccable adapt`** — Fix Graph `fit()` (refit after load/resize, drop the 0.7 floor for small scopes).
2. **[P1] `/impeccable harden`** — Move initial focus into the drawer on open and trap Tab from outside.
3. **[P1] `/impeccable colorize`** — Dimmed-row contrast; brand-token border contrast (brand change, not a board-local hack).
4. **[P2] `/impeccable harden`** — Skip link; widen focus preservation; guard shortcuts on interactive elements.
5. **[P2] `/impeccable clarify`** — Non-visual graph edges; render Markdown on the task page.
6. **[P2] `/impeccable optimize`** — Render only the active view; single logo download.
7. **[P3] `/impeccable typeset`** — Dedupe the issue title; `<dl>` facts.
8. **[P3] `/impeccable polish`** — Loading-state elapsed/retry, Needs-You empty-state alignment, then re-run `/impeccable audit`.
