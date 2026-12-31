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
4. Host the bridge on Fly.io (`board/fly.toml`, `ou-9s6.10`): one
   machine, a 1 GB volume at `/data`, `HOME=/data` so the DoltHub
   credential and the local database copy persist on the volume, and
   `BOARD_REMOTE` set as a secret. The DoltHub database already
   exists, so the cold start clones it with `bd init --remote`. Set
   the same `BRIDGE_SECRET` on the bridge (`fly secrets set`) and on
   the Worker (`wrangler secret put BRIDGE_SECRET`); the bridge
   refuses requests without it.
5. Deploy the Worker with wrangler from `board/`.

### Hosting the bridge first time (Fly.io, hand steps)

1. `fly launch --no-deploy` from `board/`, using `fly.toml`; set the
   region and the app name there first.
2. `fly volumes create board_data --region <region> --size 1`.
3. `fly secrets set BOARD_REMOTE=<dolthub url> BRIDGE_SECRET=<value>`.
4. `fly ssh console -a <app>` and run `dolt login` once; register the
   keypair it makes on the DoltHub database. The credential lands in
   `/data/.dolt` (because `HOME=/data`) and persists on the volume.
5. Push the bd base image to a registry (build it locally with
   `scripts/beads.sh setup`, then `podman push`), then
   `fly deploy --build-arg BASE=<registry image>`. The cold start
   runs `bd init --remote` against the existing database, then pulls
   before every request.

Reads are public and cached for `BOARD_CACHE_TTL` seconds (default 30).
Writes require a valid Access assertion; the Worker maps the verified
identity to a public name from `BOARD_ACTORS`, and that name becomes
`BEADS_ACTOR` for the `bd` change. The email itself is never forwarded.
