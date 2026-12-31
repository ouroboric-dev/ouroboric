---
target: board/ui-react/index.html
total_score: 31
max_score: 40
p0_count: 0
p1_count: 2
p2_count: 9
p3_count: 3
title: "Board · Ouroboric"
timestamp: 2026-12-31T17-33-35Z
slug: ui-react-index-html
---
# Critique — board/ui-react/index.html (React build, ou-9s6.7, round 10)

Degraded single-context run: Assessment A (design review) and Assessment B (detector evidence) done by one agent, sequentially. Drawer and CommandPalette inspected by code only (the shot tool cannot click). Screenshots in the run's local folder: Board, Epics index, Graph, Needs You, `/issue/ou-9s6.6`, `/issue/ou-4rb`, each at 1280x900 and 390x844.

Target: `http://localhost:5173/` (Vite dev server, `/api` proxied to the local tracker; 232 issues). HEAD `c7f8d7c` (244 vitest tests, build green).

## Design Health Score

| # | Heuristic | Score | Key Issue |
| --- | --- | --- | --- |
| 1 | Visibility of System Status | 3 | Skeleton + aria-live + undo are strong, but Graph shows "0 issues shown" while pending; Board uses a bespoke skeleton, not the shared one |
| 2 | Match System / Real World | 3 | Plain-language About dialog helps, but "Edit" edits only status/labels/assignee; ids and "hooked"-era statuses leak through |
| 3 | User Control and Freedom | 3 | Esc, Back, undo, Clear filters, Retry all present; no way to edit title/description at all |
| 4 | Consistency and Standards | 3 | Done-bar muting exists only on the Epics index, not the Issue epic progress bar; Drawer facts are `<p>`, Issue facts are `<dl>` |
| 5 | Error Prevention | 3 | Blocked is not a drop target; close/discard are two-step; Move disabled while pending. Labels/assignee are free text behind a datalist only |
| 6 | Recognition Rather Than Recall | 3 | Numbered nav, labelled icons, breadcrumbs, grouped palette — but keyboard shortcuts hide behind a collapsed footer `<details>` |
| 7 | Flexibility and Efficiency | 3 | Ctrl+K, `/`, 1–4 nav, graph arrow-key pan/zoom, drag and drawer move. No bulk selection/action anywhere |
| 8 | Aesthetic and Minimalist Design | 3 | Restrained, on-brand throughout; Board filter wall and Needs You's void at 1280 cost the fourth point |
| 9 | Error Recovery | 4 | Plain-language API-error mapping, pending sign-in retry, stale-data messages, not-found with Retry/Back — genuinely excellent |
| 10 | Help and Documentation | 2 | About + inline gate/Blocked explanations are good; shortcuts are collapsed, palette empty state is bare |
| **Total** | | **31/40** | **Good (77.5%) — above 30/40** |

Honest headline: 31/40 — above 30, but by one point. The round-9 fixes are real and verified, but most are polish-level; the remaining gaps (hidden shortcuts, over-promising "Edit", no bulk actions, bare palette empty state) are why seven heuristics stall at 3 and Help at 2.

## Design Specificity Verdict

Authored for this product, not category-interchangeable. The Ouroboric wordmark/logo, Cinzel/Literata/JetBrains Mono pairing, Midnight + International Orange discipline (orange only for brand/human-gate moments, never errors), mono ids and statuses, and copy like "Blocked is derived from open blockers — it cannot be chosen" and the gate explanation are specific to this tracker.

Deterministic scan: `impeccable detect --json` on source returned exactly one warning — "Overused font" (Inter) in `index.css`. False positive in context: Inter is a brand-mandated body face, used alongside Cinzel/Literata. No other findings.

## Overall Impression

A disciplined, scan-first Operate-mode tool that finally reads like one consistent product at both widths. The round-9 fixes removed the most embarrassing mismatches (four columns fit, two-row 390 header, two-column Epics, honest Graph subtitle). What remains is not breakage — there are no P0s — but a ceiling: power-user and first-timer help is under-surfaced, and "Edit" promises more than the write API delivers.

## What's Working

1. **Write-safety is genuinely excellent (H9 = 4).** Drawer writes get undo banners, two-step close/discard, plain-language errors (422/403/404/409/500 mapped), and a pending-action flow that queues a 401 write and offers Retry/Discard after sign-in. Board drags have an undo too.
2. **Graph finally tells the truth at phone width.** List mode at 390 with "List view — open an issue from the list…" and no zoom controls; at 1280 the layout spreads with scope, zoom readout and a count of issues shown.
3. **Accessibility plumbing is systematic, not bolted on.** `aria-busy` + pulse skeleton, `aria-live` "Updating…", `min-h-11` (44px) targets throughout, aria-labels on icon-only controls, focus rings tested, status never by colour alone.

## Priority Issues

- **[F1 · P1] "Edit" over-promises.** The Issue page's orange Edit button (and the Drawer's title) implies editing the record, but the Drawer only moves status, edits labels/assignee, and closes/reopens — title and description are read-only, with no explanation. Fix: retitle the affordance ("Move / labels") and add one line in the Drawer: "Title and description are set in the tracker."
- **[F2 · P1] Keyboard shortcuts are hidden behind a collapsed footer `<details>`.** Ctrl+K, `/`, 1–4 and graph arrow keys are the product's main accelerators; nobody discovers them from a footer disclosure. Fix: surface a one-line shortcut hint in the header area, keeping the footer list as the full reference.
- **[F4 · P2] Board filter wall.** Search + Status + Type + Priority + "Show Done" + "More filters" — seven controls above the fold at 1280. Fix: collapse Status/Type/Priority into the existing "More filters" disclosure by default, keeping Search + Show Done visible.
- **[F7 · P2] No bulk action anywhere.** Board, Epics and Graph list rows are one-at-a-time buttons; no multi-select. Fix: checkbox multi-select on Board cards with a batch Move bar, reusing the existing undo path.
- **[F8 · P2] Palette empty state is bare.** `CommandPalette.tsx` renders only "No results found." Fix: "No results for “{query}”. Try an id (ou-…) or a view name."

## All Findings

| ID | P | H | Where | What | Fix |
| --- | --- | --- | --- | --- | --- |
| F1 | P1 | 2, 3 | Issue page Edit / Drawer | Edit affordance edits only status, labels, assignee; title/description read-only, unexplained | Retitle/split the affordance and add a one-line note |
| F2 | P1 | 6, 10 | Footer, all pages | Keyboard shortcuts behind collapsed `<details>` below the fold | Surface a shortcuts button/hint in the header; keep footer as full reference |
| F3 | P2 | 1 | Board loading vs `LoadingSkeleton.tsx` | Board uses a bespoke inline skeleton; shared component keeps "Loading issues…" text beside its bars | Use the shared component everywhere |
| F4 | P2 | 8 | Board filter bar | Seven controls above the fold | Default Status/Type/Priority into "More filters" |
| F5 | P2 | 1 | Graph, pending state | Subtitle reads "…· 0 issues shown" and pan/zoom instructions show while the skeleton loads | Render the skeleton only, or a "Loading…" subtitle, until `query.data` arrives |
| F6 | P2 | 4 | Epics index vs Issue epic progress | Done-bar muting only on the index; Issue `ProgressBar` always dark; bars are `aria-hidden` | Apply the same `done` muting on Issue; keep the text count as the accessible source |
| F7 | P2 | 7 | Board, Epics, Graph list | No multi-select or batch action | Add checkbox multi-select + batch Move with undo |
| F8 | P2 | 10 | `CommandPalette.tsx` | Empty state is bare "No results found." | Add query echo + suggestion ("Try an id or a view name") |
| F9 | P2 | 8 | Needs You at 1280 | `max-w-4xl` leaves a left void; no secondary action | Widen to match Epics/Graph (`max-w-6xl`) |
| F10 | P3 | 8 | Board at 1280 | "Scroll right →" hint despite four whole columns | Hide hint when all rendered columns fit |
| F11 | P3 | 2, 6 | Epics index cards | Status, id and count stack as equal-weight lines; no percentage | Demote id to caption weight; add % to the count line |
| F12 | P3 | 3 | Drawer Move submit | Pending state is only a disabled button; no spinner/label change | Show "Moving…" on the button while `update.isPending` |
| F13 | P3 | 6 | Graph checkboxes at <480px | Helper text hidden below 480px, leaving bare labels with a hover-only `title` | Add a short visible gloss on the 390 list header |
| F14 | P3 | 4 | Drawer facts vs Issue facts | Drawer uses `<p>`, Issue uses `<dl>` | Use the same fact component in both |

## Since Last Run (round 9 → round 10)

| Round-9 fix claimed | Verdict | Evidence |
| --- | --- | --- |
| Graph subtitle conditional (list mode: "List view — open an issue from the list…", no pan/zoom) | Fixed | `Graph.tsx:370-376`; graph-390 screenshot; test asserts no "Drag to pan" in list mode |
| Board columns narrowed to `w-64`, four whole columns at 1280 | Fixed (residual: hint) | `Board.tsx:37`; board-1280 screenshot; but "Scroll right →" still shows (F10) |
| Below-header Updated line removed, two-row header at 390 | Fixed | `git show HEAD` deletes the `<p>` in `Shell.tsx`; board-390 shows two header rows |
| Epics index `max-w-6xl`, two-column grid (`sm:grid-cols-2`) | Fixed | `Epics.tsx:213,230`; epics-1280 screenshot |
| Done progress bars in muted fill | Partly fixed | Code: `bg-muted` when closed (`Epics.tsx:69,89`); visually subtle in light mode, and not applied on the Issue page (F6) |
| Shared `LoadingSkeleton` (aria-busy + pulse bars) in Epics/Graph/Needs You/Issue | Partly fixed | Component exists and is used in those four; Board still uses a bespoke inline skeleton (F3) |
| Graph scope options show the id only | Fixed | `Graph.tsx:324-326`; graph-1280 shows "ou-9s6" |
| Checkbox helper text hides below 480px | Fixed | `min-[480px]:inline` (`Graph.tsx:339,351`); graph-390 shows bare labels (residual F13) |

Trend: rounds 1, 2, 4–9 scored 23, 29, 29, 29, 28, 29, 29, 30 → **31 this round**.
