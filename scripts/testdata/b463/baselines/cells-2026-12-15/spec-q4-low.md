> build · qwen4-35b-a3b
✓ Spec review of b463 design-md diff General Agent
> build · qwen4-35b-a3b
Dispatched the spec-review subagent (session ses_d88b4c8dcffe5gzih0btgHo8Dm) with the full system prompt and task packet. Waiting for its report; I'll print it verbatim when it arrives.
waiting for 1 background job
> build · qwen4-35b-a3b
# Spec review — B-463 `brand.sh design-md DIR` (asgard `89f0201`, base `a1cbadfb`)

Reviewed read-only against the packet (`/tmp/opencode/qwen-loop-runs/20261215-0118-b463-design-md/packet.md`), the frozen plan + gate block and plan review in the same folder. Diff under review re-verified byte-identical to `/tmp/opencode/b463/diff-rerun-prefix.patch`; checkout clean. The implementer's captures in `/tmp/opencode/b463/*.out` are from an older test version (they name checks that no longer exist), so I re-ran every decisive check myself; captures below are mine.

## Findings

- **spec-1 — major — `scripts/brand/designmd.py:170`** — The `## Layout` body is written empty (only the `### Named Rules` heading), but the gate decision binds "Layout holds spacing steps only" (plan.md gate block and L51; packet.md:74; plan.md:29 "`## Layout` (the spacing steps only)"). The generated document lists no spacing steps under Layout at all (verified on a generated doc: `## Layout\n\n### Named Rules`). Fix: write the spacing steps under `## Layout` (one per line) before the empty `### Named Rules`.

- **spec-2 — major — `scripts/brand/designmd.py:163`** — `spacing` is written as a one-line flow list (`  [8, 12, 16, 24, 32, 48, 64]`), while packet.md:71 and plan.md:28 both specify the `space` list "one value per line". Fix: emit one `- <value>` line per entry, keeping the same finite-number validation.

- **spec-3 — major — `scripts/tests/brand.test.sh:586-753` (dm block)** — Four refusal classes the frozen plan names as named tests and the packet lists (missing scale step, missing radius, missing elevation level, null/invalid spacing — packet.md:67,70,71,72-73; plan.md:37) have no test that would fail without the code: with the finding lines at `designmd.py:100,137,140,150,161,176,178` replaced by `pass` in a /tmp copy, the whole dm shard still passes (exit 0, 53 ok, 0 FAIL — `/tmp/opencode/b463-spec/neuter-dm.out`). The packet-listed invalid/non-object tokens.json refusal (packet.md:75) is likewise untested. The paths themselves work (probed each directly: named line, exit 2, nothing written). Fix: add dm cases dropping `radius.sm`, `elevation.card`, `scale.sizes.body`, a non-number `space` entry and a malformed tokens.json, each asserting the named finding, code 2, no file.

- **spec-4 — major — `scripts/tests/brand.test.sh:612-614`** — The success path asserts only shape (`^name:`, the `^description:` prefix, group keys, heading order, Named Rules count), never written values against fixtures, contrary to the gate block ("tests assert written values against the fixtures, not only shape", plan.md:1) and plan.md:34 (`colors.light.accent` equals the `fx palette` accent; each role's size equals its template scale step; "set heading's chosen weight to 700 while its shipped list starts at 400, and assert 700"; rounded/spacing equal the tokens). The tests set every role's `weight` to 400 (brand.test.sh:594-602) while `fx font` ships `weights: [400]` (brand_fixtures.py:146), so an implementation reading the shipped list instead of the chosen singular weight passes every check — the exact confusion the gate decision forbids. Fix: assert the fixture values in the written document (accent hex, heading `size: 25`, `weight: 700` against a shipped list starting at 400, rounded/spacing values) and the escaped description line in full.

- **spec-5 — major — `scripts/tests/brand.test.sh:735`** — The new comment gives the manual-run command with the operator's absolute local path (`BRAND_COPY=/home/brunogbv/.../scripts/brand_copy.py`), naming the operator in a tracked file — umbrella invariant 9 ("Docs, plans and fixtures never name an operator either: `scripts/check-repos.sh --check operator` fails when they do"). Verified: `git grep -lIiwF brunogbv` matches the tracked file at HEAD (0 matches at base — new in this diff), `check-repos.sh`'s `operator_names()` includes `$USER`, and its RECORDS exclude no asgard path. Fix: replace the path with a placeholder (`BRAND_COPY=<path-to-ouroboric>/scripts/brand_copy.py`).

- **spec-6 — minor — `scripts/brand/designmd.py:65`** — The no-prose refusal prints `README.md has no prose line under its title: design-md writes it as the description` (pinned at brand.test.sh:715), while packet.md:55 and the gate block both quote the refusal as `README.md: no description line under the title` — different wording, and not the `path: what is wrong` shape. The refusal class itself works (exit 2, nothing written). Fix: emit the quoted line.

- **spec-7 — minor — `scripts/brand/designmd.py:46`** — A missing README.md is refused (`README.md is missing: design-md reads the name from it`), a refusal class the packet's list does not include (packet.md:75-77) and no test covers (no dm case removes README.md). Judgement: within the packet's spirit — without a README there is no name and no description — so minor. Fix: add a dm case pinning it, or record it as accepted extra behaviour.

## Execution evidence (checks I ran; outputs captured)

- `SHARD=dm bash scripts/tests/brand.test.sh` in the checkout under review: exit 0, 53 ok, 0 FAIL (`/tmp/opencode/b463-spec/shard-dm-review.out`); end-to-end BRAND_COPY block skipped without `BRAND_COPY`.
- `BRAND_COPY=/home/brunogbv/brunogbv/ouroboric/ouroboric/scripts/brand_copy.py SHARD=dm bash scripts/tests/brand.test.sh`: exit 0, 57 ok — all four end-to-end checks pass (write, product copy, `--check` passes, hand edit fails `--check`), so the reader contract is proven for this HEAD (`/tmp/opencode/b463-spec/dm-brandcopy.out`). This is the manual PR evidence plan.md:44/plan review Req 6 asks for; the implementer's folder holds no capture of it for this test version.
- `bash scripts/tests/guide.test.sh`: exit 0, 0 FAIL; both naming checks ok — "every brand.sh command of the tools is named in the guide" (`/tmp/opencode/b463-spec/guide.out`), satisfying the kickstart-guide change.
- Neutralised-copy dm run (spec-3 proof) and direct probes of the scale/radius/elevation/spacing/JSON refusals and of a generated document (`weight: 700` written from the singular field; spacing as a flow list; Layout empty) as cited above.

No files in the checkout under review were changed (`git status --porcelain` empty); all scratch work is in `/tmp/opencode/b463-spec/`.
