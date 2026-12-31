import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const css = readFileSync(new URL('../page.css', import.meta.url), 'utf8');
const wrangler = readFileSync(new URL('../../wrangler.toml.example', import.meta.url), 'utf8');

test('index.html loads mode.js in the head and page.js as a module', () => {
  assert.match(html, /<script src="mode\.js"><\/script>/);
  assert.match(html, /<script type="module" src="js\/page\.js" defer><\/script>/);
});

test('the shell has one h1 and the select hides its native arrow so the brand chevron is the only one', () => {
  assert.match(html, /<h1 class="visually-hidden">Board<\/h1>/);
  assert.match(css, /\.visually-hidden\s*\{[^}]*position:\s*absolute/);
  assert.match(css, /\.select select\s*\{[^}]*appearance:\s*none/);
});

test('wrangler serves ./ui as assets and routes /api/* to the Worker first', () => {
  assert.match(wrangler, /\[assets\]/);
  assert.match(wrangler, /directory = "\.\/ui"/);
  assert.match(wrangler, /run_worker_first = \["\/api\/\*"\]/);
});

test('the shell uses the brand logo pair, favicons and the Lucide icon sprite', () => {
  assert.match(html, /<link rel="icon" href="logo\/favicon\.ico"/);
  assert.match(html, /<link rel="icon" href="logo\/favicon\.svg"/);
  assert.match(html, /<img class="logo" data-logo="light" src="logo\/ouroboric-logo-horizontal\.svg"/);
  assert.match(html, /<img class="logo" data-logo="dark" src="logo\/ouroboric-logo-horizontal-dark\.svg"/);
  for (const id of ['search', 'plus', 'close', 'chevron-down', 'sun', 'moon', 'star', 'clock', 'user', 'pencil', 'link', 'file-text', 'alert', 'check', 'info', 'trash', 'minus', 'circle']) {
    assert.match(html, new RegExp(`<symbol id="icon-${id}"`), `missing icon symbol ${id}`);
  }
});

test('page.css self-hosts the brand fonts, forbids fake styles and declares no hex colours', () => {
  for (const face of ['Inter', 'JetBrains Mono', 'Literata']) {
    assert.match(css, new RegExp(`@font-face\\s*\\{[^}]*font-family:\\s*'${face}'`, 's'), `missing @font-face for ${face}`);
  }
  assert.match(css, /font-synthesis:\s*none/);
  assert.doesNotMatch(css, /#[0-9A-Fa-f]{3,8}\b/);
});

test('the brand font and logo files are present', () => {
  for (const f of ['../fonts/Inter[opsz,wght].woff2', '../fonts/JetBrainsMono[wght].woff2', '../fonts/Literata[opsz,wght].woff2', '../logo/ouroboric-logo-horizontal.svg', '../logo/ouroboric-logo-horizontal-dark.svg', '../logo/favicon.svg', '../logo/favicon.ico']) {
    assert.equal(existsSync(new URL(f, import.meta.url)), true, `missing ${f}`);
  }
});
