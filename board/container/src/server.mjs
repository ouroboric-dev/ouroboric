// Board Container bridge: a small Node HTTP server in front of `bd` 1.4.2.
//
// Every request pulls first (`bd dolt pull`), reads run one `bd --json`
// command, and writes run the `bd` command followed by `bd dolt push`.
// A write's bd JSON is returned only after the push succeeds; a failed
// push is a 502, never a success. bd refusals map to 422, other bd or
// sync failures to 502.
//
// The Worker passes the verified identity's public name as X-Beads-Actor,
// which becomes BEADS_ACTOR for the bd invocations. A write without that header
// is refused with 401 before any bd call; the bridge never invents an actor.
// BD_NON_INTERACTIVE=1 and
// BEADS_DIR are set on every invocation; a cold start runs
// `bd init --remote <BOARD_REMOTE>` (never a plain init then pull) and
// `bd metrics off` once, when BOARD_REMOTE is set.

import { execFile } from 'node:child_process';
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { createServer as createHttpServer } from 'node:http';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const REFUSAL_PATTERN =
  /invalid|refus|required|not found|does not exist|unknown flag|unknown status|must be|must not|empty|missing/i;

function runBd(args, env, actor) {
  const actorValue = actor ?? env.BEADS_ACTOR;
  const childEnv = {
    ...process.env,
    ...env,
    HOME: env.HOME ?? '/tmp',
    BEADS_DIR: env.BEADS_DIR ?? '/data/.beads',
    BD_NON_INTERACTIVE: '1',
  };
  // Never invent an actor: BEADS_ACTOR is set only from the header or the env.
  if (actorValue) {
    childEnv.BEADS_ACTOR = actorValue;
  }
  return new Promise((resolve) => {
    execFile(
      'bd',
      args,
      {
        env: childEnv,
        timeout: 120_000,
      },
      (error, stdout, stderr) => {
        resolve({
          code: error ? (typeof error.code === 'number' ? error.code : 1) : 0,
          stdout: String(stdout ?? ''),
          stderr: String(stderr ?? ''),
        });
      },
    );
  });
}

function classifyBdFailure(result) {
  if (result.code === 13 || REFUSAL_PATTERN.test(result.stderr)) {
    return 422;
  }
  return 502;
}

// Seed ~/.dolt/creds from a base64 JWK secret, when one is given and
// no credential file exists yet. A Cloudflare Container starts on a
// fresh disk, so the DoltHub credential cannot be a host mount; the
// Worker passes the secret as the container's DOLT_CRED_JWK env var.
// An existing file is never overwritten: a credential the operator
// generated inside a previous instance stays authoritative.
export function seedDoltCreds(env = process.env) {
  if (!env.DOLT_CRED_JWK) {
    return;
  }
  const credsDir = join(env.HOME ?? '/tmp', '.dolt', 'creds');
  const file = join(credsDir, env.DOLT_CRED_FILENAME ?? 'credential.jwk');
  if (existsSync(file)) {
    return;
  }
  mkdirSync(credsDir, { recursive: true });
  writeFileSync(file, Buffer.from(env.DOLT_CRED_JWK, 'base64').toString('utf8'));
}

export async function ensureInitialized(env = process.env) {
  if (!env.BOARD_REMOTE) {
    return;
  }
  const beadsDir = env.BEADS_DIR ?? '/data/.beads';
  if (existsSync(join(beadsDir, 'metadata.json'))) {
    return;
  }
  const init = await runBd(['init', '--remote', env.BOARD_REMOTE], env);
  if (init.code !== 0) {
    throw new Error(`bd init --remote failed (exit ${init.code})`);
  }
  const metrics = await runBd(['metrics', 'off'], env);
  if (metrics.code !== 0) {
    throw new Error(`bd metrics off failed (exit ${metrics.code})`);
  }
}

function sendJson(res, status, value) {
  const body = JSON.stringify(value);
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(body);
}

async function readBody(req) {
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString('utf8');
}

async function parseJsonBody(req) {
  const text = await readBody(req);
  if (!text) {
    return { body: {}, present: false };
  }
  try {
    const body = JSON.parse(text);
    if (body === null || typeof body !== 'object' || Array.isArray(body)) {
      return { error: 'request body must be a JSON object' };
    }
    return { body, present: true };
  } catch {
    return { error: 'request body is not valid JSON' };
  }
}

function isNonEmptyString(value) {
  return typeof value === 'string' && value.trim() !== '';
}

function isStringArray(value) {
  return Array.isArray(value) && value.every((item) => typeof item === 'string');
}

function parseIssueId(raw) {
  let id;
  try {
    id = decodeURIComponent(raw);
  } catch {
    return null;
  }
  if (!id || id === '.' || id === '..' || id.includes('/') || id.includes('\\')) {
    return null;
  }
  return id;
}

export function createBoardServer(options = {}) {
  const env = { ...(options.env ?? {}) };

  async function handleRequest(req, res) {
    const url = new URL(req.url ?? '/', 'http://board.internal');
    const pathname = url.pathname;
    const actor = req.headers['x-beads-actor'];
    const actorValue = Array.isArray(actor) ? actor[0] : actor;

    const pull = async () => {
      const result = await runBd(['dolt', 'pull'], env, actorValue);
      return result.code === 0 ? null : { status: 502, error: 'bd dolt pull failed' };
    };

    const runMain = async (args, successStatus) => {
      const result = await runBd(args, env, actorValue);
      if (result.code !== 0) {
        return { status: classifyBdFailure(result), error: 'bd command failed' };
      }
      try {
        return { status: successStatus, body: JSON.parse(result.stdout) };
      } catch {
        return { status: 502, error: 'bd returned non-JSON output' };
      }
    };

    const runWrite = async (args, successStatus) => {
      if (!actorValue || !String(actorValue).trim()) {
        return { status: 401, error: 'X-Beads-Actor header is required for a write' };
      }
      const pullFailure = await pull();
      if (pullFailure) {
        return pullFailure;
      }
      const main = await runMain(args, successStatus);
      if ('error' in main) {
        return main;
      }
      const push = await runBd(['dolt', 'push'], env, actorValue);
      if (push.code !== 0) {
        return { status: 502, error: 'bd dolt push failed' };
      }
      return main;
    };

    const respond = (outcome) => {
      if ('error' in outcome) {
        sendJson(res, outcome.status, { error: outcome.error });
      } else {
        sendJson(res, outcome.status, outcome.body);
      }
    };

    if (req.method === 'GET' && pathname === '/health') {
      // Readiness for the container runtime: the port only opens
      // after the cold-start init, so a 200 means bd is usable.
      sendJson(res, 200, { ok: true });
      return;
    }

    if (req.method === 'GET' && pathname === '/issues') {
      const failure = await pull();
      if (failure) {
        respond(failure);
        return;
      }
      const args = ['list', '--json'];
      const status = url.searchParams.get('status');
      // An unfiltered bd list excludes closed and pinned issues and the
      // done/frozen custom statuses; --all keeps them so the board's
      // Done and Pinned columns show real data. An explicit status
      // already bypasses those exclusions, so it takes no --all.
      if (!status) {
        args.push('--all');
      }
      if (status) {
        args.push('--status', status);
      }
      const type = url.searchParams.get('type');
      if (type) {
        args.push('--type', type);
      }
      const q = url.searchParams.get('q');
      if (q) {
        // bd 1.4.2 has no general free-text flag; q searches titles.
        args.push('--title-contains', q);
      }
      respond(await runMain(args, 200));
      return;
    }

    const showMatch = pathname.match(/^\/issues\/([^/]+)$/);
    if (req.method === 'GET' && showMatch) {
      const id = parseIssueId(showMatch[1]);
      if (!id) {
        sendJson(res, 422, { error: 'invalid issue id' });
        return;
      }
      const failure = await pull();
      if (failure) {
        respond(failure);
        return;
      }
      respond(await runMain(['show', '--json', id], 200));
      return;
    }

    if (req.method === 'POST' && pathname === '/issues') {
      const parsed = await parseJsonBody(req);
      if (parsed.error) {
        sendJson(res, 422, { error: parsed.error });
        return;
      }
      const body = parsed.body;
      if (!isNonEmptyString(body.title)) {
        sendJson(res, 422, { error: 'title is required' });
        return;
      }
      if (
        (body.description !== undefined && typeof body.description !== 'string') ||
        (body.type !== undefined && typeof body.type !== 'string') ||
        (body.priority !== undefined && typeof body.priority !== 'number' && typeof body.priority !== 'string') ||
        (body.labels !== undefined && !isStringArray(body.labels)) ||
        (body.assignee !== undefined && typeof body.assignee !== 'string') ||
        (body.notes !== undefined && typeof body.notes !== 'string')
      ) {
        sendJson(res, 422, { error: 'invalid create field' });
        return;
      }
      const args = ['create', '--json', '--title', body.title];
      if (body.description !== undefined) {
        args.push('--description', body.description);
      }
      if (body.type !== undefined) {
        args.push('--type', body.type);
      }
      if (body.priority !== undefined) {
        args.push('--priority', String(body.priority));
      }
      if (body.labels !== undefined && body.labels.length > 0) {
        args.push('--labels', body.labels.join(','));
      }
      if (body.assignee !== undefined) {
        args.push('--assignee', body.assignee);
      }
      if (body.notes !== undefined) {
        args.push('--notes', body.notes);
      }
      respond(await runWrite(args, 201));
      return;
    }

    const updateMatch = pathname.match(/^\/issues\/([^/]+)$/);
    if (req.method === 'PATCH' && updateMatch) {
      const id = parseIssueId(updateMatch[1]);
      if (!id) {
        sendJson(res, 422, { error: 'invalid issue id' });
        return;
      }
      const parsed = await parseJsonBody(req);
      if (parsed.error) {
        sendJson(res, 422, { error: parsed.error });
        return;
      }
      const body = parsed.body;
      if (
        (body.status !== undefined && typeof body.status !== 'string') ||
        (body.labels !== undefined && !isStringArray(body.labels)) ||
        (body.assignee !== undefined && typeof body.assignee !== 'string')
      ) {
        sendJson(res, 422, { error: 'invalid update field' });
        return;
      }
      const args = ['update', '--json', id];
      if (body.status !== undefined) {
        args.push('--status', body.status);
      }
      if (body.labels !== undefined) {
        args.push('--set-labels', body.labels.join(','));
      }
      if (body.assignee !== undefined) {
        args.push('--assignee', body.assignee);
      }
      if (args.length === 3) {
        sendJson(res, 422, { error: 'status, labels or assignee is required' });
        return;
      }
      respond(await runWrite(args, 200));
      return;
    }

    const closeMatch = pathname.match(/^\/issues\/([^/]+)\/close$/);
    if (req.method === 'POST' && closeMatch) {
      const id = parseIssueId(closeMatch[1]);
      if (!id) {
        sendJson(res, 422, { error: 'invalid issue id' });
        return;
      }
      const parsed = await parseJsonBody(req);
      if (parsed.error) {
        sendJson(res, 422, { error: parsed.error });
        return;
      }
      if (parsed.body.reason !== undefined && typeof parsed.body.reason !== 'string') {
        sendJson(res, 422, { error: 'reason must be a string' });
        return;
      }
      const args = ['close', '--json', id];
      if (parsed.body.reason !== undefined) {
        args.push('--reason', parsed.body.reason);
      }
      respond(await runWrite(args, 200));
      return;
    }

    const respondMatch = pathname.match(/^\/issues\/([^/]+)\/respond$/);
    if (req.method === 'POST' && respondMatch) {
      const id = parseIssueId(respondMatch[1]);
      if (!id) {
        sendJson(res, 422, { error: 'invalid issue id' });
        return;
      }
      const parsed = await parseJsonBody(req);
      if (parsed.error) {
        sendJson(res, 422, { error: parsed.error });
        return;
      }
      if (!isNonEmptyString(parsed.body.response)) {
        sendJson(res, 422, { error: 'response is required' });
        return;
      }
      respond(await runWrite(['human', 'respond', '--json', id, '--response', parsed.body.response], 200));
      return;
    }

    const dismissMatch = pathname.match(/^\/issues\/([^/]+)\/dismiss$/);
    if (req.method === 'POST' && dismissMatch) {
      const id = parseIssueId(dismissMatch[1]);
      if (!id) {
        sendJson(res, 422, { error: 'invalid issue id' });
        return;
      }
      const parsed = await parseJsonBody(req);
      if (parsed.error) {
        sendJson(res, 422, { error: parsed.error });
        return;
      }
      respond(await runWrite(['human', 'dismiss', '--json', id], 200));
      return;
    }

    sendJson(res, 404, { error: 'not found' });
  }

  return createHttpServer((req, res) => {
    handleRequest(req, res).catch(() => {
      if (!res.headersSent) {
        sendJson(res, 502, { error: 'bridge failure' });
      } else {
        res.end();
      }
    });
  });
}

export async function startBoardServer(options = {}) {
  const env = { ...(options.env ?? process.env) };
  seedDoltCreds(env);
  await ensureInitialized(env);
  const server = createBoardServer({ env });
  const port = Number.parseInt(env.PORT ?? '8080', 10);
  await new Promise((resolve) => server.listen(Number.isNaN(port) ? 8080 : port, resolve));
  return server;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  startBoardServer().catch((error) => {
    console.error(`board: ${error.message}`);
    process.exit(1);
  });
}
