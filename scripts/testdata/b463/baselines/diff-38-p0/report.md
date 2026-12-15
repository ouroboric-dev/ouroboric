# B-463: `brand.sh design-md DIR` — loop report

Goal: add `brand.sh design-md DIR` to Asgard — a stdlib-only command that writes a
company's `docs/7-branding/DESIGN.md` exactly once (shape-C front matter plus the seven
`##` sections with five empty `### Named Rules` that ouroboric's `brand-copy` reads),
refusing loudly (exit 2, `path: what is wrong`) instead of writing a dishonest document.
Implemented from the frozen baseline plan `plan-p0` (replay mode; Stages 1–2 skipped;
Gate 1 approved with no amendments).

## Outcome

**Done, local only.** Four commits on branch `impl38-from-p0` on base `398d74d`
(the loop-start HEAD, itself `b70fa8c` + one environment commit):

| commit | what |
| --- | --- |
| `e257592` (T001) | `brand.sh` case + usage, `designmd.py` stub (valid tokens → the not-written-yet refusal), `brand.test.sh` design-md block, `kickstart-guide.md` sentence |
| `8258377` (T002) | the real writer in `designmd.py` (replaces the stub) + the full test block |
| `f479d12` (fix round 1) | spec-1..spec-4: the prose `description`, the second-run refusal, the eight-gap collection, the no-tools-environment check name |
| `3a6ee74` (fix round 2) | quality-1..quality-6: value-type validation, `json.dumps` quoting, the README edges, the written-once order, the distinct dm18 assertion + `:g` pin, the AGENTS.md map |

`git diff 398d74d..HEAD --stat`:

```
 AGENTS.md                       |   4 +-
 docs/3-using/kickstart-guide.md |   2 +
 scripts/brand.sh                |   8 +-
 scripts/brand/designmd.py       | 254 ++++++++++++++++++++++++++++
 scripts/tests/brand.test.sh     | 355 ++++++++++++++++++++++++++++++++++++++++
 5 files changed, 620 insertions(+), 3 deletions(-)
```

No PR, no merge, no push (loop rule 3).

## Checks (parent-verified at final commit `3a6ee74`; captures in this dir)

| check | result | capture |
| --- | --- | --- |
| `SHARD=dm bash scripts/tests/brand.test.sh` | exit 0 — 120 ok, 0 FAIL, 7.7 s wall (under the ~9 s budget) | `verify-dm-r2.log` |
| `SHARD=tools bash scripts/tests/brand.test.sh` | exit 0 — 286 ok, 0 FAIL | `verify-tools-r2.log` |
| `bash scripts/tests/guide.test.sh` | exit 0 | `verify-guide-r2.log` |
| `shellcheck scripts/brand.sh` | exit 0, no output | `verify-shellcheck-r2.log` |

The subagents' own captures (`dm-red.txt`, `dm-red2.txt`, `dm-green.txt`,
`tools-final.txt`, `guide-final.txt`, `shellcheck-final.txt`) are under `/tmp/opencode` —
the red runs prove the new tests failed before the fixes, as the loop requires.

Pre-existing, not caused by this change: the `check-standards` pre-commit hook fails in
this bench checkout for every file (`cannot tell which repo . is` — origin is a local
path); it fails identically on untouched files.

## Review findings — disposition

Spec review (PASS on closure, `spec-review-r1.md`):

| finding | severity | fixed | closed by |
| --- | --- | --- | --- |
| spec-1 (description must be first prose line under title, exit 2 refusal) | major | `f479d12` | `spec-review-r1.md` |
| spec-2, spec-3, spec-4 | minor | `f479d12` | `spec-review-r1.md` |

Quality review (FAIL, `quality-review.md`) → fix round 2 → closure (PASS,
`quality-review-r2.md`):

| finding | severity | fixed | status at closure |
| --- | --- | --- | --- |
| quality-1 — `findings()` checked presence/null, never value types (traceback or verbatim garbage) | major | `3a6ee74` | CLOSED |
| quality-2 — `quoted()` hand-escaped only `\` and `"`; control chars made unparseable YAML | major | `3a6ee74` (`json.dumps`) | CLOSED |
| quality-3 — `readme()`: empty title, non-UTF-8 traceback, `---`/fence accepted as prose | minor | `3a6ee74` | CLOSED for the three code fixes; see residual R1 |
| quality-4 — `DESIGN.md exists` refusal sat between the README checks | minor | `3a6ee74` (reordered) | CLOSED |
| quality-5 — dm18 asserted `dmcode 0` twice (second vacuous); `num()` `:g` branch unpinned | minor | `3a6ee74` (distinct assertion + `25.0` → `25px` pin) | CLOSED |
| quality-6 — AGENTS.md step-6 map stale (`design-md` / `designmd.py` missing) | minor | `3a6ee74` | CLOSED |

## Residuals (reported, not fixed — two fix rounds are used)

- **R1 (quality-3, minor)** — the backtick-fence skip in the description picker
  (`designmd.py:61`, `not line.startswith("`")`) has no pinning test: no fixture carries
  a fenced line, so deleting that clause fails nothing. The `---` skip, the empty-title
  and the non-UTF-8 edges are pinned (dm24, dm19).
- **R2 (quality-7, minor, new at closure)** — `is_number()` calls `math.isfinite(value)`,
  which raises `OverflowError` on an int too large for a float (≥ ~309 digits; `json.load`
  yields such ints at full precision). A tokens.json carrying such an int in a size
  therefore tracebacks at exit 1 instead of producing a named refusal line. Verified
  locally: `python3 -c "import math; math.isfinite(10**400)"` → `OverflowError`.
  Nothing is written (validation precedes the write), and the input is absurd — the
  realistic fix is a `try/except OverflowError` (a huge int is finite) in `is_number`.

Both are single-line fixes with a one-line test each; suitable for a follow-up task or a
future pass over the file.

## What the tests pin (design-md block, 24 blocks)

Happy path (dm5) asserts the exact front matter — key order
`name, description, colors, typography, rounded, spacing`, the eleven colour keys per
mode, the five roles with the role's **chosen** `weight` (700, never an entry of the
shipped `weights` list), and the seven `##` headings with five `### Named Rules`;
dm16 pins the chosen-weight-over-weights-list gate; dm17 the per-role scale shape; dm18
runs under `env -i` with no tools and under a fake `python3` reporting 3.14; dm19 the
heading-only-description refusal; dm20 eight exact gap lines at once; dm21 the `:g`
float form; dm22 five hostile value types refused one line each, nothing written; dm23
a `"`/`\`/newline family written in JSON-escaped form; dm24 the three README edges;
dm4/dm5/dm13/dm14/dm15 the refusal classes (not a company, not JSON, no `languages`,
no `accepted`, written-once); `dmclean` (git porcelain) proves "writes nothing" on every
refusal path.

## Contract decisions honoured (frozen gate block, spec-1..spec-10)

`weight` = the role's chosen singular `weight`, never from the shipped `weights` list;
Layout = spacing steps only, no breakpoints; `description` = first non-empty prose line
under the README title, headings skipped, refusal `README.md: no description line under
the title` at exit 2; body without H1/`## Brand`/Components/motion; `elevation.card`/
`elevation.overlay` in backticks; refusals collected and all named at once, one line per
problem, DIR-relative paths.

## Run dir and next step

Run dir: `/tmp/opencode/qwen-loop-runs/20261215-0850-b463-design-md/` — `packet.txt`,
`frozen-plan.md`/`plan.md`, both review reports (+ closure), both fix prompts,
`diff.patch`/`diff-r1.patch`/`diff-r2.patch`, all `verify-*.log`, `manifest.json`
(10 entries, sha256 on outputs), `report.md`.

Next step (human): review the four commits on `impl38-from-p0` (e.g.
`git diff 398d74d..3a6ee74`) and merge when satisfied; open a PR from the bench origin
if desired — the loop will not push. Optional follow-up: a small task closing R1 + R2.
