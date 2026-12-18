---
name: Ouroboric
description: The Ouroboric brand, the design language every product in the tree inherits. Dark first; light equally supported.
colors:
  bg: "#0B0D12"
  surface: "#14171F"
  border: "#2A303C"
  text: "#EDEFF3"
  muted: "#9AA3B2"
  accent: "#FF4F00"
  accent-text: "#F24B00"
  on-accent: "#0B0D12"
  ok: "#1E9540"
  warn: "#B07600"
  crit: "#F5313F"
typography:
  wordmark:
    fontFamily: "Cinzel, Georgia, 'Times New Roman', serif"
    fontWeight: 600
  display-xl:
    fontFamily: "Cinzel, Georgia, 'Times New Roman', serif"
    fontSize: "4.206rem"
    fontWeight: 400
    lineHeight: 1.1
  display:
    fontFamily: "Cinzel, Georgia, 'Times New Roman', serif"
    fontSize: "3.156rem"
    fontWeight: 400
    lineHeight: 1.1
  h1:
    fontFamily: "Literata, Georgia, 'Times New Roman', serif"
    fontSize: "2.369rem"
    fontWeight: 400
    lineHeight: 1.2
  h2:
    fontFamily: "Literata, Georgia, 'Times New Roman', serif"
    fontSize: "1.775rem"
    fontWeight: 400
    lineHeight: 1.2
  h3:
    fontFamily: "Literata, Georgia, 'Times New Roman', serif"
    fontSize: "1.331rem"
    fontWeight: 400
    lineHeight: 1.2
  h4:
    fontFamily: "Literata, Georgia, 'Times New Roman', serif"
    fontSize: "1.125rem"
    fontWeight: 600
    lineHeight: 1.3
  body:
    fontFamily: "Inter, Helvetica, Arial, sans-serif"
    fontSize: "1rem"
    fontWeight: 300
    lineHeight: 1.5
  body-strong:
    fontFamily: "Inter, Helvetica, Arial, sans-serif"
    fontSize: "1rem"
    fontWeight: 600
    lineHeight: 1.5
  small:
    fontFamily: "Inter, Helvetica, Arial, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 300
    lineHeight: 1.5
  ui:
    fontFamily: "JetBrains Mono, ui-monospace, monospace"
    fontSize: "0.875rem"
    fontWeight: 600
    lineHeight: 1.45
  ui-strong:
    fontFamily: "JetBrains Mono, ui-monospace, monospace"
    fontSize: "0.875rem"
    fontWeight: 800
    lineHeight: 1.45
  caption:
    fontFamily: "JetBrains Mono, ui-monospace, monospace"
    fontSize: "0.75rem"
    fontWeight: 400
    lineHeight: 1.4
  mono:
    fontFamily: "JetBrains Mono, ui-monospace, monospace"
    fontSize: "0.875em"
    fontWeight: 600
    lineHeight: 1.5
  mono-strong:
    fontFamily: "JetBrains Mono, ui-monospace, monospace"
    fontSize: "0.875em"
    fontWeight: 800
    lineHeight: 1.5
  initial:
    fontFamily: "Cinzel, Georgia, serif"
    fontWeight: 800
    lineHeight: 0.8
  ornament:
    fontFamily: "Noto Sans Runic, cursive"
    fontWeight: 400
rounded:
  sm: "2px"
  md: "4px"
  lg: "6px"
  button: "4px"
spacing:
  space-1: "8px"
  space-2: "12px"
  space-3: "16px"
  space-4: "24px"
  space-5: "32px"
  space-6: "48px"
  space-7: "64px"
components:
  diagram-gate:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-accent}"
    typography: "{typography.ui}"
  diagram-cond:
    backgroundColor: "{colors.bg}"
    textColor: "{colors.text}"
    typography: "{typography.ui}"
  diagram-inverse:
    backgroundColor: "{colors.text}"
    textColor: "{colors.bg}"
    typography: "{typography.ui}"
  initial:
    textColor: "{colors.accent-text}"
    typography: "{typography.initial}"
---

# Design System: Ouroboric

Scope: the brand itself, as `docs/7-branding/` records it. This repo renders no product UI, so no `DESIGN.md` sits at
its root. This file is the source of the brand part of every product's `DESIGN.md`.

**Source of truth.** [`identity/README.md`](identity/README.md), with `tokens.css` and `tokens.json` beside it, and
[`voice/README.md`](voice/README.md). A change goes into the identity first, then here. The colour values in the front
matter are the dark mode, which comes first; the light values are in the Colors section.

**How a product gets it.** `scripts/brand-copy.py` copies two blocks into a product's `DESIGN.md`: this file's colors,
typography, rounded and spacing into the product's front matter, and its sections from Overview on into a
`## Brand: Ouroboric` section, before the product's own. impeccable's map of a `DESIGN.md` takes tokens from the front
matter only, so both blocks are needed. The product's lint runs `brand-copy --check` against this file on `main`: a
brand change fails every product until it copies again. The same check covers the product's copy of `tokens.css`.

## Overview

<!-- markdownlint-disable-next-line MD036 -->
**Creative North Star: "The Gated Ring"**

Ouroboric is named for the ouroboros, the snake that bites its own tail, and being ouroboric is the company's
strongest principle: recursion, and above all recursive self-improvement. The factory runs its own loop and comes out
better, measured run against run. The logo carries that story. A ring of carved, interlocking scales closes on
itself, and its tail is International Orange and carries a gate: the improvement is gated, by deterministic measures,
heuristics, AI review and, last, a human's judgement. Midnight is the ring; orange appears only where the loop is
gated and a human decides.

Around the symbol, the brand tells its story in Norse myth (`docs/7-branding/story/naming-and-mythology.md`). Every
product and component name has a reason in the lore: Yggdrasil the tree, Odin the orchestrator, Jormungandr the loop,
Gleipnir the harness. The myth is a naming system with reasons, not decoration. It shows up visually in rare,
carved moments: the Cinzel wordmark, display and initial, and the runic ornament on the banner.

The brand is disruptive, driven by innovation and science, and it says so with excitement and passion. It wants a
strong colour, not a quiet one. It must not look like a muted "tasteful" palette, like Norse fantasy kitsch (game
runes everywhere, gold, blood red, horned helmets), like the generic AI-SaaS look (purple-blue gradients, glass,
glowing cards, sparkles), like hacker-terminal neon (green on black, scanlines, glow), or like pragmatic enterprise
tools such as JIRA, grey and form-filled.

**Key Characteristics:**

- Dark first (Midnight), light equally supported; every pair passes WCAG AA in both modes.
- One accent, International Orange, meaning "brand" and "a human decides here".
- Carved lettering over a light reading face: Cinzel for the name and the display, Literata for headings, Inter for
  reading text, JetBrains Mono for the interface.
- Carved, not glossy: no gradients, no glow; a card rises by tone and a soft two-part shadow.
- Sharp and exact: corners of 2 to 6 px, short motion with no overshoot, one family of line icons.

## Colors

Midnight neutrals and one loud accent: the restraint of the neutrals is what lets the orange mean something.

### Primary

- **International Orange** (`#FF4F00`, both modes): the logo's tail, primary actions, approval points in diagrams,
  highlights. As a shape it passes on both backgrounds (5.9:1 dark, 3.3:1 light).
- **International Orange, text** (`#F24B00` dark, `#B83A00` light): the accent used as text, such as links and the
  initial (5.35:1 on `bg` and 4.93:1 on `surface` in dark mode; 5.76:1 and 5.28:1 in light mode).
- **On orange** (`#0B0D12`, both modes): text and icons on an orange fill (5.89:1).

### Neutral

- **Midnight / White** (`#0B0D12` dark, `#FFFFFF` light): the page background.
- **Panel Slate / Panel Mist** (`#14171F` dark, `#F4F5F7` light): panels, code, sidebars, diagram groups.
- **Border** (`#2A303C` dark, `#D8DCE3` light): dividers and outlines; decorative only, never the sole carrier of
  meaning.
- **Frost / Midnight** (`#EDEFF3` dark, `#0B0D12` light): body text, and the snake in the dark logo files.
- **Steel** (`#9AA3B2` dark, `#4F5868` light): secondary text, diagram lines.

### Status

- **ok** (`#1E9540` dark, `#197B35` light), **warn** (`#B07600` / `#916100`), **crit** (`#F5313F` / `#CF222E`): passed,
  warning and failed. They stay separate from the accent.

### Named Rules

**The Midnight-on-Orange Rule.** Text on orange is Midnight, never white. White on International Orange is 3.3:1 and
fails; Midnight is 5.89:1.

**The One Gate Rule.** Orange marks the brand and the places where a human decides. It never marks an error: failed
states use `crit`.

## Typography

**Wordmark and Display:** Cinzel (Georgia, serif): 600 in the wordmark, 400 in the display. Carved Roman capitals.
**Initial:** Cinzel 800. The drop cap, kept rare so it stays memorable.
**Heading:** Literata 400, strong 600 (Georgia, serif). A reading serif for section headings in docs, specs and the
journal.
**Body:** Inter 300, strong 600 (Helvetica, Arial, sans-serif). Running text, tables, numbers, and every diagram.
**Interface and Mono:** JetBrains Mono 600, strong 800 (ui-monospace). Buttons, labels, navigation, code, CLI, logs,
hashes, run IDs.
**Ornament:** Noto Sans Runic 400. `ᛟᚢᚱᛟᛒᛟᚱᛁᚲ` spells OUROBORIC in Elder Futhark.

All faces are OFL 1.1, self-hosted as variable woff2 files (`identity/fonts.css`). The scale has a base of 16 px, a
ratio of 1.333 and a minimum of 16 px.

### Hierarchy

- **Display XL** (Cinzel 400, 4.206rem (67.3 px), 1.1): slide covers, hero titles.
- **Display** (Cinzel 400, 3.156rem (50.5 px), 1.1): large page titles.
- **H1 / H2 / H3** (Literata 400, 2.369rem / 1.775rem / 1.331rem, 1.2): page and section headings.
- **H4** (Literata 600, 1.125rem, 1.3): minor headings.
- **Body** (Inter 300, 1rem (16 px), 1.5): running text; strong is 600.
- **Small** (Inter 300, 0.875rem (14 px), 1.5): notes and table cells.
- **UI / Caption** (JetBrains Mono 600 / 400, 0.875rem / 0.75rem, 1.45 / 1.4): interface text; strong UI is 800.
- **Mono** (JetBrains Mono 600, 0.875em of its context, 1.5): code and identifiers; strong is 800.
- **Initial** (Cinzel 800 in accent-text, three lines of body tall, 0.8).

### Named Rules

**The Masthead Rule.** Cinzel appears only in the wordmark, the display sizes and initials, never in headings (h1 to
h4), the interface or running text.

**The No-Fake-Style Rule.** Set `font-synthesis: none` and load only the listed weights: Cinzel 400 as display has no
bold and no italic.

**The Latin-First Rule.** Runes are ornament only: `aria-hidden="true"` or a `title`, never in terminal output.

## Layout

The brand owns every value; a product chooses among them. A **scale** is a menu of steps, and a product picks the
ones it uses: a reading page stays roomy, a tool sits tight. A **floor** is a minimum every product keeps, because
some user cannot work without it; a product may go above it, never below.

- **Spacing** (scale): 8, 12, 16, 24, 32, 48, 64 px (`--space-1` … `--space-7`). There is no 4 px step.
- **Breakpoints** (scale): 640, 960, 1280 px (`--bp-1` … `--bp-3`).
- **Targets** (floor): 32 px at least for a pointer, 44 px for touch and reading pages (`--target`,
  `--target-touch`).
- **Focus** (floor): a 2 px ring in `text`, 2 px off the control; on an orange fill the ring is `on-accent`
  (`--focus-color`, `--focus-color-on-accent`, `--focus-width`, `--focus-offset`).
- **Motion** (scale): 150 ms, `cubic-bezier(.2, 0, 0, 1)`, a 4 px move, no overshoot (`--motion-duration`,
  `--motion-easing`, `--motion-distance`). Reduced motion (floor): when the device asks, nothing moves.

### Named Rules

**The Scale Rule.** A value that is not on the brand's scale is a request to change the brand, decided once for
every product; a product never adds a step of its own.

**The Floor Rule.** Focus, targets and reduced motion hold in every product, which may go above them and never
below.

**The No-4-Pixel Rule.** A tool that needs a gap under 8 px asks for a change to the spacing scale.

## Elevation & Depth

Depth comes from tone first, and a soft shadow second. On Midnight a black shadow barely shows, so a card rises one
tone, to `surface`, and the raised card also takes `--shadow-card`.

<!-- markdownlint-disable-next-line MD036 -->
**Shadow Vocabulary**

- **Card** (`0 2px 4px rgba(0, 0, 0, .08), 0 10px 28px rgba(0, 0, 0, .12)`, `--shadow-card`): a raised card.
- **Overlay** (`0 16px 48px rgba(0, 0, 0, .24)`, `--shadow-overlay`): what floats above the page (a menu, a dialog,
  a popover), with a `border` as well: the shadow shows in light mode, and the tone and the border carry it in dark
  mode.

### Named Rules

**The Tone-First Rule.** A card rises by tone and then by `--shadow-card`; only what floats takes `--shadow-overlay`.

## Shapes

Corners are small: 2, 4 and 6 px (`--radius-sm`, `--radius-md`, `--radius-lg`), and buttons 4 px (`--radius-button`).
No pills and no large rounding.

### Named Rules

**The Sharp Corner Rule.** Corners come from 2, 4 and 6 px only.

## Components

The brand's own rendered pieces are the logo, the initial, the diagram theme and the icon set. A product's
components are in its own sections.

- **Logo**: use the files in `docs/7-branding/identity/logo/` as they are: light files on light grounds, `-dark` files
  on dark ones; clear space of a quarter of the icon's height; the icon from 48 px, the horizontal logo from 36 px
  tall; the favicon below 48 px. The only change allowed is a state dot in a favicon copy (`favicon-<state>.svg`).
- **Initial**: one per article at most: a Cinzel 800 capital in accent-text, three lines of body tall, no box or
  ring. Journal entries, blog posts, the story and the charter; never reference docs or specs.
- **Diagram gate** (Mermaid class `gate`): an orange fill with Midnight text and outline, for an approval point, a
  hard stop or a trust boundary.
- **Diagram conditional step** (class `cond`): a `bg` fill with a 2 px dashed orange outline (5 3).
- **Diagram inverse** (class `inverse`): a text-coloured fill with `bg` text, for emphasis.
- **Icons**: Lucide 1.89.0, outline: a 2 px stroke on a 24 px canvas, round ends and joins, in the colour of the text
  around it. The files are in `docs/7-branding/identity/icons/`: Asgard's minimum list of 29, and for tools `monitor`,
  `minus`, `maximize`, `file-text`, `pause`, `circle`, `play` and `clock` (37 files). Sizes 16, 20 and 24 px (`--icon-1` … `--icon-3`): 16 px in a control
  and beside UI text.

Diagrams are set in Inter, the body face, and rendered twice, light and dark, from `tokens.json` by
`scripts/diagrams.sh`.

## Do's and Don'ts

### Do

- **Do** put Midnight (`#0B0D12`) text on International Orange (`#FF4F00`).
- **Do** use `accent-text` (`#B83A00` light, `#F24B00` dark) for orange text.
- **Do** keep orange for the brand and for human approval points.
- **Do** raise a card by tone (`surface` on `bg`), and keep the shadow for what floats.
- **Do** give every diagram a light and a dark render, and alt text.
- **Do** give an icon-only button an accessible name (`aria-label`) and a tooltip with the same words.
- **Do** self-host the fonts; never load them from a font CDN.
- **Do** give every new name a reason in the Norse lore that explains its job in one sentence.

### Don't

- **Don't** put white text on orange (3.3:1, fails).
- **Don't** use orange for errors; use `crit`.
- **Don't** use a spacing, corner, duration or icon size that is not on the brand's scale.
- **Don't** put a character or an emoji in place of an icon ("−", "+", "×", "✓").
- **Don't** mix in another icon set or draw your own icon; ask the brand for one it lacks.
- **Don't** recolour, rotate, stretch, outline or add effects to the logo, or rebuild the wordmark from the font.
- **Don't** use Cinzel for headings (h1 to h4), the interface or running text.
- **Don't** write colour codes into diagram sources; use the names the render script provides.
- **Don't** reach for muted "tasteful" palettes, Norse fantasy kitsch, AI-SaaS gradients and glass, hacker neon, or
  grey enterprise-tool screens.
