import { after, before, describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createBoardServer, ensureInitialized, seedDoltCreds, startBoardServer } from '../src/server.mjs';

const STUB_BD = `#!/bin/sh
printf '%s\\n' "$*" >> "$BD_STUB_LOG"
printf 'actor=%s non_interactive=%s beads_dir=%s\\n' "$BEADS_ACTOR" "$BD_NON_INTERACTIVE" "$BEADS_DIR" >> "$BD_STUB_ENV_LOG"
if [ "$1" = "dolt" ] && [ "$2" = "push" ] && [ "\${BD_STUB_PUSH_FAIL:-0}" = "1" ]; then
  echo "push failed" >&2
  exit 1
fi
if [ "$1" = "dolt" ] && [ "$2" = "pull" ] && [ "\${BD_STUB_PULL_FAIL:-0}" = "1" ]; then
  echo "pull failed" >&2
  exit 1
fi
if [ "$1" = "init" ]; then
  mkdir -p "$BEADS_DIR"
  touch "$BEADS_DIR/metadata.json"
  echo '{"initialized":true}'
  exit 0
fi
if [ "$1" = "metrics" ]; then
  echo '{"metrics":"off"}'
  exit 0
fi
if [ "$1" != "dolt" ] && [ "\${BD_STUB_REFUSE:-0}" = "1" ]; then
  echo "invalid status: bogus" >&2
  exit 1
fi
if [ "$1" != "dolt" ] && [ "\${BD_STUB_MAIN_FAIL:-0}" = "1" ]; then
  echo "boom" >&2
  exit 1
fi
case "$1" in
  list) echo '[{"id":"bd-1","title":"First"}]' ;;
  show) echo '{"id":"bd-42","title":"First"}' ;;
  create) echo '{"id":"bd-99","title":"Created"}' ;;
  update) echo '{"id":"bd-42","status":"in_progress"}' ;;
  close) echo '{"id":"bd-42","status":"closed"}' ;;
  human) echo '{"id":"bd-42","human":true}' ;;
  *) echo '{"ok":true}' ;;
esac
`;

let workDir;
let binDir;
let logFile;
let envLogFile;
let beadsDir;
let server;
let baseUrl;

function argvLog() {
  try {
    return readFileSync(logFile, 'utf8').trim().split('\n').filter(Boolean);
  } catch {
    return [];
  }
}

function envLog() {
  try {
    return readFileSync(envLogFile, 'utf8').trim().split('\n').filter(Boolean);
  } catch {
    return [];
  }
}

function resetStubFlags() {
  delete process.env.BD_STUB_PUSH_FAIL;
  delete process.env.BD_STUB_PULL_FAIL;
  delete process.env.BD_STUB_REFUSE;
  delete process.env.BD_STUB_MAIN_FAIL;
}

async function listen(srv) {
  await new Promise((resolve) => srv.listen(0, '127.0.0.1', resolve));
  return `http://127.0.0.1:${srv.address().port}`;
}

before(async () => {
  workDir = mkdtempSync(join(tmpdir(), 'board-bridge-'));
  binDir = join(workDir, 'bin');
  const { mkdirSync } = await import('node:fs');
  mkdirSync(binDir, { recursive: true });
  writeFileSync(join(binDir, 'bd'), STUB_BD);
  chmodSync(join(binDir, 'bd'), 0o755);
  logFile = join(workDir, 'argv.log');
  envLogFile = join(workDir, 'env.log');
  beadsDir = join(workDir, 'beads');

  server = createBoardServer({
    env: {
      PATH: `${binDir}:${process.env.PATH ?? ''}`,
      BD_STUB_LOG: logFile,
      BD_STUB_ENV_LOG: envLogFile,
      BEADS_DIR: beadsDir,
      HOME: workDir,
    },
  });
  baseUrl = await listen(server);
});

after(async () => {
  resetStubFlags();
  await new Promise((resolve) => server.close(resolve));
  rmSync(workDir, { recursive: true, force: true });
});

describe('dolt credential seeding', { concurrency: 1 }, () => {
  test('a GET /health answers 200 without running bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/health`);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { ok: true });
    assert.deepEqual(argvLog(), []);
  });

  test('seedDoltCreds writes the decoded JWK under HOME/.dolt/creds', () => {
    const home = join(workDir, 'seed-home');
    seedDoltCreds({ HOME: home, DOLT_CRED_JWK: Buffer.from('{"kty":"OKP"}', 'utf8').toString('base64') });
    assert.equal(readFileSync(join(home, '.dolt', 'creds', 'credential.jwk'), 'utf8'), '{"kty":"OKP"}');
  });

  test('seedDoltCreds never overwrites an existing credential file', () => {
    const home = join(workDir, 'seed-home-once');
    const encoded = Buffer.from('{"kty":"first"}', 'utf8').toString('base64');
    seedDoltCreds({ HOME: home, DOLT_CRED_JWK: encoded });
    seedDoltCreds({ HOME: home, DOLT_CRED_JWK: Buffer.from('{"kty":"second"}', 'utf8').toString('base64') });
    assert.equal(readFileSync(join(home, '.dolt', 'creds', 'credential.jwk'), 'utf8'), '{"kty":"first"}');
  });

  test('seedDoltCreds does nothing without DOLT_CRED_JWK', () => {
    const home = join(workDir, 'seed-home-empty');
    seedDoltCreds({ HOME: home });
    assert.equal(existsSync(join(home, '.dolt')), false);
  });

  test('startBoardServer seeds the credential before the cold-start init', async () => {
    const home = join(workDir, 'cold-home');
    const coldLog = join(workDir, 'cold-start-argv.log');
    const server = await startBoardServer({
      env: {
        PATH: `${binDir}:${process.env.PATH ?? ''}`,
        BD_STUB_LOG: coldLog,
        BD_STUB_ENV_LOG: join(workDir, 'cold-start-env.log'),
        BEADS_DIR: join(workDir, 'cold-start-beads'),
        HOME: home,
        PORT: '0',
        BOARD_REMOTE: 'https://doltremoteapi.dolthub.com/example-org/tracker',
        DOLT_CRED_JWK: Buffer.from('{"kty":"cold"}', 'utf8').toString('base64'),
      },
    });
    try {
      assert.equal(readFileSync(join(home, '.dolt', 'creds', 'credential.jwk'), 'utf8'), '{"kty":"cold"}');
      assert.deepEqual(readFileSync(coldLog, 'utf8').trim().split('\n'), [
        'init --remote https://doltremoteapi.dolthub.com/example-org/tracker',
        'metrics off',
      ]);
      const response = await fetch(`http://127.0.0.1:${server.address().port}/health`);
      assert.equal(response.status, 200);
    } finally {
      await new Promise((resolve) => server.close(resolve));
    }
  });
});

describe('bridge reads', { concurrency: 1 }, () => {
  test('a list read runs dolt pull before bd list, with the filters', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues?status=open&type=task&q=login`);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), [{ id: 'bd-1', title: 'First' }]);
    assert.deepEqual(argvLog(), [
      'dolt pull',
      'list --json --status open --type task --title-contains login',
    ]);
    const envLines = envLog();
    assert.ok(envLines.length >= 2);
    assert.ok(envLines.every((line) => line.includes('non_interactive=1')));
    assert.ok(envLines.every((line) => line.includes(`beads_dir=${beadsDir}`)));
  });

  test('an unfiltered list read passes --all so closed and pinned issues show', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues`);
    assert.equal(response.status, 200);
    assert.deepEqual(argvLog(), ['dolt pull', 'list --json --all']);
  });

  test('an unfiltered list with type or q still passes --all', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues?type=task&q=login`);
    assert.equal(response.status, 200);
    assert.deepEqual(argvLog(), [
      'dolt pull',
      'list --json --all --type task --title-contains login',
    ]);
  });

  test('a single-issue read runs dolt pull before bd show', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42`);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { id: 'bd-42', title: 'First' });
    assert.deepEqual(argvLog(), ['dolt pull', 'show --json bd-42']);
  });

  test('a malformed percent-encoded issue id returns 422 without running bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/%ZZ`);
    assert.equal(response.status, 422);
    assert.deepEqual(argvLog(), []);
  });

  test('a failed pull on a read returns 502 and never runs the read command', async () => {
    writeFileSync(logFile, '');
    process.env.BD_STUB_PULL_FAIL = '1';
    try {
      const response = await fetch(`${baseUrl}/issues`);
      assert.equal(response.status, 502);
      assert.deepEqual(argvLog(), ['dolt pull']);
    } finally {
      resetStubFlags();
    }
  });

  test('a bd failure on a read returns 502', async () => {
    writeFileSync(logFile, '');
    process.env.BD_STUB_MAIN_FAIL = '1';
    try {
      const response = await fetch(`${baseUrl}/issues`);
      assert.equal(response.status, 502);
      assert.deepEqual(argvLog(), ['dolt pull', 'list --json --all']);
    } finally {
      resetStubFlags();
    }
  });
});

describe('bridge writes', { concurrency: 1 }, () => {
  test('a write without an X-Beads-Actor header returns 401 and never spawns bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ title: 'No actor' }),
    });
    assert.equal(response.status, 401);
    assert.deepEqual(argvLog(), []);
  });

  test('a create runs pull, create, then push, and reports the bd actor', async () => {
    writeFileSync(logFile, '');
    writeFileSync(envLogFile, '');
    const response = await fetch(`${baseUrl}/issues`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
      body: JSON.stringify({
        title: 'Created',
        type: 'task',
        priority: 1,
        labels: ['board', 'api'],
        assignee: 'founder@example.test',
      }),
    });
    assert.equal(response.status, 201);
    assert.deepEqual(await response.json(), { id: 'bd-99', title: 'Created' });
    assert.deepEqual(argvLog(), [
      'dolt pull',
      'create --json --title Created --type task --priority 1 --labels board,api --assignee founder@example.test',
      'dolt push',
    ]);
    assert.ok(envLog().every((line) => line.includes('actor=founder@example.test')));
  });

  test('a write whose push fails returns 502 and does not report success', async () => {
    writeFileSync(logFile, '');
    process.env.BD_STUB_PUSH_FAIL = '1';
    try {
      const response = await fetch(`${baseUrl}/issues`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
        body: JSON.stringify({ title: 'Doomed' }),
      });
      assert.equal(response.status, 502);
      const body = await response.json();
      assert.equal('error' in body, true);
      assert.equal('id' in body, false);
      assert.deepEqual(argvLog(), [
        'dolt pull',
        'create --json --title Doomed',
        'dolt push',
      ]);
    } finally {
      resetStubFlags();
    }
  });

  test('a patch runs pull, update with status, labels and assignee, then push', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42`, {
      method: 'PATCH',
      headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
      body: JSON.stringify({
        status: 'in_progress',
        labels: ['board'],
        assignee: 'founder@example.test',
      }),
    });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { id: 'bd-42', status: 'in_progress' });
    assert.deepEqual(argvLog(), [
      'dolt pull',
      'update --json bd-42 --status in_progress --set-labels board --assignee founder@example.test',
      'dolt push',
    ]);
  });

  test('a close runs pull, close, then push', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42/close`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
      body: JSON.stringify({ reason: 'done' }),
    });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { id: 'bd-42', status: 'closed' });
    assert.deepEqual(argvLog(), [
      'dolt pull',
      'close --json bd-42 --reason done',
      'dolt push',
    ]);
  });

  test('a bd refusal on a write returns 422', async () => {
    writeFileSync(logFile, '');
    process.env.BD_STUB_REFUSE = '1';
    try {
      const response = await fetch(`${baseUrl}/issues/bd-42`, {
        method: 'PATCH',
        headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
        body: JSON.stringify({ status: 'bogus' }),
      });
      assert.equal(response.status, 422);
      assert.deepEqual(argvLog(), [
        'dolt pull',
        'update --json bd-42 --status bogus',
      ]);
    } finally {
      resetStubFlags();
    }
  });

  test('a create without a title returns 422 without running bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ type: 'task' }),
    });
    assert.equal(response.status, 422);
    assert.deepEqual(argvLog(), []);
  });

  test('a respond runs pull, human respond with the forwarded actor, then push', async () => {
    writeFileSync(logFile, '');
    writeFileSync(envLogFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42/respond`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
      body: JSON.stringify({ response: 'Approved, proceed' }),
    });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { id: 'bd-42', human: true });
    assert.deepEqual(argvLog(), [
      'dolt pull',
      'human respond --json bd-42 --response Approved, proceed',
      'dolt push',
    ]);
    assert.ok(envLog().every((line) => line.includes('actor=founder@example.test')));
  });

  test('a respond without a response returns 422 without running bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42/respond`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
      body: JSON.stringify({}),
    });
    assert.equal(response.status, 422);
    assert.deepEqual(argvLog(), []);
  });

  test('a respond with a blank response returns 422 without running bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42/respond`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
      body: JSON.stringify({ response: '   ' }),
    });
    assert.equal(response.status, 422);
    assert.deepEqual(argvLog(), []);
  });

  test('a respond without an X-Beads-Actor header returns 401 and never spawns bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42/respond`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ response: 'Approved' }),
    });
    assert.equal(response.status, 401);
    assert.deepEqual(argvLog(), []);
  });

  test('a dismiss runs pull, human dismiss, then push', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42/dismiss`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-beads-actor': 'founder@example.test' },
    });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { id: 'bd-42', human: true });
    assert.deepEqual(argvLog(), [
      'dolt pull',
      'human dismiss --json bd-42',
      'dolt push',
    ]);
  });

  test('a dismiss without an X-Beads-Actor header returns 401 and never spawns bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42/dismiss`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
    });
    assert.equal(response.status, 401);
    assert.deepEqual(argvLog(), []);
  });

  test('a patch with no change returns 422 without running bd', async () => {
    writeFileSync(logFile, '');
    const response = await fetch(`${baseUrl}/issues/bd-42`, {
      method: 'PATCH',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({}),
    });
    assert.equal(response.status, 422);
    assert.deepEqual(argvLog(), []);
  });
});

describe('cold start', () => {
  test('an uninitialized BEADS_DIR runs bd init --remote then bd metrics off, once', async () => {
    const coldDir = join(workDir, 'cold-beads');
    const coldLog = join(workDir, 'cold-argv.log');
    const coldEnvLog = join(workDir, 'cold-env.log');
    const coldEnv = {
      PATH: `${binDir}:${process.env.PATH ?? ''}`,
      BD_STUB_LOG: coldLog,
      BD_STUB_ENV_LOG: coldEnvLog,
      BEADS_DIR: coldDir,
      HOME: workDir,
      BOARD_REMOTE: 'https://example.test/tracker',
    };
    await ensureInitialized(coldEnv);
    assert.deepEqual(readFileSync(coldLog, 'utf8').trim().split('\n'), [
      'init --remote https://example.test/tracker',
      'metrics off',
    ]);

    await ensureInitialized(coldEnv);
    assert.deepEqual(readFileSync(coldLog, 'utf8').trim().split('\n'), [
      'init --remote https://example.test/tracker',
      'metrics off',
    ]);
  });
});
