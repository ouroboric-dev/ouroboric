# Board UI

Static HTML, CSS and ES modules — no build step. The Worker serves this
folder as static assets, with `/api/*` routed to the Worker first (see
`../wrangler.toml.example`).

## Tests

Node 22 or later, standard library only:

```bash
node --test "board/ui/test/*.test.mjs"
```

## Brand checks

```bash
scripts/tokens-copy.sh --check board/ui/tokens.css
python3 -I scripts/brand_copy.py --check --source . --tokens board/ui/tokens.css board/DESIGN.md
```

## Serve locally

```bash
python3 -m http.server -d board/ui
```

Then point a stubbed `/api` at the page (for example a small static
server returning `bd --json` shapes for `GET /api/issues`). No live
Worker is required for the model and API tests: they stub `fetch`.

## Brand copies

Fonts, icons and the logo are brand copies, never regenerated,
recoloured or redrawn:

- Fonts: `fonts/`, sources and SHA-256 in `fonts/SOURCES.md`
  (from `docs/7-branding/identity/fonts/`).
- Icons: the 18 Lucide 1.89.0 symbols in `index.html`, copied verbatim
  from `docs/7-branding/identity/icons/`.
- Logo: `logo/` (from `docs/7-branding/identity/logo/`).

`page.css` declares no colour of its own: every colour comes from
`tokens.css` via `var()`.
