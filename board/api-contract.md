# Board API contract

The public API is served by the Worker at `/api/...`. The Worker proxies
to the board Container, which exposes the same routes without the `/api`
prefix (`/issues`, `/issues/:id`, `/issues/:id/<close|respond|dismiss>`) on its internal
port. The Container is not public; the frontend talks only to the Worker.

`bd` stays pinned at 1.4.2. Every response body from a successful route
is the JSON of the underlying `bd --json` command, passed through
unchanged. Field names in those bodies are `bd`'s own, not this
contract's; this contract fixes only the routes, the request fields
accepted, the status codes, and the sync and actor rules below.

## Authentication and the actor rule

- Read routes are public. They take no assertion and the Worker never
  checks one.
- Write routes require a Cloudflare Access assertion in the
  `Cf-Access-Jwt-Assertion` header. The Worker verifies its RS256
  signature against the team's JWKS
  (`https://<team>.cloudflareaccess.com/cdn-cgi/access/certs`), plus its
  `exp` and `aud` claims. A missing, malformed, expired, wrong-audience
  or bad-signature assertion returns `401` and the Container is never
  called.
- The Worker maps the verified identity's `email` claim to a public name
  from its `BOARD_ACTORS` setting (a JSON object mapping an email to a
  public name, for example `{"founder@example.test": "founder"}`) and
  forwards that public name to the Container as the `X-Beads-Actor`
  header, which the Container sets as `BEADS_ACTOR` for the `bd`
  invocation. That public name is the actor `bd` records with the change;
  the email itself is never sent to the Container, logged or returned.
  An identity with no entry in `BOARD_ACTORS` (or a missing or malformed
  setting) returns `401` and the Container is never called. The Container
  never invents an actor for a write the Worker forwarded; writes only
  reach it after verification.

## Sync rule

The Container pulls before every request (`bd dolt pull`) and pushes
after every write (`bd dolt push`). A write returns the `bd` JSON of the
change only after the push succeeds; a failed push returns `502`, not
the change. A failed pull returns `502` and the `bd` command does not run.

## Routes

### `GET /api/issues`

Public. Query parameters:

| Parameter | `bd` flag | Meaning |
| --- | --- | --- |
| `status` | `--status` | Stored status filter, for example `open` or `in_progress`. |
| `type` | `--type` | Issue type filter, for example `task` or `bug`. |
| `q` | `--title-contains` | Title substring search. `bd` 1.4.2 has no general free-text flag, so `q` searches titles only. |

Maps to `bd list --json` with those flags. When the request has no
`status` parameter the bridge also passes `--all`, so closed and pinned
issues and the done/frozen custom statuses are included; an explicit
`status` takes no `--all`. The Worker caches successful read responses
for `BOARD_CACHE_TTL` seconds (default 30, sent as
`Cache-Control: public, max-age=<ttl>`).

### `GET /api/issues/:id`

Public. Maps to `bd show --json :id`. Cached like the list route.

### `POST /api/issues`

Write. Creates an issue. Request body (JSON object):

| Field | Type | Required | `bd` flag |
| --- | --- | --- | --- |
| `title` | string | Yes, non-empty | `--title` |
| `description` | string | No | `--description` |
| `type` | string | No | `--type` |
| `priority` | number or string | No | `--priority` |
| `labels` | array of strings | No | `--labels` (comma-joined) |
| `assignee` | string | No | `--assignee` |
| `notes` | string | No | `--notes` |

Maps to `bd create --json`. Returns `201` with the `bd create --json`
body, only after the push succeeds.

### `PATCH /api/issues/:id`

Write. Updates an issue. At least one of the following fields is
required:

| Field | Type | `bd` flag | Meaning |
| --- | --- | --- | --- |
| `status` | string | `--status` | New stored status. |
| `labels` | array of strings | `--set-labels` (comma-joined) | Replaces all existing labels. |
| `assignee` | string | `--assignee` | New assignee. |

Maps to `bd update --json :id`. Returns `200` with the `bd update`
body, only after the push succeeds.

### `POST /api/issues/:id/close`

Write. Closes an issue. Optional request body (JSON object):

| Field | Type | `bd` flag |
| --- | --- | --- |
| `reason` | string | `--reason` |

An empty body is allowed. Maps to `bd close --json :id`. Returns `200`
with the `bd close --json` body, only after the push succeeds.

### `POST /api/issues/:id/respond`

Write. Answers a human-flagged issue. Request body (JSON object):

| Field | Type | Required | `bd` flag |
| --- | --- | --- | --- |
| `response` | string | Yes, non-empty | `--response` |

Maps to `bd human respond --json :id`. Returns `200` with the
`bd human respond --json` body, only after the push succeeds. A missing
or blank `response` returns `422` without running `bd`.

### `POST /api/issues/:id/dismiss`

Write. Dismisses a human-flagged issue. The request body is optional;
an empty body is allowed. Maps to `bd human dismiss --json :id`.
Returns `200` with the `bd human dismiss --json` body, only after the
push succeeds.

## Errors

All errors are JSON: `{"error": "<message>"}`.

| Status | Meaning |
| --- | --- |
| `401` | Missing, expired, wrong-audience or otherwise invalid Access assertion on a write route. The Container is never called. |
| `422` | A `bd` refusal (for example an invalid status, or a missing required field such as a create `title`), or a malformed request body. |
| `502` | A `bd` failure, a failed `dolt pull` or `dolt push`, non-JSON output from `bd`, or the Container being unreachable. |
| `404` | Unknown path. |
| `405` | Known path with the wrong method. |

## Container environment

The Container runs with `HOME=/tmp`, `BEADS_DIR=/data/.beads`,
`BD_NON_INTERACTIVE=1`, and the DoltHub credential seeded into
`~/.dolt/creds` from the `DOLT_CRED_JWK` secret at start (the disk
is fresh on every start, so no mount or volume is needed).
`BOARD_REMOTE` names the Dolt remote for the cold start: when
`BEADS_DIR` is uninitialized the bridge runs
`bd init --remote <BOARD_REMOTE>` and `bd metrics off` once, before
listening. It never runs a plain `bd init` and then pulls.
