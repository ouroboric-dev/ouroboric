---
target: board/ui-react/index.html
total_score: 17
max_score: 20
p0_count: 0
p1_count: 1
p2_count: 4
p3_count: 3
title: "Board · Ouroboric"
timestamp: 2026-12-31T16-42-56Z
slug: ui-react-index-html
---
# Audit — board/ui-react/index.html (React build, ou-9s6.7, round 2)

Read-only audit. Target: `http://localhost:5173/` — `board/ui-react/` at `5cc6eb9` (branch `ou-9s6.7-react`), real tracker data (232 issues). Verified: `npm test` 250/250 passing (25 files); `npm run build` green. Screenshots and detector output in the run's local folder: Board, Epics, Graph, Needs You, Issue at 1280x900 and 390x844, plus CDP-driven dark-mode captures.

## Audit Health Score

| # | Dimension | Score | Key Finding |
| --- | ----------- | ------- | ------------- |
| 1 | Accessibility | 3 | Drawer Close shrinks to 19.8×44px beside long titles (WCAG 2.5.8 fail); otherwise strong rings, labels, Radix focus handling |
| 2 | Performance | 3 | Routes code-split into 6 view chunks; main chunk still 494 kB (161 kB gzip) with no manual chunks |
| 3 | Theming | 4 | Generated tokens, no hex outside `tokens.css` (test-enforced), explicit-dark logo CDP-verified |
| 4 | Responsive Design | 3 | No page-level overflow at 390px; Graph falls back to a list; target-size residuals (below) |
| 5 | Implementation Integrity | 4 | Detector near-clean after verification; system is coherent and product-specific |
| **Total** | | **17/20** | **Good (14–17) — above 16/20** |

**Yes — above the 16/20 target, and +2 vs round 1 (15/20).** The improvement is real but narrow: every round-1 fix verified below landed in HEAD, yet one new P1 (Drawer Close flex-shrink) and several P2s remain, so no dimension except Theming/Integrity reaches 4.

## Implementation Integrity Verdict

**Pass.** The implementation expresses a coherent, product-specific system: generated brand tokens (`src/tokens.css`), a `control-border` token derived via `color-mix`, tinted warn/crit treatments, `ring-text` focus floors enforced by source-scan tests, dnd-kit kanban, a foreignObject SVG graph, and virtualized Epics lists. Source detector: **1 finding** (Inter — false positive, brand-mandated body face). Live detector across 4 URLs × 2 viewports: only Inter, kanban nesting, the skip-link reveal, and one P3 typography residual. No design-system drift, no decorative/misleading content found.

## Round-1 fix verification (all 8)

| # | Fix | Verdict |
| --- | ----- | --------- |
| 1 | Explicit dark mode shows dark logo | CDP-verified: `data-theme="dark"` → `.logo-dark` `display:block`, 183×36, `.logo-light` hidden |
| 2 | Dialog Close 44px; Drawer single Close | In HEAD (`dialog.tsx` `size-11`, `dialog.test.tsx` asserts it); the running Vite server served a stale transform — restart and re-verify live. Drawer: `showCloseButton={false}` + exactly one `Close drawer` button, but it shrinks (P1 below) |
| 3 | New issue textareas focus rings | Both textareas carry `focus-visible:ring-2 focus-visible:ring-text`; CDP-confirmed |
| 4 | Markdown task checkboxes `readOnly`, not `disabled` | CDP on `/issue/ou-9s6.6`: 8 checkboxes, all `readOnly: true, disabled: false` |
| 5 | Reduced-motion gating in `index.css` | Stops `.animate-pulse` and smooth scrolling; `tokens.css` zeroes motion tokens |
| 6 | `IssueCard` uses `ring-text`; `ui/checkbox.tsx` gone | Confirmed |
| 7 | Routes code-split | `App.tsx` uses `lazy()` + `Suspense` for all 6 views; main `index` 494.0 kB |
| 8 | Markdown measure 65ch + `text-wrap:pretty` | Partial: wrapper is `max-w-[65ch]` and `<p>` computes to `pretty`, but `<li>` and the Issue close-reason `<p>` lack `text-wrap:pretty` (P3) |

## Executive Summary

- **Score: 17/20 (Good)** — up from **15/20** in round 1.
- **Issues: 8 total — P0: 0, P1: 1, P2: 4, P3: 3.** Plus 4 detector findings verified as false positives.
- **Top issues:** (1) Drawer Close flex-shrink below the 24px AA minimum; (2) `size="sm"` buttons are 36px tall (8 usages); (3) read-only Markdown checkboxes are 13×13px and still focusable; (4) main bundle 494 kB.
- **Next steps:** fix the Drawer Close, then the P2 target-size/semantics batch, then re-audit after a dev-server restart.

## Detailed Findings by Severity

### P1

**[P1] Drawer Close shrinks below the AA minimum beside long titles**

- **Location:** `src/components/Drawer.tsx` (`Button size="icon"`, `size-11` in `src/components/ui/button.tsx`)
- **Category:** Accessibility / Responsive
- **Impact:** CDP-measured 19.8×44px (not 44×44) because the button is a flex item with default `flex-shrink: 1` next to the title.
- **WCAG/Standard:** WCAG 2.2 SC 2.5.8 Target Size (Minimum), AA (24×24 CSS px).
- **Recommendation:** Add `shrink-0` to the Drawer Close button.
- **Suggested command:** `/impeccable adapt`

### P2

**[P2] `size="sm"` buttons are 36px tall**

- **Location:** `src/components/ui/button.tsx` (`h-9`); used in `Board.tsx`, `Drawer.tsx`, `PendingBanner.tsx`
- **Category:** Accessibility / Responsive
- **Impact:** Undo/Retry/Dismiss/Confirm-discard actions sit at 36px — above the 24px AA floor but below the 44px target this codebase otherwise standardises on.
- **WCAG/Standard:** WCAG 2.2 SC 2.5.8 (passes AA minimum); fails the project's own 44px target standard.
- **Recommendation:** Change `sm` to `h-11` (keep `px-3`).
- **Suggested command:** `/impeccable adapt`

**[P2] Markdown task checkboxes are 13×13px and still focusable**

- **Location:** `src/components/Markdown.tsx` (task list rendering)
- **Category:** Accessibility
- **Impact:** `readOnly` correctly stops toggling, but they remain tab stops that look interactive and fail any target-size reading.
- **WCAG/Standard:** WCAG 2.2 SC 2.5.8 / 2.4.7.
- **Recommendation:** Add `tabIndex={-1}` and keep the `aria-label`; do not reintroduce `disabled`.
- **Suggested command:** `/impeccable harden`

**[P2] `IssueCard` is interactive but has no button role**

- **Location:** `src/components/IssueCard.tsx` (`<article>` with click + Enter/Space handler)
- **Category:** Accessibility
- **Impact:** Screen-reader users get an `aria-label` on a plain article; nothing announces it as actionable.
- **WCAG/Standard:** WCAG 2.1 SC 4.1.2 Name, Role, Value.
- **Recommendation:** Add `role="button"` (and ensure `tabIndex` is present via the draggable attributes).
- **Suggested command:** `/impeccable harden`

**[P2] Main bundle is 494 kB (161 kB gzip) with no chunk splitting**

- **Location:** `dist/assets/index-*.js`; `vite.config.ts` has no `manualChunks`
- **Category:** Performance
- **Impact:** Every visitor downloads React + TanStack Router/Query + dnd-kit + cmdk + Radix before any route chunk.
- **Recommendation:** Add `manualChunks` (vendor: react/router/query; dnd-kit; cmdk) and consider lazy-loading `CommandPalette`/`NewIssueForm`.
- **Suggested command:** `/impeccable optimize`

### P3

**[P3] `text-wrap: pretty` missing on list items and the close-reason paragraph**

- **Location:** `src/components/Markdown.tsx` (`<ul>`/`<ol>`), `src/views/Issue.tsx` close-reason `<p>`
- **Category:** Theming / Implementation Integrity
- **Impact:** Detector flags stragglers in `<li>` and the close-reason paragraph at both viewports.
- **Recommendation:** Add `[text-wrap:pretty]` to Markdown list items and the Issue close-reason `<p>`.
- **Suggested command:** `/impeccable typeset`

**[P3] Duplicate focus rule and unused `--target` token**

- **Location:** `src/index.css` (duplicated `.graph-node:focus-visible` rule); `src/tokens.css` (`--target: 32px`, never referenced)
- **Category:** Implementation Integrity
- **Impact:** None at runtime; the token contradicts the 44px practice.
- **Recommendation:** Delete the duplicate rule; remove `--target` or align it to 44px.
- **Suggested command:** `/impeccable polish`

**[P3] Mobile nav clips "Needs You" behind horizontal scroll**

- **Location:** `src/components/Shell.tsx` (`overflow-x-auto` nav below 960px)
- **Category:** Responsive
- **Impact:** At 390px the nav scrolls horizontally and "Needs You" is partly off-screen. Targets are 44px and page-level `scrollWidth == clientWidth`.
- **Recommendation:** Consider a two-row wrap at `<960px` or keep the scroll with a visible fade/hint.
- **Suggested command:** `/impeccable adapt`

## False positives verified (not findings)

- **Inter "overused font"**: brand-mandated — `board/DESIGN.md` and `tokens.css` define Inter as the body face. Do not change.
- **"Nested cards"** on `/` and `/graph`: intentional — kanban column > article card, and graph `foreignObject` node cards.
- **"Hover layout shift" on "Skip to content"**: intentional reveal — the `sr-only focus:not-sr-only` pattern; padding appears only on focus, shifting no neighbours.
- **Stale dev-server transform** (dialog Close 16×16 live): environment artifact, not HEAD — fresh build + tests + cache-busted fetch all show `size-11`.

## Patterns & Systemic Issues

- **Target sizes are 44px by convention, with two systematic exceptions:** the `sm` button variant (`h-9`, 8 usages) and flex-item icon buttons without `shrink-0`. Fix the variant and the Drawer, not each call site.
- **Pretty-wrap is applied to `<p>` only.** Every list rendering misses it, so stragglers recur wherever Markdown lists render.
- **Focus/contrast discipline is systemic and test-enforced** (no hex outside `tokens.css`, `ring-text` everywhere, `border-control-border` on controls) — the residuals above are the exceptions, which is why Integrity scores 4.

## Positive Findings

- **Dark mode fully verified live:** explicit `data-theme="dark"` swaps tokens and the dark logo; system-scheme fallback and the pre-paint inline script prevent flash.
- **All round-1 a11y fixes present:** `ring-text` focus floors, labelled native selects/inputs/textareas, Radix dialogs with a single Close in the Drawer, `readOnly` (not `disabled`) task checkboxes, reduced-motion gating, skip link, landmarks, `aria-current`, `role="alert"`/`"status"` feedback, keyboard-operable graph nodes and cards.
- **Responsive behaviour is genuinely handled:** no page-level horizontal overflow at 390px, Board rail snap scrolling, Graph degrades to a list view under the narrow breakpoint.
- **Performance structure is right:** 6 lazy route chunks, virtualized Epics lists, self-hosted variable WOFF2 fonts, minimal reduced-motion-gated animation.
- **250 tests pass**, including source-scan guards for contrast tokens, focus rings, reduced motion, and the dialog Close size.

## Recommended Actions

1. **[P1] `/impeccable adapt`** — Add `shrink-0` to the Drawer Close; restart the dev server and re-verify the Radix Dialog Close renders at 44×44 live.
2. **[P2] `/impeccable adapt`** — Raise `Button size="sm"` from `h-9` to `h-11` (covers all 8 Undo/Retry/Dismiss usages).
3. **[P2] `/impeccable harden`** — Markdown checkboxes: `tabIndex={-1}` (keep `aria-label`, keep `readOnly`); give `IssueCard` a button role.
4. **[P2] `/impeccable optimize`** — Split the 494 kB main chunk with `manualChunks`; consider lazy-loading `CommandPalette` and `NewIssueForm`.
5. **[P3] `/impeccable typeset`** — Add `[text-wrap:pretty]` to Markdown list items and the Issue close-reason paragraph.
6. **[P3] `/impeccable polish`** — Remove the duplicate `.graph-node:focus-visible` rule, resolve the dead `--target: 32px` token, then run the final polish pass.

Trend: round 1 scored **15/20** → **17 this round**.
