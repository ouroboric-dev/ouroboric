# Board backend

The server side of the public tracker board (tracker item `ou-b7s.6`).
A Cloudflare Worker verifies Cloudflare Access assertions on write
routes and proxies to a Node Container bridge, which shells out to the
pinned `bd` 1.4.2, pulling before reads and writes and pushing after
writes. The frontend is built against
[`api-contract.md`](api-contract.md); do not rename routes or fields
there without updating the contract.

## Layout

| Path | What it is |
| --- | --- |
| `worker/src/index.ts` | Worker: `verifyAccessAssertion` against the team's JWKS, the read/write route split, short-TTL read caching. |
| `worker/test/access.test.ts` | `node:test` cases for assertion verification and the route split. |
| `container/src/server.mjs` | Container bridge: `/issues` routes mapping to `bd --json`, pull/push ordering, `BEADS_ACTOR` from the public name the Worker forwards. |
| `container/test/bridge.test.mjs` | `node:test` cases against a stub `bd` on `PATH` recording argv. |
| `container/Containerfile` | Builds the bridge onto the existing `bd` base image; copies only `server.mjs`. |
| `wrangler.toml.example` | Placeholder Worker configuration; copy to `wrangler.toml` and fill in real values. |

## Checks

Run from the umbrella root, with Node.js 22 or later:

```sh
node --test board/worker/test/access.test.ts board/container/test/bridge.test.mjs
```

Both suites use only the Node.js standard library. The Worker test
signs its own RS256 assertions with a generated test key; the bridge
test puts a stub `bd` on `PATH` and asserts command ordering, so neither
needs a real `bd`, a network, or credentials.

## Deploying (by hand)

Deployment is not part of this change. In outline:

1. Build the `bd` base image with `scripts/beads.sh setup` (it builds
   `localhost/ouroboric-beads-base:<recipe-id>` from the dashboard's
   pinned image recipe).
2. Build the board image with
   `podman build --build-arg BASE=localhost/ouroboric-beads-base:<recipe-id> -f board/container/Containerfile board/container`.
3. Build the frontend: `cd board/ui-react && npm ci && npm run build`.
   Copy `wrangler.toml.example` to `board/wrangler.toml`, set the real
   team domain, audience, container URL and `BOARD_ACTORS` (a JSON
   object mapping each writer's email to the public name recorded as
   the `bd` actor; identities without an entry are refused on writes).
   No credential value, account name or home path belongs in any
   committed file.
4. Run the Container on Fly.io (see `ou-9s6.10`): a writable `/data`
   volume and `BOARD_REMOTE` for its cold start; the Worker reaches
   it at `CONTAINER_URL`.
5. Deploy the Worker with wrangler from `board/`.

Reads are public and cached for `BOARD_CACHE_TTL` seconds (default 30).
Writes require a valid Access assertion; the Worker maps the verified
identity to a public name from `BOARD_ACTORS`, and that name becomes
`BEADS_ACTOR` for the `bd` change. The email itself is never forwarded.
