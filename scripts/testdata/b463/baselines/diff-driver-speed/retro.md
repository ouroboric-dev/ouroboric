# Retro — run 20261216-0104-drive (`brand.sh design-md`, replay-diff mode)

**Run shape.** The run was otherwise clean: every stage took `attempts=1`, all three stage-4 majors closed in one fix round, both closures verified, no retries anywhere. Time went to the harness, not the models: the two precheck stages (551s + 541s = **1092s, 55% of the 1976s total**) outweighed all agent stages combined (884s), with `5-fix-round1` (599s) the largest agent stage. Five candidates, all environment-side.

## Environment fixes

**1. Packet says zero open majors; closure filed one.** — *Information access*
Evidence: `retro-input.md:38-40` ("Open blocker/major residuals: none") vs `closure-quality-r1.md:13-16`, which files **quality-6 (major)** — `math.isfinite()` raises `OverflowError` on a huge int in `designmd.py:57`, traceback instead of a named refusal — with no stage after it and nothing pushed. The residuals line evidently ignores findings filed at closure.
Change: derive the packet's "Open blocker/major residuals" from every reviewer output including closure verdicts, or add a "new findings at closure" line.
Effect: the human and any next loop see the true state; prevents treating this run as defect-free when a known major sits in the new code.

**2. Each precheck runs `brand.test.sh` twice; the second run contains the first.** — *Tool economy / automated checks*
Evidence: `fix1-precheck.log:2-4` runs `SHARD=dm` (81-line log, ~79 checks) then the full suite (789-line log); the full log includes the dm checks (`fix1-precheck-tools.log:177`), so on a passing run the fast pass adds zero information — and it ran twice (both prechecks). Secondary: `fix-round1-green2.log` is the build agent's own identical `SHARD=dm` run at the same HEAD `1706b81` the fast precheck then re-ran. Prechecks are 55% of the run; per-check timing is not recorded anywhere in the packet, so the shard's share is unmeasured.
Change: skip the standalone fast run when the full suite is scheduled (its log carries the same checks), or record per-check timings first to size the saving. If fast-bail-on-failure is the design intent, the packet should say so — on these two passing prechecks the fast pass bought nothing.
Effect: removes one duplicate suite invocation per precheck; saving unquantified until timing is captured (the parent would need per-check timestamps added to the precheck log to measure it).

**3. `env-facts.md` and the fix prompt hand over a pre-commit workaround that does not work.** — *Navigation / information access*
Evidence: `env-facts.md:1` and `fix-round1-prompt.txt:3` both say verify with `pre-commit run --files <changed-files> --repo unknown-local`; `fix1-report.md:26` reports the literal is rejected ("not OWNER/NAME or a GitHub URL") and the agent re-derived `check-standards --root ouroboric-dev/ouroboric --repo local/asgard-speed .` → ok (`precheck-check-standards.log`).
Change: fix the one-liner in `env-facts.md` (and the prompt template that copies it) to the invocation that actually passed.
Effect: saves a failed hook run plus re-derivation in every fix round touching pre-commit-managed files.

**4. AGENTS.md Map staleness is reviewer-caught; the repo already has the check pattern for the guide.** — *Coding standards*
Evidence: quality-5 (`quality-review.md:21-22`) — the diff added `design-md DIR` and `designmd.py` but the Map named neither; grep of `scripts/tests/` shows no test syncs AGENTS.md (only `new-company.test.sh:23` mentions it), while `guide.test.sh` already asserts both directions for the guide (`fix1-precheck-guide.log:21-22`).
Change: extend `guide.test.sh` (or a small sibling) to assert every `brand.sh` dispatch case and every `scripts/brand/*.py` appears in the AGENTS.md Map, and vice versa.
Effect: catches this class of stale navigation deterministically instead of spending a reviewer finding on it.

**5. Criteria carry a PR-bound manual-acceptance item this loop can never discharge.** — *Global instructions / information access*
Evidence: `criteria.txt:9` ("Manual acceptance (evidence in the PR, not a test)"); this loop pushes nothing (`fix1-report.md:27`), so spec-3 was filed as a finding (`spec-review.md:19`), the build agent wrote an ad-hoc `spec3-acceptance.sh` + log inside its 599s round to satisfy it, and closure still carries a merge-time note (`closure-spec-r1.md:5`).
Change: when criteria are generated for a no-PR run mode, mark PR-evidence items out-of-scope or convert them to a test.
Effect: removes the wasted acceptance work and a permanently unclosable finding from future replay runs.

## Model limits (named, no proposals)

- The build stage wrote refusal classes the packet's criteria never asked for (spec-1, major), costing a spec-review finding and a walk-back in the fix round — scope discipline on `qwen-local`, not an environment fault.

**Note for the parent:** no check here was re-run by me. Candidate 2's saving is unmeasured because the precheck logs carry no timings; if the human wants the number, have the harness record per-check durations in `precheck*.log`.