# B-463 Stage 6 report — `brand.sh design-md DIR`

Repo: /tmp/opencode/asgard-q4v3, branch `q4-v3-replay`, base `398d74d`, final HEAD `290e4dd`.
Tree clean. Nothing pushed, no PR opened (none requested in-session).

## Commits

| commit | what |
|---|---|
| `a4c38d9` | T001: `brand.sh design-md` dispatch (case mirrors adopt), pre-write refusals, guide sentence in Step 6h, 7 named dm checks |
| `a5f10a8` | T002: token validation + DESIGN.md writer (`scripts/brand/designmd.py`), 14 named checks; stub replaced |
| `7cdbc99` | Stage 5: quality-1..4 + spec-1..4 (spec-2 document-only); +125/−7 |
| `290e4dd` | Stage 5 follow-up: palette colour scalars escaped, chosen `weight` must be a number; +36/−1 |

Files touched across the range: `scripts/brand.sh`, `scripts/brand/designmd.py` (new, 222 lines),
`scripts/tests/brand.test.sh` (design-md block inside the tools region, `SHARD=dm` fast shard),
`docs/3-using/kickstart-guide.md` (one sentence in Step 6h). Nothing else.

## Reviews

- **Spec review** (`spec-review.md`, reviewer-spec ses_d85a7d416ffehpLBzihQPBp0h5, attempt 2): **PASS** —
  no blockers/majors; 4 minor test-pinning findings (spec-1..4), all inherited from the packet's
  named-test list. All four fixed in Stage 5 (spec-2 documented, behaviour unchanged per gate wording).
- **Quality review** (`quality-review.md`, reviewer-quality ses_d85a25cecffe7Qg94I6pXeDUna, attempt 2):
  **PASS** — no blockers; 2 majors (quality-1 hand-quoted front matter breaks on quotes/backslashes;
  quality-2 `space` type unchecked + render-after-truncate could leave a half-written DESIGN.md),
  1 minor (quality-3 missing type checks), 1 nit (quality-4 trailing newline). All four fixed in
  `7cdbc99`/`290e4dd` TDD-first, each pinned by a new dm check.
- Residuals after fixes: the fixer flagged two same-class holes (palette scalars still hand-quoted;
  `weight` not type-checked) — both closed in `290e4dd`. One residual **accepted, recorded**:
  `render_body` interpolates palette values raw into the markdown colours table, so a `|` inside a
  colour value would break the table's columns. Front matter (the machine-read contract) is safe;
  colour values are machine-generated hex; the body table is human prose.

## Test evidence (all captures in this run dir)

- **Full suite against final HEAD `290e4dd`** (test-venv on PATH, CI-faithful): 12 captures, every
  `exit=0`, `grep FAIL` over all of them finds nothing.
  - brand shards: tools (200 ok), fonts, proposals, choice, pages, playground — `suite-brand-*.log`
  - others: brand-checks (226 ok), company-checks, company-site, guide, new-company, readiness — `suite-*.log`
- **Fast cycle**: `SHARD=dm bash scripts/tests/brand.test.sh` — 34/34 ok (`t005b-dm.log`, exit=0).
- **Red-first** (invariant 2): `t001-red.log` (7 FAIL), `t001-guide-red.log`, `t002-red.log` (14 FAIL),
  `t005-red.log` (3 FAIL — quality-1/2/3), `t005b-red.log` (2 FAIL — palette quote, weight type).
- **Pre-commit** (`test-venv/bin/pre-commit run --files scripts/brand/designmd.py scripts/tests/brand.test.sh`,
  pinned 4.6.2): gitleaks, reuse, shellcheck **Passed**; markdownlint/actionlint/yamllint skipped (no
  matching files); **check-standards Failed** — environmental (see below), identical on a clean tree.

## Manual brand-copy acceptance (PR-evidence-only item, done here as evidence)

End-to-end on the final HEAD, in `scratch-brand/` + `scratch-product/` (this run dir):
1. `brand.sh design-md scratch-brand` on a filled-tokens company → exit 0, wrote
   `docs/7-branding/DESIGN.md` (142 lines; `t006-generated-DESIGN.md`).
2. ouroboric's `scripts/brand_copy.py --source scratch-brand scratch-product/DESIGN.md` → exit 0,
   brand block written into the product.
3. `brand_copy.py --check --source scratch-brand …` → exit 0 — the document design-md wrote parses
   and the copy is current. Evidence: `t006-brand-copy-acceptance.log`.
This acceptance is manual PR evidence only; it is not automated in this repo's tests (per plan).

## Environmental note

`check-standards` fails in this checkout with `cannot tell which repo . is: pass --repo OWNER/NAME`
because `origin` is a local path (`/tmp/opencode/asgard-bench38`); the hook derives the repo only
from `$GITHUB_REPOSITORY` or a GitHub-URL origin. It fails identically on a clean tree — recorded,
not a code issue. Local pre-commit is 4.7.0 with no `--repo` flag; the pinned 4.6.2 venv binary was
used for the runs above.

## Verdict

B-463 is complete: every gate-approved acceptance criterion implemented, tested (red-first), and
reviewed (spec PASS, quality PASS); all review findings fixed or explicitly accepted with record.
Ready for a human to merge.