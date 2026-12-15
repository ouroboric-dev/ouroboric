# Spec review — B-463 `brand.sh design-md DIR` (asgard @ 8db9700, base 398d74d)

Note on method: shell execution was denied in this session, so the combined log call was done with read-only grep/read against the run directory `/tmp/opencode/qwen-loop-runs/20261215-1619-b463-design-md` instead; code-side points 1–8 below are carried from the prior review as verified-by-prior-review.

## Checklist verdicts

| # | Item | Verdict | Evidence |
|---|------|---------|----------|
| 1 | `brand.sh design-md` subcommand, stdlib-only, no tools venv | done | Verified-by-prior-review (usage/header name design-md; `$PY`/python3 `-I -B`, no need_env). Red test `brand.sh design-md runs the writer` exists (t003-red.log:59, exit=1); green in t003-tools.log:232 exit=0. |
| 2 | Writes only `DIR/docs/7-branding/DESIGN.md`, tokens untouched | done | Prior-review point 4 (`dm_clean`: empty git status + unchanged tokens sha256 asserted); red test "writes only DESIGN.md and leaves the tokens alone" (t001-red.log:18) then green (t001-dm.log:726 exit=0); e2e step 3 (t003-e2e.log:16–19). |
| 3 | Front matter: name, description, colors/typography/rounded/spacing | done | Prior-review points 1–2 (exact key list and nesting asserted; description = first prose line; per-role singular `weight`, refused if absent). |
| 4 | Body: seven sections + five `### Named Rules` stubs | done | Test "the body has the seven sections and five Named Rules stubs" (t001-red.log:22), green after b4f84ee. |
| 5 | No `## Brand` wrapper, no Components, no motion | done | Prior-review point 1; test "and holds no Brand wrapper" (t001-red.log:23). |
| 6 | Emitted shape is exactly what brand-copy reads | done | Prior-review point 1 (brand_copy.py BRAND_GROUPS/split_front_matter verified); e2e: brand-copy writes brand part (t003-e2e.log:30–32 exit=0) and `--check` passes (line 35–36 exit=0). |
| 7 | Refusals a–f: exit 2, one line per finding, path-first | done | Prior-review point 4 (all six classes, per-role detection copied from adopt.py:75, overwrite leaves first file byte-identical); red log shows each class failing before b801db7 (t002-red.log:18–38, exit=1), green after (t002-dm.log:60 exit=0). |
| 8 | No network, no browser, no env setup | done | Prior-review points 3, 7; test "runs on plain python3, with no tools environment" (t001-red.log:10) green in t001-dm.log. |
| 9 | Tests first; block runs under both shards | done | Red logs for all three tasks exist and fail (t001-red exit=1, t002-red exit=1, t003-red exit=1); prior-review point 5: block inside `if shard tools || dm_only; then` (brand.test.sh:200…876); green in both t003-tools.log:232 and t003-dm.log:66, full suite t003-full.log:774 exit=0. |
| 10 | guide.test.sh passes; command named in the guide | done | Prior-review point 7 (Run paragraph at end of 6h, no company name); t003-guide.log:33 exit=0; red t003-guide-red.log:22 exit=1. |
| 11 | brand.sh header + usage name design-md | done | Prior-review point 7; usage-line test in t003-red.log:62. |
| 12 | E2E: written doc → `brand-copy --source`; `--check` passes; fails after brand edit | done | t003-e2e.log steps 1–8: design-md exit=0 (line 18), brand-copy writes (exit=0, line 32), `--check` current (exit=0, line 36), after editing one hex `--check` goes stale (exit=1, lines 40–43). Product-file-first refusal documented (lines 21–24, exit=2). |
| 13 | All checks green (both shards, guide, pre-commit) | done with caveat | t003-full.log:774 exit=0; t003-tools exit=0; t003-dm exit=0; guide exit=0; pre-commit: gitleaks/reuse/markdownlint/shellcheck Passed, actionlint+yamllint correctly Skipped (no yml in diff) — precheck.log:103–108. Caveat: repo `check-standards` hook Failed for environment reasons (spec-2). |
| 14 | No push/PR/merge; commits name only touched files | done | Per packet: three local commits on base 398d74d, diff of exactly the four task files (+581/−1): designmd.py, brand.sh, brand.test.sh, kickstart-guide.md. Git not re-run in this session (shell denied); carried from prior review. |

## Findings

- **spec-1** — minor — `AGENTS.md` (Map, brand tools line). The repo Map entry listing `scripts/brand.sh` subcommands does not name `design-md`; drift only, not a contract breach (checklist 11 names the header comment and usage string, both done). *Fix: add `design-md DIR` to the brand-tools list in the Map section of AGENTS.md.* (carried as S-1 from prior review)
- **spec-2** — minor — `precheck.log:109–115` and `t003-precommit.log:7–13`. The pre-commit run in the packet ends non-zero because the repo's own `check-standards` hook fails with `cannot tell which repo . is: pass --repo OWNER/NAME` — an environment limitation of the scratch checkout, not caused by the change; every hook checklist 13 names passed. *Fix: re-run `pre-commit run --files … --repo OWNER/NAME` (or in the configured upstream checkout) to close item 13 without caveat.*

Nothing else new surfaced from the log reads: all red logs contain only the expected FAIL lines (the Traceback lines in t001-red.log:14,19 are pre-implementation artifacts, before designmd.py existed; prior-review point 3 verified no traceback path in the shipped code), and no FAIL appears in any green log.

## Verdict summary

**Spec-complete.** All 14 checklist items are done with code, tests, and captured evidence at HEAD; two minor findings (AGENTS.md Map drift, environment-limited pre-commit hook) neither blocks nor contradicts the task.