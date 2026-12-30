# Public Tracker Board — Backend Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the backend of the public tracker board: a remote-agnostic `bifrost-beads` adapter, `scripts/beads.sh` setup paths for DoltHub and R2, a server-side board API behind Cloudflare Access, and the migration of local machines to DoltHub.

**Architecture:** The adapter dispatches on the remote URL scheme with an explicit `auth` (`ssh-agent`, `creds`, `env`, `none`), keeping existing SSH entries working unchanged. A Worker verifies the Access JWT and proxies to a Node bridge in a Cloudflare Container that shells out to `bd --json`, pulling before reads and pushing after writes. The frontend is built in another session against the API contract defined in Task 3.

**Tech Stack:** Go (`bifrost-beads`, `go test`), Bash (`scripts/beads.sh`, `scripts/tests/beads.test.sh`), Node.js (Worker + Container bridge, `node:test`), `bd` 1.4.2 pinned, DoltHub, Cloudflare Workers and Containers.

**Spec:** `docs/superpowers/specs/2026-12-30-public-tracker-board-design.md` (merged in #323, amended in #324). Tracker items: `ou-b7s.4`, `ou-b7s.5`, `ou-b7s.6`, `ou-b7s.7`.

## Global Constraints

- `bd` stays pinned at 1.4.2 (`BD_VERSION` in `scripts/beads.sh`). No upgrade in this plan.
- Existing SSH `factory.yaml` entries (no `auth`, with `socket`) behave exactly as before.
- Credentials travel by environment variable name or by read-only path only. No credential value, account name, home path or operator name appears in any commit, fixture or tracker item.
- The `creds` mount is read-only and is never the agent socket: no SSH key or socket enters a non-SSH container.
- Failing test first, every task. Commit per task. Open each PR with `scripts/pr-open.sh` (auto-merge armed, human approval decides the merge). Never merge, never push to `main`, never work in the main checkout.
- The frontend, granular roles and Cloudflare deployment are out of this plan.

## Review Focus

- A legacy entry with no `auth` and a `socket` must still require the agent fingerprint check. Test: Task 1, `TestParseSettingsLegacySSH`.
- An `env` setting that looks like a value (contains `=` or a control character) must be refused, and the refusal must not print the value. Test: Task 1, `TestParseSettingsEnvRefusesValues`.
- A `creds` path inside the scope folder must be refused, like the socket is. Test: Task 1, `TestJudgePlacesCredsInsideScope`.
- A write request with an expired or wrong-audience Access assertion must return 401 and never spawn `bd`. Test: Task 3, `access.test`.
- A `bd` write that succeeds locally but whose push fails must surface as 502, not as success. Test: Task 3, `bridge.test`.

---

### Task 1: Remote dispatch in `bifrost-beads` (`ou-b7s.4`)

Work in the `bifrost` leaf repo (a worktree of `products/yggdrasil/integrations/bifrost`), not the umbrella. The umbrella pointer bump follows the merge and is not part of this task.

**Files:**

- Modify: `integrations/bifrost/trackers/beads/settings.go` — `settings` gains `auth string`, `creds string`, `env []string`; `settingNames` gains `auth`, `creds`, `env`; `parseSync` dispatches on `auth`.
- Modify: `integrations/bifrost/trackers/beads/container.go` — `containerArgs` mounts by `auth`; `podmanEnv` takes extra names.
- Modify: `integrations/bifrost/trackers/beads/bd.go` — `exec` passes the `env` names through to `podman`.
- Modify: `integrations/bifrost/trackers/beads/sync.go` — `ready()` checks the agent only for `auth == "ssh-agent"`.
- Modify: `integrations/bifrost/trackers/beads/script.go` — `ScriptInterface` 1 to 2.
- Modify: `integrations/bifrost/docs/architecture.md` — dispatch table.
- Test: `integrations/bifrost/trackers/beads/settings_test.go`, `container_test.go`, `sync_test.go`.

**Interfaces:**

- Consumes: none. This is the first task.
- Produces: `settings.auth` is `"ssh-agent"` (default when the setting is absent), `"creds"`, `"env"` or `"none"`. `settings.creds` is an absolute path to a `~/.dolt` folder, validated by `plainPath` and resolved in `judgePlaces`. `settings.envNames() []string` returns the parsed names of the comma-separated `env` setting, each matching `^[A-Z_][A-Z0-9_]*$`. `ScriptInterface` is 2.

- [ ] **Step 1: Write the failing tests**

In `settings_test.go`, add:

- `TestParseSettingsLegacySSH`: input with `run: container`, `remote`, `socket`, `fingerprint`, no `auth` parses with `auth == "ssh-agent"` and `socket` set.
- `TestParseSettingsCreds`: input with `auth: creds`, `creds` an absolute path, `remote` a `https://doltremoteapi.dolthub.com/…` URL parses; `socket` and `fingerprint` are refused.
- `TestParseSettingsEnvRefusesValues`: `env: AWS_ACCESS_KEY_ID=secret` is refused and the error does not contain `secret`.
- `TestParseSettingsEnvNames`: `env: AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY` yields `envNames() == ["AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"]`.
- `TestParseSettingsNoneHostOnly`: `auth: none` with `run: container` is refused; with `run: host` it parses.
- `TestJudgePlacesCredsInsideScope`: a `creds` path inside the resolved scope folder is refused.

In `container_test.go`, add:

- `TestContainerArgsCredsMount`: `syncing` shape with `auth: creds` contains `-v <creds>:/tmp/.dolt:ro,z` and no `SSH_AUTH_SOCK`.
- `TestContainerArgsEnvPassThrough`: `syncing` shape with `auth: env` contains `-e AWS_ACCESS_KEY_ID` and `-e AWS_SECRET_ACCESS_KEY` and no socket mount.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `go test ./trackers/beads/ -run 'TestParseSettings|TestJudgePlacesCreds|TestContainerArgs' -v`
Expected: FAIL — `auth`, `creds`, `env` are unknown settings.

- [ ] **Step 3: Implement `auth`, `creds` and `env` in `settings.go`**

Add the fields and names. In `parseSync`, after the existing `sync` gate: default `auth` to `"ssh-agent"` when absent; refuse any other value; require `socket` and `fingerprint` only for `ssh-agent`, `creds` only for `creds`, `env` only for `env`; refuse `auth: none` with `run: container`. Parse `env` into `envNames()`, refusing control characters and any name that is not `^[A-Z_][A-Z0-9_]*$`. In `judgePlaces`, resolve `creds` with `resolve` and refuse it when it lies inside the scope folder, mirroring the socket check.

- [ ] **Step 4: Implement the auth shapes in `container.go` and `bd.go`**

In `containerArgs`, for `sh == syncing`: `ssh-agent` keeps the socket mount; `creds` adds `-v <creds>:/tmp/.dolt:ro,z`; `env` adds `-e <name>` for each of `envNames()`; `none` adds nothing (unreachable for containers, refused in Step 3). Change `podmanEnv()` to `podmanEnv(extra []string)` and pass the `env` names through in `exec` (`bd.go`), so the named variables reach the container without the allowlist leaking other host environment.

- [ ] **Step 5: Gate the agent check in `sync.go`**

In `ready()`, call `agent()` only when `s.auth == "ssh-agent"`. Add `TestReadySkipsAgentForCreds` in `sync_test.go` using the existing fake engine: a `creds` entry reaches `fetch()` without calling `checkAgent`.

- [ ] **Step 6: Bump the interface and document the dispatch**

Set `ScriptInterface = 2` in `script.go` with its comment updated. Add the dispatch table (auth, mount, network, credential) to `docs/architecture.md`.

- [ ] **Step 7: Run the full suite**

Run: `go test ./... && go vet ./...`
Expected: PASS.

- [ ] **Step 8: Commit and open the PR**

Stage by path, commit with `ou-b7s.4` in the message, push with `scripts/as-bot.sh bifrost git push`, open with `scripts/pr-open.sh bifrost`, mark `ou-b7s.4` `review`.

### Task 2: DoltHub and R2 setup paths in `scripts/beads.sh` (`ou-b7s.5`)

Depends on Task 1 (interface 2). Work in the umbrella on a disposable PR worktree.

**Files:**

- Modify: `scripts/beads.sh` — `remote_kind()` from config key `remote_kind` (default `ssh`); branch in `setup()`; `status()` reports kind and auth.
- Modify: `scripts/tests/beads.test.sh` — failing tests for the new paths.
- Modify: `docs/2-engineering/task-tracker.md` — DoltHub and R2 setup, `factory.yaml` examples with `auth: creds` and `auth: env`.

**Interfaces:**

- Consumes: `ScriptInterface == 2` from Task 1.
- Produces: `NEED_INTERFACE=2`; `setup` for `remote_kind: dolthub` passes `--set auth=creds --set creds=<abs path> --set remote=<url>`; for `remote_kind: s3` passes `--set auth=env --set env=<comma-separated names> --set remote=<url>`; for `ssh` the existing flow, unchanged.

- [ ] **Step 1: Write the failing tests**

In `scripts/tests/beads.test.sh`, following its existing stub style, add:

- `dolthub setup makes no key and no agent`: with `remote_kind: dolthub`, `setup` output contains no `ssh-keygen` step and no `agent start`; the recorded `bifrost-beads --set` calls include `auth=creds`.
- `s3 setup passes env names only`: with `remote_kind: s3`, the recorded `--set` calls include `auth=env` and `env=AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY`, and no value is passed.
- `ssh setup unchanged`: with no `remote_kind`, the existing key/agent steps still appear.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `bash scripts/tests/beads.test.sh`
Expected: FAIL on the two new cases.

- [ ] **Step 3: Implement `remote_kind()` and the setup branches**

Add `remote_kind()` reading `TRACKER_REMOTE_KIND` then the config key `remote_kind`, defaulting to `ssh`. In `setup()`, branch before the key block: `dolthub` skips key, agent and GitHub steps, checks the `dolt` credential folder exists (else `left "run dolt login, then: $(self) setup"`), and writes the remote entry with the `--set` calls above; `s3` skips key, agent and GitHub steps and writes the `env` entry from the config key `remote_env`; `ssh` runs the existing body untouched. Set `NEED_INTERFACE=2`. In `status()`, print `remote: <kind> (<auth>)`.

- [ ] **Step 4: Document the paths**

In `docs/2-engineering/task-tracker.md`, add the DoltHub and R2 setup sections and `factory.yaml` examples naming `auth: creds` (with `creds` path) and `auth: env` (with `env` names). No operator names, home paths or credential values.

- [ ] **Step 5: Run the checks**

Run: `bash scripts/tests/beads.test.sh && shellcheck scripts/beads.sh`
Expected: PASS.

- [ ] **Step 6: Commit and open the PR**

Stage by path, commit with `ou-b7s.5` in the message, push with `scripts/as-bot.sh ouroboric git push`, open with `scripts/pr-open.sh ouroboric`, mark `ou-b7s.5` `review`.

### Task 3: Server-side board API (`ou-b7s.6`)

Depends on Task 1 (the `creds` container shape). Work in the umbrella. Placement decision (Proposed): a `board/` directory in the umbrella, not a new repo, so this plan stays executable without founder-only repo creation. The Worker and Container are separate services; the frontend session consumes `board/api-contract.md`.

**Files:**

- Create: `board/worker/src/index.ts` — routes, `verifyAccessAssertion` against the team's JWKS, proxy to the Container.
- Create: `board/worker/test/access.test.ts` — `node:test` cases for assertion verification and the route split.
- Create: `board/container/src/server.mjs` — Node bridge: `bd --json` via `child_process`, pull before reads and writes, push after writes, `BEADS_ACTOR` from the verified identity, `BD_NON_INTERACTIVE=1`, metrics off.
- Create: `board/container/test/bridge.test.mjs` — stub `bd` on `PATH` recording argv; assert ordering and 502-on-push-failure.
- Create: `board/container/Containerfile`, `board/wrangler.toml.example` (placeholders only), `board/api-contract.md`, `board/README.md`.

**Interfaces:**

- Consumes: the `creds` shape — Container runs with `HOME=/tmp`, `BEADS_DIR=/data/.beads`, `~/.dolt` mounted read-only at `/tmp/.dolt`; cold start uses `bd init --remote <url>`, never plain init then pull.
- Produces: the API contract in `board/api-contract.md`:
  - `GET /api/issues?status=&type=&q=` → `bd list --json` (pull first).
  - `GET /api/issues/:id` → `bd show --json :id` (pull first).
  - `POST /api/issues` → `bd create --json` (write).
  - `PATCH /api/issues/:id` → `bd update` with status, labels or assignee (write).
  - `POST /api/issues/:id/close` → `bd close` (write).
  - Errors: `401` for a missing, expired or wrong-audience assertion; `502` for a `bd` or push failure; `422` for a `bd` refusal. Writes return the `bd` JSON of the change, only after the push succeeds.

- [ ] **Step 1: Write the failing Worker tests**

In `access.test.ts`: a valid assertion (signed by a test JWKS fixture, correct audience and expiry) verifies; an expired assertion is rejected; a wrong-audience assertion is rejected; a write route without an assertion returns 401 and the Container fetch stub is never called; a read route without an assertion is forwarded.

- [ ] **Step 2: Run the Worker tests to verify they fail**

Run: `node --test board/worker/test/access.test.ts`
Expected: FAIL — no `index.ts` yet.

- [ ] **Step 3: Implement the Worker**

`verifyAccessAssertion(header, teamDomain, audience)` fetches the JWKS from `<team>.cloudflareaccess.com/cdn-cgi/access/certs`, verifies RS256 signature, `exp` and `aud`, and returns the identity claims or throws. Read routes forward without an assertion; write routes require it and pass the identity's email as the actor. Cache read responses at the Worker with a short TTL (default 30 seconds, `BOARD_CACHE_TTL`).

- [ ] **Step 4: Write the failing bridge tests**

In `bridge.test.mjs`, with a stub `bd` that appends argv to a log file: a read runs `dolt pull` before `list`; a write runs `dolt pull`, the write command, then `dolt push`; a write whose stubbed `dolt push` exits non-zero makes the bridge return 502 and does not report success.

- [ ] **Step 5: Run the bridge tests to verify they fail**

Run: `node --test board/container/test/bridge.test.mjs`
Expected: FAIL — no `server.mjs` yet.

- [ ] **Step 6: Implement the bridge and the Containerfile**

`server.mjs` exposes `GET /issues`, `GET /issues/:id`, `POST /issues`, `PATCH /issues/:id`, `POST /issues/:id/close` on the Container's internal port, each mapping to the `bd` command in the contract, with `BEADS_DIR=/data/.beads`, `BD_NON_INTERACTIVE=1` and `bd metrics off` on first run. The Containerfile builds from the existing `bd` image recipe and copies `server.mjs` only.

- [ ] **Step 7: Write the contract and run the checks**

Write `board/api-contract.md` with the routes, request and response shapes, error codes and the actor rule; `board/wrangler.toml.example` with placeholder values only. Run: `node --test board/worker/test/access.test.ts board/container/test/bridge.test.mjs`
Expected: PASS.

- [ ] **Step 8: Commit and open the PR**

Stage by path, commit with `ou-b7s.6` in the message, push with `scripts/as-bot.sh ouroboric git push`, open with `scripts/pr-open.sh ouroboric`, mark `ou-b7s.6` `review`. Deployment to Cloudflare is by-hand and is not part of this task.

### Task 4: Migrate local machines to DoltHub (`ou-b7s.7`)

Depends on Tasks 1 and 2. Hand steps are the founder's; the agent does the seed push and the verification, and stops at every hand step.

**Files:**

- Modify: `docs/2-engineering/task-tracker.md` — DoltHub as the canonical copy, GitHub reference recorded as retired (not deleted).

**Interfaces:**

- Consumes: `auth: creds` entries (Task 1) and the DoltHub setup path (Task 2).
- Produces: every machine and factory run syncing against the DoltHub database; no sync depends on the GitHub reference as canonical.

- [ ] **Step 1: Verify Tasks 1 and 2 are merged**

Run: `git log --oneline origin/main -5` and confirm both PRs are in `origin/main`. If either is missing, stop.

- [ ] **Step 2: Seed push (agent)**

From the current local database, push its full history to the DoltHub database with the new `creds` entry, then verify on a scratch copy that `bd init --remote` returns the same item count as the live database. Record the counts in the tracker item's notes; record no account name or credential.

- [ ] **Step 3: Hand step — founder, per machine**

On each machine: run `dolt login` and register the keypair; point `factory.yaml` at the DoltHub remote with `auth: creds`; run `scripts/beads.sh setup`; run `scripts/beads.sh sync`. Stop here until the founder reports each machine done.

- [ ] **Step 4: Verify (agent, per machine)**

On each reported machine: `scripts/beads.sh status` shows the DoltHub remote and `creds` auth; `ygg backlog list --config <factory.yaml>` returns items. Record pass or fail per machine in the tracker item.

- [ ] **Step 5: Retire the GitHub reference (docs PR)**

Only when every machine verifies: update `docs/2-engineering/task-tracker.md` to name DoltHub as canonical and the GitHub repository as a retained record. Commit, push with `scripts/as-bot.sh ouroboric git push`, open with `scripts/pr-open.sh ouroboric`, mark `ou-b7s.7` `review`, and close it with the PR link after the merge.
