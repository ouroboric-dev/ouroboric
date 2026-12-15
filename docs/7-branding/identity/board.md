---
title: Brand board
status: draft
date: 2026-12-15
related: [README.md, tokens.json, logo/README.md, ../imagery.md]
style: reference
---

<!-- Generated from the brand inputs: do not edit; make the board again instead. -->
<!-- inputs: sha256:cb18835a4942f6fa919c50ade165c8a4a55960b1ce651cd884781325823c0547 -->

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
| accent-text on bg | 5.89:1 | 4.5:1 | passes |
| accent-text on surface | 5.43:1 | 4.5:1 | passes |
| on-accent on accent | 5.89:1 | 4.5:1 | passes |
| accent on bg | 5.89:1 | 3:1 | passes |
| accent on surface | 5.43:1 | 3:1 | passes |
| border on bg | 1.46:1 | none | reported |
| border on surface | 1.35:1 | none | reported |

The message colours (ok, warn, crit) colour the products' system messages only. They are not part of the brand, so the board leaves them out; they are in tokens.json, and the brand check checks their contrast.

## Type

### Wordmark: Cinzel

Licence: not shipped: the reader's device supplies it (fallback Georgia, serif).

### Display: Fjalla One

Licence: not shipped: the reader's device supplies it (fallback 'Arial Narrow', sans-serif).

### Heading: Literata

Licence: not shipped: the reader's device supplies it (fallback Georgia, serif).

### Body: Literata

Licence: not shipped: the reader's device supplies it (fallback Georgia, serif).

### Ui: Inter

Licence: not shipped: the reader's device supplies it (fallback system-ui, sans-serif).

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
| Corner radius | small 0 px, medium 2 px, large 4 px, button 2 px |
| Elevation | card: `none`; overlay: `0 1px 2px rgba(0, 0, 0, .24), 0 4px 12px rgba(0, 0, 0, .2)` |
| Motion | an entrance moves 4 px over 150 ms, easing `cubic-bezier(.2, 0, 0, 1)`; where the device asks for reduced motion: none |
| Focus | a 3 px ring in the text colour, 2 px from the element |
| Touch target | at least 24 px |
| Breakpoints | 640 px, 960 px, 1280 px |

![The spacing steps](board/foundations-space.svg)

![The corner radii](board/foundations-radius.svg)

![The elevations, each as a card over the background](board/foundations-elevation.png)

## Components

![The components in light mode](board/components-light.png)

![The components in dark mode](board/components-dark.png)

| Component | Variant | Built from |
| --- | --- | --- |
| button | not chosen | not chosen yet; radius-button, height at least target, label in the ui face at text-small, weight 600 |
| link | not chosen | not chosen yet; text in accent-text |
| field | standard | placeholder in muted, value in the body face; label in the ui face at text-small; control on surface, 1 px border, radius-md, height at least target, focus ring from the focus tokens |
| card | not chosen | not chosen yet; padding space-3, heading in the heading face at text-h3 |
| message | not chosen | not chosen yet; padding space-2 and space-3, radius-md, text at text-small |
| navigation | not chosen | not chosen yet; padding space-3 and space-4, 1 px bottom border, links in the ui face at text-small, each at least target high |
| image | not chosen | not chosen yet; a placeholder tone of accent over surface |
| icon | outline | outlined strokes; 22 px, accent-text |

The icons are lucide, outline, from [icons/](icons/README.md): every product names one of them and draws it in the text colour.

## Applications

The first places the brand appears, made from the logo and the palette. Copy each one from the folder `applications/` next to this page.

- **Profile picture**, square, 1080 pixels, from the mark: ![The profile picture](applications/profile-picture.png)
- **Link preview**, 1200 by 630 pixels, shown when a link is shared in a chat: ![The link preview](applications/link-preview.png)
- **Email signature**: [email-signature.html](applications/email-signature.html), with the logo at twice its size so it stays sharp on high-resolution screens: ![The signature logo](applications/signature-logo@2x.png)

## Accepted exceptions

The founder chose to keep these, with her reasons. Each names one check on one value; if the value changes, the check applies again.

| Check | Value | Reason | By | Date |
| --- | --- | --- | --- | --- |
| contrast:light:warn/surface | #9A6700/#F4F5F7 | Warn on surface is 4.46:1 against 4.5; warn is used on bg only by the status-on-bg rule, so the pairing is forbidden rather than the token darkened. | Bruno | 2026-12-15 |
| focus:light:on-accent | #0B0D12/#0B0D12 | Text ring on the dark on-accent ground in light mode is 1.00:1. No palette ring colour passes every fill (lesson 14 measure); the text/on-accent pair stays and this break is kept knowingly. | Bruno | 2026-12-15 |
| focus:dark:accent | #EDEFF3/#FF4F00 | Dark-mode text ring on accent is 2.86:1, under 3:1; the on-accent-role pair carries accent grounds, and no single ring passes all fills. | Bruno | 2026-12-15 |
| focus:dark:ok | #EDEFF3/#3FB950 | Dark-mode text ring on ok is 2.20:1; kept knowingly (lesson 14 measure: no single ring colour passes every fill). | Bruno | 2026-12-15 |
| focus:dark:warn | #EDEFF3/#D29922 | Dark-mode text ring on warn is 2.19:1; kept knowingly (lesson 14 measure: no single ring colour passes every fill). | Bruno | 2026-12-15 |
| focus:dark:crit | #EDEFF3/#F85149 | Dark-mode text ring on crit is 2.91:1; kept knowingly (lesson 14 measure: no single ring colour passes every fill). | Bruno | 2026-12-15 |

## Open items

None.
