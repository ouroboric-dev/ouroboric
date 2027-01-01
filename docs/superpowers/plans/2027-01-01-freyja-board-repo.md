# Freyja — board as a standalone product repo Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move the board into its own repository, `ouroboric-dev/freyja`, as a submodule at `products/freyja`, and put both of its deployments — by hand and automated — under a new epic.

**Architecture:** Fresh history. The founder creates `freyja` with `scripts/new-repo.sh`; the agent imports the 88 tracked files of `board/` as one commit on a branch, opens a `freyja` PR, then an umbrella PR adds the submodule at that merged commit and deletes `board/`. A new umbrella script publishes the `bd` base image to GHCR (the build recipe stays in `scripts/beads.sh`); the by-hand deploy (`ou-9s6.3`) runs from the submodule, then a GitHub Actions workflow in `freyja` repeats it on merge to `main` (`ou-9s6.8`).

**Tech Stack:** Git submodules, `git archive`, Cloudflare Workers/Containers (`wrangler`), Node test runner, React/Vite, Beads tracker (`scripts/beads.sh`), `podman` via `scripts/yggdrasil-scripts.sh` engine helpers.

**Spec:** `docs/superpowers/specs/2027-01-01-freyja-board-repo-design.md`

## Global Constraints

- Names are ASCII only in code, CLIs, packages and repos (`Freyja`, not `Freyja` with diacritics; there are none).
- Only the founder runs `scripts/new-repo.sh` (org admin `GH_TOKEN`); the pr-bot cannot create repos.
- Pushes go through `scripts/as-bot.sh` only; pull requests open through `scripts/pr-open.sh` only. Never merge, never approve, never `--admin`, never push to `main`.
- Work in a worktree on a branch; stage files by path; one pull request per change. Failing test first for every behaviour change.
- No secret value, account name or home path in any committed file. `wrangler.toml` (real values) is gitignored in `freyja`; only `wrangler.toml.example` is committed.
- The 30 second Worker read cache (`BOARD_CACHE_TTL`, default 30) is unchanged.
- Tracker ids go in every pull request title. Mark `review` when a pull request opens; close with `--reason` and the pull request link after the last merge.

## Review Focus

- A submodule pointer at an unmerged `freyja` commit would pin the umbrella to code that never landed. Task 4 checks out only the SHA of merged `freyja` `main`.
- A stale `build_vars` recipe id in `wrangler.toml.example` (`REPLACE-RECIPE-ID`) would make every deploy build from a non-existent base image. Task 7 generates `wrangler.toml` from the example and substitutes the recipe id resolved at deploy time, with a local dry-run check.
- Deleting `board/` breaks umbrella docs that link at `board/...` paths. Task 4 greps for remaining references and fixes the live ones; historical specs and `.impeccable/` records stay untouched.
- The agent has no GHCR credential, so a live base-image push cannot be agent-verified. Task 5 is agent-verified with `--dry-run` and stubbed tests; the live push is a founder-verified step.
- A `freyja` deploy workflow that deploys before tests pass, or that sets secrets after deploying, would ship broken code or a broken Worker. Task 7 orders tests → secrets → deploy and gates deploy on `push` to `main` only.

---

## File Structure

| File | Responsibility |
| --- | --- |
| `freyja/*` (new repo root) | The board itself, re-rooted from `board/`; no `board/` prefix anywhere. |
| `freyja/.gitignore` | `wrangler.toml`, `ui-react/dist`, `ui-react/node_modules`, `.wrangler/`. |
| `freyja/.github/workflows/deploy.yml` | Tests, then `wrangler deploy` on push to `main` (Task 7). |
| `.gitmodules` (umbrella) | `products/freyja` submodule entry. |
| `products/freyja` (umbrella) | Submodule gitlink at the merged `freyja` commit. |
| `board/` (umbrella) | Deleted in Task 4. |
| `docs/7-branding/story/naming-and-mythology.md` | `Freyja` glossary row with its reason (Task 4). |
| `docs/1-company/repos.md` | Tree gains `products/freyja` (Task 4). |
| `scripts/beads.sh` | New `base-image` subcommand printing the local and GHCR base-image refs (Task 5). |
| `scripts/publish-beads-base.sh` | Tags and pushes the intermediate base image to GHCR (Task 5). |
| `scripts/tests/beads-base.test.sh` | Stubbed tests for the two above (Task 5). |

## Task 1: File the new epic and reparent the deployment items

**Files:** none (tracker only, through `scripts/beads.sh`).

**Interfaces:**

- Produces: epic id `<EPIC>` (captured from the create output), move item id `<MOVE>`, base-image item id `<BASE>`. Tasks 2–7 use these ids.
- Consumes: `ou-9s6.3`, `ou-9s6.8` (existing, open, parent `ou-9s6`).

- [ ] **Step 1: Create the epic**

Run from any umbrella worktree:

```bash
scripts/beads.sh create "Deploy the board on Cloudflare" --type epic --body-file - <<'EOF'
## Why

The board is becoming a standalone product (freyja), and its
deployments live under one roof instead of the UI epic ou-9s6.
By-hand first, then automated, so the live board always matches
the deployed repo's main.

## Success Criteria

- [ ] freyja is a submodule at products/freyja and board/ is gone
      from the umbrella.
- [ ] The board is deployed by hand from products/freyja
      (ou-9s6.3) with guests reading and signed-in users writing.
- [ ] The bd base image is published to GHCR from a repeatable
      script (no local-only build).
- [ ] Merging to freyja's main deploys the board, tests first
      (ou-9s6.8).

## Related

- ou-9s6 (UI epic, parent of ou-9s6.3 and ou-9s6.8 before this
  reparenting)
EOF
```

Expected: an epic id is printed and synced. Title is 30 characters, under the 45 limit.

- [ ] **Step 2: Create the move child**

```bash
scripts/beads.sh create "Move the board into freyja" --type task \
  --parent <EPIC> \
  --deps blocks:ou-9s6.3,blocks:ou-9s6.8 \
  --body-file - <<'EOF'
## Why

The board is a standalone product. It gets its own repository,
ouroboric-dev/freyja, as a submodule at products/freyja.
Both deployments deploy from freyja, not from board/, so the
move blocks them.

## Design

Open to change. Fresh history: the founder creates the repo
with scripts/new-repo.sh; the agent imports board/'s tracked
files as one commit on a branch and opens a freyja PR; then an
umbrella PR adds products/freyja at the merged commit and
deletes board/. See
docs/superpowers/specs/2027-01-01-freyja-board-repo-design.md.

## Acceptance Criteria

- [ ] freyja exists as a public repo with base CI, licences and
      a hierarchy.yaml naming ouroboric-dev/ouroboric.
- [ ] All 88 tracked files of board/ are in freyja's main,
      re-rooted, with no board/ prefix in paths.
- [ ] node --test worker/test/access.test.ts
      container/test/bridge.test.mjs passes (45 tests) and
      ui-react's 252 tests and build pass in freyja.
- [ ] products/freyja is a submodule checked out at the merged
      freyja commit; board/ is deleted from the umbrella.
- [ ] Freyja is recorded in
      docs/7-branding/story/naming-and-mythology.md with its
      reason.

## Not part of this

- The by-hand deploy (ou-9s6.3) and the automation
  (ou-9s6.8); only their inputs land here.

## Related

- ou-9s6.3, ou-9s6.8
EOF
```

- [ ] **Step 3: Create the base-image child**

```bash
scripts/beads.sh create "Publish the bd base image to GHCR" --type task \
  --parent <EPIC> --deps blocks:ou-9s6.8 --body-file - <<'EOF'
## Why

The Container builds from the bd base image, which
scripts/beads.sh build_image builds locally and never pushes.
A standalone freyja and the merge automation need it in a
registry, named in wrangler.toml's build_vars.

## Design

Open to change. scripts/beads.sh gains a base-image subcommand
printing the local and GHCR refs, computed by the existing
recipe_id(). scripts/publish-beads-base.sh resolves those
refs, ensures the local image exists, tags the intermediate
base image (not the final ouroboric-beads image) and pushes
it. See the design doc's "The work, in order" step 5.

## Acceptance Criteria

- [ ] scripts/tests/beads-base.test.sh passes, written first.
- [ ] scripts/publish-beads-base.sh --dry-run prints the exact
      tag and push commands and runs no engine command.
- [ ] A live run pushes
      ghcr.io/ouroboric-dev/board-beads-base:bd1.4.2-<recipe-id>
      (founder-verified: GHCR credentials are not the agent's).
- [ ] No other image is pushed.

## Related

- ou-9s6.8, ou-9s6.3
EOF
```

- [ ] **Step 4: Reparent the deployment items and note the new home**

```bash
scripts/beads.sh update ou-9s6.3 --parent <EPIC>
scripts/beads.sh update ou-9s6.8 --parent <EPIC>
scripts/beads.sh update ou-9s6.3 --append-notes "Deploy from the products/freyja submodule checkout, not from board/ (the move blocks this item)."
scripts/beads.sh update ou-9s6.8 --append-notes "Deploy from freyja's own .github/workflows/, not from the umbrella; the move and the base-image publish block this item."
```

Expected: `ou-9s6.8` still shows `blocked-by: ou-9s6.3`; both show the new parent.

- [ ] **Step 5: Lint and check for cycles**

```bash
for id in <EPIC> <MOVE> <BASE> ou-9s6.3 ou-9s6.8; do scripts/beads.sh lint "$id"; done
scripts/beads.sh dep cycles
```

Expected: no template warnings, no dependency cycles.

## Task 2: Founder gate — create the `freyja` repository

**Files:** none (founder runs this; the agent verifies only).

**Interfaces:**

- Consumes: Task 1 ids.
- Produces: `ouroboric-dev/freyja` existing, protected, and reachable by the pr-bot. Task 3 is blocked until this gate passes.

- [ ] **Step 1 (founder): Create the repo**

```bash
GH_TOKEN=<short-lived org admin token> scripts/new-repo.sh --org ouroboric-dev \
  --parent ouroboric-dev/ouroboric freyja \
  "Freyja — the public tracker board: a React UI, a Cloudflare Worker and a bridge Container over the DoltHub tracker."
```

Expected: first commit (README, licences, base CI, `.ygg/guardrails/hierarchy.yaml`), pushed to `main`, protected by `setup-repo.sh`.

- [ ] **Step 2 (founder): Add `freyja` to the pr-bot**, exactly as the script's after-create message says.

- [ ] **Step 3 (agent): Verify the gate**

```bash
scripts/as-bot.sh freyja gh repo view ouroboric-dev/freyja --json nameWithOwner,defaultBranchRef 2>&1 | head -3
scripts/as-bot.sh freyja git ls-remote --heads origin main
```

Expected: repo view succeeds and `main` exists. If either fails, stop: do not start Task 3.

## Task 3: Import `board/` into `freyja` as one commit

**Files:**

- Create (in `freyja`): every tracked file of `board/` at the repo root (`api-contract.md`, `container/`, `DESIGN.md`, `PRODUCT.md`, `README.md`, `ui-react/`, `worker/`, `wrangler.toml.example`).
- Create: `freyja/.gitignore`.
- Modify: `freyja/README.md`, `freyja/PRODUCT.md`, `freyja/container/Containerfile` (prose only).

**Interfaces:**

- Consumes: Task 2 gate; umbrella `main` at the commit that merged `ou-9s6.11` (`d827329` or later — use `origin/main`).
- Produces: merged `freyja` `main` commit SHA `<FREYJA_SHA>` for Task 4.

- [ ] **Step 1: Claim the move item**

```bash
scripts/beads.sh update <MOVE> --claim
```

- [ ] **Step 2: Clone `freyja` and import the tracked files**

```bash
git clone https://github.com/ouroboric-dev/freyja.git /tmp/opencode/freyja-import
cd /tmp/opencode/freyja-import && git checkout -b freyja-import
git -C <umbrella-worktree> archive origin/main board | tar -x --strip-components=1
```

Expected: exactly the 88 files `git ls-files board` lists, at the repo root. No `node_modules`, no `ui-react/dist`, no `.wrangler` (they are untracked).

- [ ] **Step 3: Write the gitignore**

`freyja/.gitignore`:

```text
wrangler.toml
ui-react/dist
ui-react/node_modules
.wrangler/
```

- [ ] **Step 4: Re-root the prose**

In `freyja/README.md`: drop the `board/` prefix from every path (`node --test worker/test/access.test.ts container/test/bridge.test.mjs`, `cd ui-react && npm ci && npm run build`, `podman build ... -f container/Containerfile container`); rewrite the deploy outline steps 1–2 to name the published GHCR base image (Task 5) instead of a local `scripts/beads.sh setup` build. In `freyja/PRODUCT.md`: replace `board/...` path prefixes with repo-relative paths. In `freyja/container/Containerfile`: change the header comment from "`scripts/beads.sh setup` as `localhost/ouroboric-beads-base:<recipe-id>`" to "published to `ghcr.io/ouroboric-dev/board-beads-base:bd1.4.2-<recipe-id>` (see `scripts/publish-beads-base.sh` in the umbrella)". Do not change any code, route, or test.

- [ ] **Step 5: Verify in `freyja`**

```bash
node --test worker/test/access.test.ts container/test/bridge.test.mjs
cd ui-react && npm ci && npm run test && npm run build
```

Expected: 45/45 backend tests, 252 React tests, build succeeds.

- [ ] **Step 6: Commit, push, open the `freyja` PR**

```bash
git add -A
git commit -m "Import the board as freyja (<MOVE>)"
scripts/as-bot.sh freyja git push origin freyja-import
scripts/pr-open.sh freyja --base main --head freyja-import \
  --title "Import the board as freyja (<MOVE>)" --body-file <body>
```

Body: state the import is `git archive` of `board/` at `origin/main`, prose-only re-rooting, and the Task 5/4 follow-ups. Expected: PR URL printed; auto-merge armed on `main`.

- [ ] **Step 7: After the human merges, record the SHA**

```bash
scripts/as-bot.sh freyja git ls-remote origin refs/heads/main
```

Record the SHA as `<FREYJA_SHA>`. Mark `<MOVE>` `review` only after Task 4 opens.

## Task 4: Umbrella PR — submodule in, `board/` out, name recorded

**Files:**

- Create: `.gitmodules` entry, `products/freyja` gitlink.
- Delete: `board/**`.
- Modify: `docs/7-branding/story/naming-and-mythology.md`, `docs/1-company/repos.md`.

**Interfaces:**

- Consumes: `<FREYJA_SHA>` from Task 3.
- Produces: umbrella `main` with `products/freyja` and no `board/`.

- [ ] **Step 1: Add the submodule at the merged commit**

```bash
git submodule add https://github.com/ouroboric-dev/freyja.git products/freyja
git -C products/freyja checkout <FREYJA_SHA>
git add .gitmodules products/freyja
git submodule status
```

Expected: `products/freyja` at exactly `<FREYJA_SHA>`, not a newer commit.

- [ ] **Step 2: Delete `board/` and record the name**

```bash
git rm -r board
```

In `docs/7-branding/story/naming-and-mythology.md`, add a glossary row:

```text
| **Freyja** | the public tracker board: a React UI, a Worker and a bridge Container over the DoltHub tracker. Seiðr, seeing what is hidden — the board brings hidden work into the open | decided 2027-01-01; repo `freyja` |
```

In `docs/1-company/repos.md`, add `products/freyja` under `products/` in the tree, with the same one-line shape as the `asgard` entry.

- [ ] **Step 3: Verify no live references remain**

```bash
grep -rn 'board/' --include='*.md' --include='*.sh' --include='*.yaml' --include='*.yml' \
  . --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=products \
  | grep -v 'docs/superpowers/' | grep -v '.impeccable/'
```

Expected: no matches (historical specs under `docs/superpowers/` and `.impeccable/` records stay untouched).

- [ ] **Step 4: Commit, push, open the umbrella PR**

```bash
git add -A
git commit -m "Move the board into the freyja submodule (<MOVE>)"
scripts/as-bot.sh ouroboric git push origin <branch>
scripts/pr-open.sh ouroboric --base main --head <branch> \
  --title "Move the board into the freyja submodule (<MOVE>)" --body-file <body>
```

- [ ] **Step 5: After merge, close the move item**

```bash
scripts/beads.sh update <MOVE> --status review   # when the PR opens
scripts/beads.sh close <MOVE> --reason "Merged in <freyja PR URL> and <umbrella PR URL>"
```

## Task 5: Publish the `bd` base image to GHCR

**Files:**

- Modify: `scripts/beads.sh` (add `base-image` subcommand).
- Create: `scripts/publish-beads-base.sh`, `scripts/tests/beads-base.test.sh`.

**Interfaces:**

- Consumes: `recipe_id()` and the pins in `scripts/beads.sh` (single source).
- Produces: `ghcr.io/ouroboric-dev/board-beads-base:bd1.4.2-<recipe-id>` (pushed by the founder-verified live run) and the `base-image` command for Task 7.

- [ ] **Step 1: Write the failing test**

`scripts/tests/beads-base.test.sh`, following `scripts/tests/mirror-images.test.sh` (fake `pm` and engine on `PATH` logging each call, `check()` helper, `fail` counter, exit 1 on any failure). Pin:

- `scripts/beads.sh base-image` prints exactly two lines, `localhost/ouroboric-beads-base:<12-hex>` and `ghcr.io/ouroboric-dev/board-beads-base:bd1.4.2-<same 12-hex>`.
- `scripts/publish-beads-base.sh --dry-run` prints a `tag` and a `push` line for the GHCR ref only and calls no engine command.
- `scripts/publish-beads-base.sh --no-build` refuses (exit 2, no push) when the local image is absent.

- [ ] **Step 2: Run it to verify it fails**

Run: `bash scripts/tests/beads-base.test.sh`
Expected: FAIL — `base-image` is an unknown subcommand and `publish-beads-base.sh` does not exist.

- [ ] **Step 3: Add the `base-image` subcommand to `scripts/beads.sh`**

In the dispatch `case`, add a `base-image` branch that prints:

```text
localhost/$NAME-base:$RECIPE_ID
ghcr.io/ouroboric-dev/board-beads-base:bd$BD_VERSION-$RECIPE_ID
```

using the existing `RECIPE_ID`, `BD_VERSION` and `NAME` variables. No other behaviour changes.

- [ ] **Step 4: Implement `scripts/publish-beads-base.sh`**

Header comment naming the script's job (mirroring `scripts/mirror-images.sh`'s header style). Behaviour: resolve the two refs by calling `scripts/beads.sh base-image`; check the local image exists through the engine helper (the same `YGG_ENGINE_SH` mechanism `beads.sh` uses, never `CONTAINER_HOST` by hand); if absent and `--no-build` is not given, run `scripts/beads.sh setup` first; if absent and `--no-build` is given, exit 2. Then tag local → GHCR ref and push the GHCR ref only. `--dry-run` prints the tag and push commands and runs no engine command. Credentials: `GHCR_USER`/`GHCR_TOKEN` from the environment when set (the `mirror-images.sh` convention), never printed.

- [ ] **Step 5: Run the tests**

Run: `bash scripts/tests/beads-base.test.sh`
Expected: all `ok`, exit 0.

- [ ] **Step 6: Commit and open the umbrella PR**

```bash
git add scripts/beads.sh scripts/publish-beads-base.sh scripts/tests/beads-base.test.sh
git commit -m "Publish the bd base image to GHCR (<BASE>)"
scripts/as-bot.sh ouroboric git push origin <branch>
scripts/pr-open.sh ouroboric --base main --head <branch> \
  --title "Publish the bd base image to GHCR (<BASE>)" --body-file <body>
```

- [ ] **Step 7 (founder-verified): Live push**

After merge, run `scripts/publish-beads-base.sh` with GHCR credentials in the environment, then `scripts/beads.sh base-image` to confirm the tag, and set the `FREYJA_BASE_IMAGE` Actions variable in `freyja` to the GHCR ref (Task 7 consumes it). Mark `<BASE>` `review` when the PR opens; close it with `--reason` after the live push is confirmed.

## Task 6: Founder gate — by-hand deploy (`ou-9s6.3`)

**Files:** none (founder hand work, from the `products/freyja` checkout).

**Interfaces:**

- Consumes: Tasks 3–5 merged.
- Produces: a live board at the custom domain; Task 7 is blocked until this item closes.

- [ ] **Step 1 (founder):** Run the `ou-9s6.3` hand steps from `products/freyja` (Access app with GitHub sign-in, domain, `wrangler secret put BOARD_REMOTE` and `DOLT_CRED_JWK`, `wrangler deploy`), using `freyja`'s README deploy outline.

- [ ] **Step 2 (founder):** Verify a guest reads and a signed-in user writes; record the steps in `ou-9s6.3`'s notes, without secrets, and close it with `--reason` and the deploy evidence.

## Task 7: Automation — deploy `freyja` on merge to `main` (`ou-9s6.8`)

**Files:**

- Create: `freyja/.github/workflows/deploy.yml`, `freyja/.gitignore` entries if Task 3 missed any.
- Modify: `freyja/wrangler.toml.example` only if the generation step needs a placeholder fix (expected: none).

**Interfaces:**

- Consumes: Task 6 closed; Task 5's published base image and `scripts/beads.sh base-image` recipe-id resolution.
- Produces: every merge to `freyja`'s `main` deploys the board, tests first.

- [ ] **Step 1: Claim `ou-9s6.8`**

```bash
scripts/beads.sh update ou-9s6.8 --claim
```

- [ ] **Step 2: Write the workflow**

`freyja/.github/workflows/deploy.yml`, `on: push` to `main` only (no pull-request deploys). Job order, pinned:

1. Checkout, Node setup.
2. `npm ci && npm run test && npm run build` in `ui-react/`.
3. `node --test worker/test/access.test.ts container/test/bridge.test.mjs`.
4. Generate `wrangler.toml` from `wrangler.toml.example`, substituting `TEAM_DOMAIN`, `AUDIENCE` and `BOARD_ACTORS` from Actions variables, and the `build_vars` `BASE` from the Actions variable `FREYJA_BASE_IMAGE` (the full `ghcr.io/ouroboric-dev/board-beads-base:bd1.4.2-<recipe-id>` ref). Never commit a real recipe id; the founder sets the variable after each base-image publish (Task 5, Step 7).
5. Set secrets idempotently: `printf '%s' "$BOARD_REMOTE" | wrangler secret put BOARD_REMOTE` and the same for `DOLT_CRED_JWK`, from Actions secrets only.
6. `wrangler deploy`. On failure the previous deployment keeps serving (no rollback step; `wrangler deploy` is atomic per deployment).

- [ ] **Step 3: Verify locally before pushing**

```bash
npx --yes actionlint .github/workflows/deploy.yml
# Generate wrangler.toml the way the workflow does (stand-in BASE=node:22-slim),
# then: npx -y wrangler deploy --dry-run   (with the local docker shim if podman rejects --provenance)
```

Expected: actionlint clean; dry-run exit 0 with the `BoardBridge` binding recognised.

- [ ] **Step 4: Commit, push, open the `freyja` PR**

```bash
git add .github/workflows/deploy.yml
git commit -m "Deploy freyja on merge to main (ou-9s6.8)"
scripts/as-bot.sh freyja git push origin <branch>
scripts/pr-open.sh freyja --base main --head <branch> \
  --title "Deploy freyja on merge to main (ou-9s6.8)" --body-file <body>
```

- [ ] **Step 5: After merge, verify the first automated deploy**

Trigger a no-op merge (or a trivial docs change), confirm the workflow runs tests then deploys, and that the live board serves the new build. Mark `ou-9s6.8` `review` when the PR opens; close it with `--reason` and the workflow run link after the first automated deploy succeeds.
