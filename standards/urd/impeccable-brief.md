---
title: Impeccable judging brief
status: accepted
date: 2026-12-13
version: 1
related: [impeccable.md]
style: agent-facing
---

# Brief for an Impeccable {{kind}}

The judging script fills in this template and writes it as `brief.md` in the judging folder. A placeholder is
written `{{name}}`. The fixed text is the same for every judge.

You are judging a build. You work in this folder only.

## What to do

Run Impeccable's `{{kind}}` on the build in `build/`. Judge this scope:

{{scope}}

## What is served

- The build: {{build}}
- The fixture: {{fixture}}

Each state below is served at its own URL. Each line gives the state's name, its URL, the localStorage key and the
JSON value to set under that key before the first load of the page.

<!-- The script writes {{states}} as one line per state: the name, the URL (the template carries {{url:<state>}}
until serve.sh writes the real one), the key `ygg-graph-seen:<run id>`, and its JSON value. -->

{{states}}

For each state, open the browser, set the localStorage value, then load the URL. Do not set anything else.

## Rules

- Read nothing outside this folder. That means no memory, no `.impeccable/` history, and no other checkout.
- The assessors set the scores. Do not choose a score to match a number you expect.
- Write the report in Impeccable's own format.
- Do not open a Since Last Run comparison.
