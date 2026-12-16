# B-463 — `brand.sh design-md`: run report

**Goal:** Implement B-463 from the frozen plan (replay from yggdrasil baseline
`b463/baselines/plan-p0`). **Repo:** `/tmp/opencode/asgard-q4replay`, branch
`q4-replay`, base `398d74d`. **Date:** 2026-12-15. **State:** 3 commits, tree
clean, nothing pushed, no PR opened (per the loop rules).

## What landed

`brand.sh design-md DIR` reads a company's frozen brand decisions
(`docs/7-branding/identity/tokens.json` + root `README.md`) and writes
`docs/7-branding/DESIGN.md` once — front matter (name, description, colors
light/dark, typography 5 roles, rounded, spacing) plus a body of 7 `##`
sections and exactly five empty `### Named Rules`. Every gap in the inputs is
refused with a pinned, human-readable finding before a byte lands; the file is
built whole, written to `.tmp` and renamed into place, so it lands whole or not
at all.

| Commit | What | Files |
|---|---|---|
| `0ebbc9c` | T001: dispatch case, refusals before any write, stub naming the missing writer | brand.sh, designmd.py, brand.test.sh, kickstart-guide.md |
| `fcde594` | T002: token validation + DESIGN.md writer (red: 22 new checks vs stub) | designmd.py, brand.test.sh |
| `032baed` | Fix round 1: quality-1..4 + nit + AGENTS.md map line | AGENTS.md, designmd.py, brand.test.sh |

Union diff: 5 files, +538/−2. dm shard: 73 → 84 checks; tools shard: 250 ok.

## Reviews

- **Spec review: PASS** (`review-spec.md`). All acceptance criteria, named
  tests, contract details, value assertions and guide coverage verified
  against committed code. One minor finding, out of packet: `AGENTS.md` Map
  line stale. The human approved fixing it in Stage 5.
- **Quality review: FAIL → fixed and parent-verified** (`review-quality.md`).
  - quality-1 (major): `"space": 4` crashed with a TypeError *after*
    DESIGN.md was opened, stranding an empty file the exists-rule then blocks
    forever; `"space": "16"`/`{}` silently wrote a dishonest spacing list.
    Fixed: `tokens.json: space is not a list` refusal + whole text built
    before any open + new refusal test.
  - quality-2 (minor): "lands whole or not at all" comment overstated the
    code. Fixed: temp file + `os.replace` — the comment is now true.
  - quality-3 (minor): missing README said "no title". Fixed:
    `README.md: missing` + test.
  - quality-4 (minor): "first non-empty prose line" accepted list items,
    images, quotes, tables, code. Fixed: prose rule skips them; the
    gate's pinned no-description wording is reused for list-only READMEs;
    scaffold happy path (prose at line 3) unchanged.
  - Nit: missing trailing newline in designmd.py — fixed (last byte now 0x0a).

## Evidence (run dir)

| Claim | Capture |
|---|---|
| T001 red (stub) | `t001-red.out` |
| T002 red: 22 new checks fail vs stub, T001 green in same run | `t002-red.out` |
| T002 green: dm 73 ok, tools 239 ok | `t002-green-dm.out`, `t002-tools.out` |
| Fix round red: exactly the 8 new checks fail, 73 existing green | `t005-red.out` |
| Fix round green: dm 84 ok, tools 250 ok, shellcheck, pre-commit all Passed | `t005-green-dm.out`, `t005-tools.out` |
| Parent re-verification of fix round | `t005-verify-dm.out` (84 ok, 0 FAIL) |
| Pre-fix full suite (10 runs; 2 env-artifact failures fixed by venv pins, re-run) | `full-*.out`, `rerun-failed-pieces.sh` |
| **Final full CI-mirror suite on `032baed`: 12 captures, 1209 ok, 0 FAIL** | `full2-*.out`, `suite2.sh` |
| Manifest (append-only, sha256 + durations) | `manifest.json` |

## Residuals (carried, all flagged before the gate or by review)

1. **spec-4:** no dedicated test for a null or absent `fallback` (the gate
   accepted this; the fallback path is exercised indirectly). Accepted.
2. **spec-8:** manual brand-copy acceptance (real tokens fixture → DESIGN.md
   reads true against the company's identity) is human evidence for the PR;
   not automatable here.
3. **quality-4 test gap closed:** the fix round added the list-only refusal
   test with the gate's pinned wording, which the quality review had asked for.

## Human decisions outstanding

- Merge/push: never done by the loop. PR and merge are yours.
- spec-8 manual acceptance on a real company.

## Deviations from the frozen plan

- `AGENTS.md` was not in the plan's file list; the human approved the
  one-line map addition (spec-1) in Stage 5. Noted in the commit message.
- No other deviation. Stage 1–2 skipped (frozen plan, gate approved as-is).
