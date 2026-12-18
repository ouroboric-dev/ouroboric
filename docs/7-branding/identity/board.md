---
title: Brand board
status: draft
date: 2026-12-18
related: [README.md, tokens.json, logo/README.md, ../imagery.md]
style: reference
---

<!-- Generated from the brand inputs: do not edit; make the board again instead. -->
<!-- inputs: sha256:f2adec04bdf866554162be4dc9b00d2cec90ec12213eec49985e744d9ba26e44 -->

# Brand board

The palette, the fonts, the logo and sample images together, for the brand stop.

## Palette

### Light

![The light palette](board/palette-light.svg)

| Pair | Ratio | Minimum | Result |
| --- | --- | --- | --- |
| text on bg | 19.43:1 | 4.5:1 | passes |
| text on surface | 17.81:1 | 4.5:1 | passes |
| muted on bg | 7.17:1 | 4.5:1 | passes |
| muted on surface | 6.57:1 | 4.5:1 | passes |
| accent-text on bg | 5.76:1 | 4.5:1 | passes |
| accent-text on surface | 5.28:1 | 4.5:1 | passes |
| on-accent on accent | 5.89:1 | 4.5:1 | passes |
| accent on bg | 3.29:1 | 3:1 | passes |
| accent on surface | 3.02:1 | 3:1 | passes |
| border on bg | 1.37:1 | none | reported |
| border on surface | 1.26:1 | none | reported |

### Dark

![The dark palette](board/palette-dark.svg)

| Pair | Ratio | Minimum | Result |
| --- | --- | --- | --- |
| text on bg | 16.88:1 | 4.5:1 | passes |
| text on surface | 15.56:1 | 4.5:1 | passes |
| muted on bg | 7.64:1 | 4.5:1 | passes |
| muted on surface | 7.04:1 | 4.5:1 | passes |
| accent-text on bg | 5.35:1 | 4.5:1 | passes |
| accent-text on surface | 4.93:1 | 4.5:1 | passes |
| on-accent on accent | 5.89:1 | 4.5:1 | passes |
| accent on bg | 5.89:1 | 3:1 | passes |
| accent on surface | 5.43:1 | 3:1 | passes |
| border on bg | 1.46:1 | none | reported |
| border on surface | 1.35:1 | none | reported |

The message colours (ok, warn, crit) colour the products' system messages only. They are not part of the brand, so the board leaves them out; they are in tokens.json, and the brand check checks their contrast.

## Type

### Wordmark: Cinzel

![Cinzel in each weight](board/type-wordmark.png)

Set at 50.5 px with line height 1.1.

Licence: known open licence OFL-1.1.

### Display: Cinzel

![Cinzel in each weight](board/type-display.png)

Set at 50.5 px with line height 1.1.

Licence: known open licence OFL-1.1.

### Heading: Literata

![Literata in each weight](board/type-heading.png)

Set at 28.4 px with line height 1.2.

Licence: known open licence OFL-1.1.

### Body: Inter

![Inter in each weight](board/type-body.png)

Set at 16 px with line height 1.5.

Licence: known open licence OFL-1.1.

### Ui: JetBrains Mono

![JetBrains Mono in each weight](board/type-ui.png)

Set at 14 px with line height 1.5.

Licence: known open licence OFL-1.1.

### Mono: JetBrains Mono

![JetBrains Mono in each weight](board/type-mono.png)

Set at 14 px with line height 1.5.

Licence: known open licence OFL-1.1.

### Ornament: Noto Sans Runic

![Noto Sans Runic in each weight](board/type-ornament.png)

Set at 50.5 px with line height 1.1.

Licence: known open licence OFL-1.1.

This check compares licence files and font data. It is not legal advice.

## Logo

The logo is not processed yet.

## Sample images

No sample image yet.

![The light palette](board/palette-strip.svg)

## Foundations

| Foundation | Value |
| --- | --- |
| Spacing | 8 px, 12 px, 16 px, 24 px, 32 px, 48 px, 64 px |
| Corner radius | small 2 px, medium 4 px, large 6 px, button 4 px |
| Elevation | card: `0 2px 4px rgba(0, 0, 0, .08), 0 10px 28px rgba(0, 0, 0, .12)`; overlay: `0 16px 48px rgba(0, 0, 0, .24)` |
| Motion | an entrance moves 4 px over 150 ms, easing `cubic-bezier(.2, 0, 0, 1)`; where the device asks for reduced motion: none |
| Focus | a 2 px ring in the text colour, 2 px from the element; on an accent fill, the on-accent colour |
| Pointer target | at least 32 px |
| Touch target | at least 44 px |
| Breakpoints | 640 px, 960 px, 1280 px |

![The spacing steps](board/foundations-space.svg)

![The corner radii](board/foundations-radius.svg)

![The elevations, each as a card over the background](board/foundations-elevation.png)

## Components

![The components in light mode](board/components-light.png)

![The components in dark mode](board/components-dark.png)

| Component | Variant | Built from |
| --- | --- | --- |
| button | filled | fill accent, label on-accent, border accent; radius-button, height at least the touch target, label in the ui face at text-small, weight 600 |
| link | colour | no underline until hover; text in accent-text |
| field | standard | placeholder in muted, value in the body face; label in the ui face at text-small; control on surface, 1 px border, radius-md, height at least the touch target, focus ring from the focus tokens |
| card | raised | fill surface, 1 px border, shadow-card; padding space-3, heading in the heading face at text-h3 |
| message | tint | fill 10% of the message colour over bg, text in the message colour; padding space-2 and space-3, radius-md, text at text-small |
| navigation | left | logo at the start, links at the end; padding space-3 and space-4, 1 px bottom border, links in the ui face at text-small, each at least the touch target high |
| image | rounded | radius-md; a placeholder tone of accent over surface |
| icon | outline | outlined strokes; 22 px, accent-text |

The icons are lucide, outline, from [icons/](icons/README.md): every product names one of them and draws it in the text colour.

## Applications

The first places the brand appears, made from the logo and the palette. Copy each one from the folder `applications/` next to this page.

- **Profile picture**, square, 1080 pixels, from the mark: ![The profile picture](applications/profile-picture.png)
- **Link preview**, 1200 by 630 pixels, shown when a link is shared in a chat: ![The link preview](applications/link-preview.png)
- **Email signature**: [email-signature.html](applications/email-signature.html), with the logo at twice its size so it stays sharp on high-resolution screens: ![The signature logo](applications/signature-logo@2x.png)

## Accepted exceptions

The founder chose to keep these, with the founder's reasons. Each names one check on one value; if the value changes, the check applies again.

| Check | Value | Reason | By | Date |
| --- | --- | --- | --- | --- |
| focus:light:on-accent | #0B0D12/#0B0D12 | on-accent is a foreground role, never a surface; the ring's visibility on the accent fill is graded separately at 5.89:1; PAIRS makes 3:1 unreachable by construction | Bruno Guilhermo de Barros Valério | 2026-12-18 |

## Open items

None.
