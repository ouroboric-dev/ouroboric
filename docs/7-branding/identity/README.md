---
title: Identity
status: accepted
date: 2026-10-12
related: [tokens.css, tokens.json, logo/README.md, ../story/naming-and-mythology.md, ../prompts/nano-banana-logo-prompts.md]
style: guide
---

# Identity

The Ouroboric design language. Dark mode comes first; light mode is equally supported.

## Palette

**Decided 2026-10-11:** Midnight neutrals with **International Orange** (`#FF4F00`) as the single
accent.

| Token | Dark (default) | Light | Use |
| --- | --- | --- | --- |
| `bg` | `#0B0D12` | `#FFFFFF` | page background |
| `surface` | `#14171F` | `#F4F5F7` | panels, code, sidebars |
| `border` | `#2A303C` | `#D8DCE3` | dividers and outlines (decorative) |
| `text` | `#EDEFF3` | `#0B0D12` | body text |
| `muted` | `#9AA3B2` | `#4F5868` | secondary text |
| `accent` | `#FF4F00` | `#FF4F00` | brand colour: logo, buttons, approval points, highlights |
| `accent-text` | `#FF4F00` | `#B83A00` | accent used as text, such as links |
| `on-accent` | `#0B0D12` | `#0B0D12` | text and icons on an accent fill |
| `ok` | `#3FB950` | `#1A7F37` | passed status |
| `warn` | `#D29922` | `#9A6700` | warning status |
| `crit` | `#F85149` | `#CF222E` | failed status |

The tokens are machine-readable in [`tokens.css`](tokens.css) and [`tokens.json`](tokens.json).
Docs themes, diagrams and realm templates take their colours from these files.

**Names (decided 2026-12-12).** In words and in design documents the colours have names: Midnight (`bg` in dark
mode, `text` in light mode), Panel Slate (`surface`), Frost (`text` in dark mode), Steel (`muted`) and International
Orange (`accent`). Odin's graph editor named them first; the brand adopts its names.

## Rules

1. **Text on orange is Midnight, never white.** Midnight on International Orange is 5.9:1 and passes
   WCAG AA; white on it is 3.3:1 and fails. This applies to buttons, approval points in diagrams, and
   the logo.
2. **Orange text on white uses `accent-text`.** `#FF4F00` on white is 3.3:1, enough for shapes but not
   for text; `#B83A00` is 5.8:1. On the dark background, `#FF4F00` passes as text (5.9:1).
3. **Orange means "brand" and "a human decides here".** It marks the logo, primary actions and
   approval points. Don't use it for errors; failed states use `crit`.
4. **Status colours stay separate** from the accent: passed, warning and failed use `ok`, `warn` and
   `crit`.

## Contrast

All pairs in the table pass WCAG AA for their use, in both modes: text pairs at 4.5:1 or more, the
accent as a shape at 3:1 or more.

| Pair | Dark | Light |
| --- | --- | --- |
| text on bg | 16.9:1 | 19.4:1 |
| muted on bg | 7.6:1 | 7.2:1 |
| accent-text on bg | 5.9:1 | 5.8:1 |
| on-accent on accent | 5.9:1 | 5.9:1 |
| accent (shape) on bg | 5.9:1 | 3.3:1 |

## Typography

**Decided 2026-10-11.** Every face is free under the SIL Open Font License (OFL 1.1). Each one has a
single job. The rarer the job, the more character the face can carry.

| Role | Face | Weights | Use |
| --- | --- | --- | --- |
| Wordmark | **Cinzel** | 800 | the name as a logo: `OUROBORIC.DEV`, with `.DEV` in `accent` |
| Display | **Fjalla One** | 400 | page titles, slide covers, social cards, posters |
| Initial | **Cinzel** | 800 | the drop cap that opens a journal entry, post or story |
| Heading | **Literata** | 700, 600 | section headings in docs, specs and the journal |
| Body | **Literata** | 400, 400 italic, 700, 700 italic | running text |
| Interface | **Inter** | 400, 600 | buttons, labels, navigation, tables, numbers |
| Mono | **JetBrains Mono** | 400, 600 | code, CLI, logs, hashes, run IDs |
| Ornament | **Noto Sans Runic** | 400 | Elder Futhark runes: `ᛟᚢᚱᛟᛒᛟᚱᛁᚲ` spells OUROBORIC |

Each face has one job. The Cinzel wordmark is the name's own lettering, the condensed Fjalla One
carries titles, and Literata carries the reading. A Cinzel initial opens each journal entry, post or story.
Ouroboric builds in public, and its ledgers and journals are the content; the type system borrows
nothing from a newspaper.

The font stacks and the type scale are in [`tokens.css`](tokens.css) and [`tokens.json`](tokens.json).

### Type scale

The body is 17 px. Serif text reads better slightly larger than a sans at the same size.

| Token | Size | Line height | Face |
| --- | --- | --- | --- |
| `display-xl` | 3.5rem (56 px) | 1.05 | Fjalla One: slide covers, hero titles |
| `display` | 2.5rem (40 px) | 1.1 | Fjalla One: page titles (h1) |
| `h2` | 1.75rem (28 px) | 1.2 | Literata 700 |
| `h3` | 1.375rem (22 px) | 1.25 | Literata 700 |
| `h4` | 1.125rem (18 px) | 1.3 | Literata 600 |
| `body` | 1.0625rem (17 px) | 1.6 | Literata 400 |
| `ui` | 0.875rem (14 px) | 1.45 | Inter 400 or 600 |
| `caption` | 0.75rem (12 px) | 1.4 | Inter 400 |
| `mono` | 0.875em of its context | 1.5 | JetBrains Mono 400 |
| `initial` | three lines of body text | 0.8 | Cinzel 800 in `accent-text` |

### Type rules

1. **Cinzel appears only in the wordmark and in initials.** Never use it for headings or running
   text. Limiting Cinzel to rare moments keeps it memorable and keeps readers from tiring of it.
2. **One initial per entry at most, in the plain style:** a Cinzel 800 letter in `accent-text`, three
   lines of body text tall, with no box or ring. Use it in journal entries, blog posts, the brand story
   and the charter. Reference docs and specs don't get one.
3. **Never fake a style.** Fjalla One has one weight and no italic. Set `font-synthesis: none` so
   browsers don't invent bold or italic. Load only the weights in the table above.
4. **Numbers in tables use Inter with tabular figures** (`font-variant-numeric: tabular-nums`) so
   columns line up.
5. **Runes are ornament only.** They never carry meaning that isn't also written in Latin letters.
   Mark them `aria-hidden="true"` or give them a `title`. Leave them out of terminal output, because
   most terminal fonts lack runic glyphs.
6. **Self-host the font files.** Serve them from our own domain, not from a font CDN at runtime.
   Every request to a third-party font CDN sends the visitor's IP address to that provider. In
   January 2022 a German court (LG München I, 3 O 17493/20) ruled that embedding Google Fonts this way
   breached the GDPR, which set off a wave of warning letters to site owners. The OFL allows
   redistribution. When font files are committed to a repo, add `LICENSES/OFL-1.1.txt` and a
   `REUSE.toml` entry for them.
7. **Diagrams use Inter and the token palette, in a light and a dark render.** The render script
   applies both; see [diagrams](../../4-ways-of-working/diagrams.md).
8. **Where our fonts don't reach, the brand is the name, the colour and the tone.** GitHub README
   text, chat link previews and terminals all use their own fonts. Banners and social cards therefore
   are images exported from the wordmark.

## Foundations

**Decided 2026-12-13 (founder),** on Asgard's foundations page, with candidates added for a sober, precise brand:
crisper corners, smaller targets, a short motion. They are the same in both modes, and machine-readable in
[`tokens.css`](tokens.css) and [`tokens.json`](tokens.json) with the keys Asgard's token contract uses.

| Foundation | Value | Tokens | Kind |
| --- | --- | --- | --- |
| Spacing | 8, 12, 16, 24, 32, 48, 64 px | `--space-1` … `--space-7` | scale |
| Corners | 0, 2, 4 px; buttons 2 px | `--radius-sm`, `-md`, `-lg`, `-button` | scale |
| Depth | flat cards; one close shadow for what floats | `--shadow-card` (none), `--shadow-overlay` | scale |
| Motion | 150 ms, ease-out, a 4 px move, no overshoot | `--motion-duration`, `-easing`, `-distance` | scale |
| Breakpoints | 640, 960, 1280 px | `--bp-1` … `--bp-3` | scale |
| Focus | a 3 px ring in `text`, 2 px off; `on-accent` on orange | `--focus-color`, `--focus-color-on-accent`, `--focus-width`, `--focus-offset` | floor |
| Targets | 24 px at least; 44 px for touch | `--target`, `--target-touch` | floor |
| Type | body 17 px, line height 1.6, headings about 1.333 apart | the type scale below | scale |

### Foundation rules

1. **The brand owns every value; a product chooses among them.** A product picks the steps of a scale it uses, and
   how dense it is: a reading page stays roomy, a tool sits tight. A value that is not on a scale is a request to
   change the brand, decided once for every product. A floor holds in every product, which may go above it and never
   below.
2. **Depth comes from tone, not shadow.** On Midnight a black shadow barely shows, so a card rises one tone, to
   `surface`. Only what floats above the page (a menu, a dialog, a popover) takes `--shadow-overlay`, and a `border`
   as well: the shadow shows in light mode, and the tone and the border carry it in dark mode.
3. **Focus is a 3 px ring in `text`, 2 px off the control, and on an orange fill it is `on-accent`.** The `text` ring
   reaches 16.9:1 on `bg` and 15.6:1 on `surface` in dark mode (19.4:1 and 17.8:1 in light mode). On International
   Orange, dark mode's `text` is only 2.86:1, under the 3:1 a focus ring needs (WCAG 1.4.11), so a ring on an orange
   fill uses `on-accent`: 5.9:1 in both modes.
4. **Targets are 24 px at least** (WCAG 2.5.8), with 44 px for touch and reading pages. A dense desktop tool may use
   32 px controls and 24 px value buttons.
5. **Motion is short and exact:** 150 ms, ease-out, no overshoot. Where the device asks for reduced motion, nothing
   moves: the duration and the distance are zero.
6. **The type scale above stays as decided.** The chosen base (17 px), line height (1.6) and ratio (about 1.333)
   describe it; they don't replace its sizes.
7. **Spacing has no 4 px step.** A tool that needs a gap under 8 px asks for a change to the scale; it does not add
   one of its own.

## Icons

**Decided 2026-12-13 (founder),** on Asgard's icons page, after every set of Asgard's catalogue was drawn on the graph
viewer's bar in the dark palette: Lucide, outline, because "it looks precise, easy on the eyes and not over the top".
The files are in [`icons/`](icons/), one SVG per name, each drawn in the colour of the text around it
(`currentColor`), with the set's licence in [`icons/LICENSE`](icons/LICENSE).

| Decision | Value | Tokens | Kind |
| --- | --- | --- | --- |
| Family | Lucide 1.89.0, outline, and no other set | `icons` in `tokens.json` | brand |
| Stroke | 2 px on a 24 px canvas, round ends and joins | — | brand |
| Sizes | 16, 20, 24 px | `--icon-1` … `--icon-3`; `icon-sizes` | scale |
| Names | Asgard's minimum list of 27, and for tools `monitor`, `minus`, `maximize`, `file-text`, `pause` | the files in `icons/` | list |
| Name | an icon-only control has an accessible name and a tooltip | — | floor |
| Contrast | an icon that carries meaning alone: 3:1 against the colours next to it | — | floor |

Lucide is under the ISC licence; the icons Lucide derived from Feather are under MIT. Both texts are in
[`icons/LICENSE`](icons/LICENSE).

### Icon rules

1. **One family.** A product never mixes in another set and never draws its own icon. An icon the brand lacks is
   added here from the same Lucide release (Asgard's `icons-add` reads it), once for every product.
2. **Never a character in place of an icon.** No "−", "+", "×", "✓" or emoji standing in for one.
3. **A product picks a size from the scale:** 16 px in a control and beside UI text, 20 or 24 px beside larger text.
   The icon takes the colour of its text.
4. **An icon-only button has a name** (`aria-label`, WCAG 4.1.2) and a tooltip with the same words. An icon beside a
   visible label is hidden from screen readers (`aria-hidden="true"`).
5. **An icon that carries meaning alone reaches 3:1** against the colours next to it (WCAG 1.4.11). Every text and
   status colour does on `bg` and `surface`, and `on-accent` does on orange: 4.46:1 at the least (light `warn` on
   `surface`).
6. **The names are the brand's.** `monitor` stays `monitor` if the set ever changes: the new set's own name for it is
   mapped to this one, so no product's names break.

## Logo

**Decided 2026-10-12.** An ouroboros of carved, interlocking scales biting its orange tail, which
carries a gate, with the `OUROBORIC.DEV` wordmark in Cinzel 800. In dark mode the snake turns light
(`#EDEFF3`), so it never merges with the background; the tail stays International Orange in both
modes.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="logo/ouroboric-logo-horizontal-dark.svg">
  <img alt="Ouroboric logo: a carved snake biting its orange tail, next to the wordmark OUROBORIC.DEV" src="logo/ouroboric-logo-horizontal.svg" width="420">
</picture>

The files, usage rules and favicon are in [logo](logo/README.md); the proposals and explorations
behind them are in [logo concepts](logo/concepts/README.md). The logo files are trademarks, covered by
`TRADEMARKS.md` rather than the documentation licence.
