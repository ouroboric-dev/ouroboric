# Stage 6 report — B-463 `brand.sh design-md DIR`

**Repo/branch:** /tmp/opencode/asgard-q4clean, `q4-clean` — not pushed, no PR, no merge (humans merge).
**Base:** 398d74d691e7b27b45cf2439e255472bf842eeea — **HEAD:** ba31949
**Commits:** b4f84ee (T001 writer) · b801db7 (T002 refusals) · 8db9700 (T003 dispatch/guide/e2e) · ba31949 (Stage 5 fix round + approved AGENTS.md deviation)

## What was delivered

- `brand.sh design-md DIR` writes the company's `docs/7-branding/DESIGN.md` once, from its
  `tokens.json` (stdlib-only python3 — no tools venv, no network, no browser; `python3 -I -B`).
  It writes only that file and edits no tokens.
- Refusals (exit 2, one `brand.sh design-md: <path>: <what is wrong>` line per finding, all
  findings printed, nothing written): non-canonical token shape (old per-role scale, missing or
  non-list `languages`/`accepted`); values the brand has not chosen (nulls among the eleven
  light/dark palette keys, nulls in `space`/`radius`/`elevation`, null breakpoints, missing or
  null role `family`/`fallback` or missing/null singular `weight` per role); radius keys that are
  not simple names (`[A-Za-z0-9_-]+`); README missing, without `# ` title, or with a title but no
  prose line; folders that are not companies; an existing DESIGN.md (writes once; edit by hand
  afterwards); a second argument (usage line).
- Front matter groups exactly what brand-copy reads: `name`, `description` (first non-empty prose
  line under the README title), `colors` (all eleven keys, light + dark), `typography` (five
  roles: family, fallback, scale step, resolved `size`, singular `weight`, leading), `rounded`,
  `spacing`. YAML block style; every hand-quoted scalar via `json.dumps`; every formatted number
  finite-validated (huge-int overflow = not a number).
- Body: Overview, Colors, Typography, Layout, Elevation & Depth (card + overlay), Shapes, Do's and
  Don'ts, with five empty `### Named Rules` stubs — one under each of the five design sections.
- Surface: `brand.sh` dispatch mirroring `adopt)` (usage string + header comment name the
  command); kickstart-guide step 6h names it; AGENTS.md Map lists `design-md DIR` and
  `designmd.py` (approved deviation, spec-1).

## Stage 6 checks at HEAD (ba31949; captures t006-*.log)

| command | result |
|---|---|
| `bash scripts/tests/brand.test.sh` (full, SHARD unset) | 780 ok, 0 FAIL, exit=0 |
| `SHARD=tools bash scripts/tests/brand.test.sh` | 238 ok, 0 FAIL, exit=0 |
| `SHARD=dm bash scripts/tests/brand.test.sh` | 72 ok, 0 FAIL, exit=0 |
| `bash scripts/tests/guide.test.sh` | 32 ok, 0 FAIL, exit=0 |
| pre-commit over the five changed files | gitleaks / reuse / markdownlint / shellcheck Passed; actionlint + yamllint skipped (no files); `check-standards` Failed environmentally (deviation 1) |

## End-to-end acceptance

Run at T003 (`t003-e2e.log`): brand-copy `--source` copies the written brand doc into a product
DESIGN.md (exit 0); `--check` passes (exit 0); after editing one hex in the brand doc `--check`
fails (exit 1). Sequence 0,0,0,2,0,0,1 — the 2 is brand-copy's product-file-first refusal, the 1
the stale check. Carried to HEAD by the Stage 5 byte-identity proof: old and new writers produce
byte-identical output on identical filled fixtures, so the brand-copy input at ba31949 is
unchanged from the e2e run at 8db9700.

## Reviews

- **Spec** (`spec-review.md`): spec-complete, 14/14 checklist items. Findings: spec-1 (minor,
  AGENTS.md Map drift — fixed in Stage 5 under the user's in-session GO) and spec-2 (minor,
  environmental `check-standards`).
- **Quality** (`quality-review.md`): approve-with-minors. quality-1 (null breakpoints reaching
  Layout prose as "None") and quality-2 (hostile radius keys producing invalid YAML) — both
  major — fixed in Stage 5 with tests; no blockers; refusal paths and overwrite guard verified.
- **Simplicity** (`sim-review.md`): approve-with-minors. SIM-1/3/4/7 folded; SIM-2 kept + tested
  (README front-matter toggle); SIM-5/6/8 deliberately skipped (cosmetic; contract-format churn;
  would delete a named checklist-7 test case).

## Deviations (full log: deviations.md)

1. **check-standards hook, environmental** — fails in every pre-commit run of this clone
   (`cannot tell which repo . is: pass --repo OWNER/NAME`; origin is a local path, no repo
   identity; the hook would clone the standards chain from github.com). All other hooks pass.
2. **Stage 3 manifest durations approximated** — recorded ends; the cumulative model broke at the
   Stage 4 entry (negative duration) and was corrected there by anchoring to precheck.log mtime.
3. **AGENTS.md scope extension, APPROVED in-session** — user GO on spec-1: the fix commit names
   three files (designmd.py, brand.test.sh, AGENTS.md) instead of two; the round's file list grew
   from four to five.

No unapproved deviations. Subagent retry pattern logged in `attempt-log.md` (spec review: attempt
1 exhausted its step budget → re-ask empty → fresh attempt delivered; quality review: re-ask
delivered; simplicity review: one pass).

## State

Tree clean at ba31949. Nothing pushed, no PR opened, nothing merged. Stage 7 retro: report-only.
