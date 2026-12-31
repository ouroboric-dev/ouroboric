# React board UI polish loop — plan (ou-54d)

Goal: raise the React build's Impeccable critique from 23/40 to **above 30/40**, fixing the P1/P2 findings of the recorded critique and audit first, then re-critiquing and looping until the target is met. Tracker: `ou-54d` (follow-up to `ou-9s6.7`, PR #350).

## Batch 1 — Harden / parity (functional P1s)

- New issue form (Dialog) porting vanilla `renderNewForm`/`createBody`: Title (required), Description, Type, Priority, Labels, Assignee, Notes; wired to `useCreateIssue`; Shell `onNewIssue`, `n` shortcut and palette entry all open it; success closes and navigates to the new issue; 401 queues via existing hook.
- Sign-in: remove the fake sessionStorage toggle (nothing reads it); writes surface through the existing 401/pending flow. About copy updated to match.
- Drawer: Description/Notes rendered with the `Markdown` component instead of raw `String()`.
- Board: drag to Done shows a dismissible "Closed — Undo" banner (reopen via update); status filter options and matching built from `effectiveStatus(issue, byId)` so Blocked is offered and Ready excludes blocked issues.
- Tests first for each; full suite + build green; commit per batch.

## Batch 2 — Adapt (390px)

- Sidebar collapses below 960px (horizontal nav row); header stops wrapping to three rows.
- `min-w-0`/`max-w-full` on filter and Graph selects; Markdown code `overflow-wrap: break-word`.
- Graph on narrow viewports: fit vertically and allow horizontal panning at a readable zoom floor, or viewport-aware saved-view key; no clipped controls.

## Batch 3 — Colorize (contrast)

- Control-border treatment reaching ≥3:1 on both themes (React-local token derived from existing tokens, no hex; tokens.css untouched).
- Warn badge uses `text-text` on a tinted warn background; same fix for the unused `destructive` variant.
- Spotlight dim floor raised (≥0.45); graph edge labels get a surface halo (`paint-order: stroke`).
- Focus rings move to the `text` floor on button/input/select/dialog; native selects get `focus-visible` rings; graph nodes get a `:focus-visible` indicator and `aria-pressed`.

## Batch 4 — Layout / polish

- Slim the empty "Other" rail; In-progress scroll affordance.
- Epic tree: H1 + progress; "No epic" orphans shown once (index), not under every epic.
- Filter grouping/progressive disclosure; fix stray " · " separator.
- Palette input focused on open; visible key hints on nav; hide breadcrumb nav for root issues (no duplicate title); Epics index sorts open epics first.
- Remove dead motion/animation classes or wire the motion tokens; replace `text-xs` with `text-small`.

## Verify and loop

- Full `npm run test` + `npm run build`; `tokens-copy.sh --check`; brand check; headless shots at 1280 and 390.
- Re-run Impeccable critique (delegated, read-only) and audit; record both with `scripts/impeccable-record.py` and push the `judged/` tag.
- If critique ≤ 30/40, fix the remaining P1/P2 and re-critique. Only then mark `ou-54d` review.
