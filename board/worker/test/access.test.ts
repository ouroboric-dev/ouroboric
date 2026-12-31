import { afterEach, describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, sign as cryptoSign } from 'node:crypto';
import worker, { verifyAccessAssertion } from '../src/index.ts';

const TEAM_DOMAIN = 'example-team';
const AUDIENCE = 'example-audience';
const BOARD_URL = 'https://container.example.test';
const JWKS_URL = `https://${TEAM_DOMAIN}.cloudflareaccess.com/cdn-cgi/access/certs`;

const { publicKey, privateKey } = generateKeyPairSync('rsa', {
  modulusLength: 2048,
  publicExponent: 0x10001,
});
const KID = 'test-key-1';
const jwk = {
  ...(publicKey.export({ format: 'jwk' }) as Record<string, unknown>),
  kid: KID,
  alg: 'RS256',
  use: 'sig',
};

function base64url(input: string | Buffer): string {
  return Buffer.from(input).toString('base64url');
}

function signAssertion(overrides: Record<string, unknown> = {}): string {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: 'RS256', typ: 'JWT', kid: KID };
  const payload: Record<string, unknown> = {
    aud: AUDIENCE,
    exp: now + 3600,
    iat: now,
    iss: `https://${TEAM_DOMAIN}.cloudflareaccess.com`,
    sub: 'user-1',
    email: 'founder@example.test',
    ...overrides,
  };
  const unsigned = `${base64url(JSON.stringify(header))}.${base64url(JSON.stringify(payload))}`;
  const signature = cryptoSign('sha256', Buffer.from(unsigned, 'ascii'), privateKey);
  return `${unsigned}.${base64url(signature)}`;
}

function jwksFetch(): typeof fetch {
  return (async (input: string | URL | Request) => {
    const url = String(input);
    assert.equal(url, JWKS_URL);
    return Response.json({ keys: [jwk] });
  }) as typeof fetch;
}

const originalFetch = globalThis.fetch;

afterEach(() => {
  globalThis.fetch = originalFetch;
});

function stubContainerBinding(
  calls: Array<{ url: string; method: string; headers: Headers }>,
) {
  return {
    idFromName: () => ({ kind: 'container-id' }),
    get: () => ({
      fetch: async (request: Request) => {
        calls.push({ url: request.url, method: request.method, headers: new Headers(request.headers) });
        return Response.json([{ id: 'bd-1', title: 'First' }], { status: 200 });
      },
    }),
  };
}

type BindingCalls = Array<{ url: string; method: string; headers: Headers }>;

function withBinding(calls: BindingCalls, extra: Record<string, unknown> = {}) {
  return { ...env, ...extra, BOARD_BRIDGE: stubContainerBinding(calls) };
}

function stubJwksFetch() {
  globalThis.fetch = (async () => Response.json({ keys: [jwk] })) as typeof fetch;
}

const env = {
  TEAM_DOMAIN,
  AUDIENCE,
  BOARD_CACHE_TTL: '30',
  BOARD_ACTORS: JSON.stringify({ 'founder@example.test': 'founder' }),
};

describe('verifyAccessAssertion', () => {
  test('a valid assertion verifies and returns its claims', async () => {
    const claims = await verifyAccessAssertion(signAssertion(), TEAM_DOMAIN, AUDIENCE, jwksFetch());
    assert.equal(claims.email, 'founder@example.test');
    assert.equal(claims.sub, 'user-1');
  });

  test('an expired assertion is rejected', async () => {
    const now = Math.floor(Date.now() / 1000);
    await assert.rejects(
      verifyAccessAssertion(signAssertion({ exp: now - 60 }), TEAM_DOMAIN, AUDIENCE, jwksFetch()),
    );
  });

  test('a wrong-audience assertion is rejected', async () => {
    await assert.rejects(
      verifyAccessAssertion(signAssertion({ aud: 'some-other-audience' }), TEAM_DOMAIN, AUDIENCE, jwksFetch()),
    );
  });

  test('a missing assertion is rejected without fetching the JWKS', async () => {
    let fetched = false;
    const fetchStub = (async () => {
      fetched = true;
      return Response.json({ keys: [jwk] });
    }) as typeof fetch;
    await assert.rejects(verifyAccessAssertion('', TEAM_DOMAIN, AUDIENCE, fetchStub));
    assert.equal(fetched, false);
  });
});

describe('worker routes', () => {
  test('a write route without an assertion returns 401 and never calls the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ title: 'Nope' }),
      }),
      env,
    );
    assert.equal(response.status, 401);
    assert.deepEqual(calls, []);
  });

  test('a write route with an expired assertion returns 401 and never calls the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const now = Math.floor(Date.now() / 1000);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-access-jwt-assertion': signAssertion({ exp: now - 60 }),
        },
        body: JSON.stringify({ title: 'Nope' }),
      }),
      testEnv,
    );
    assert.equal(response.status, 401);
    assert.deepEqual(calls, []);
  });

  test('a write route with a valid assertion forwards the public name as the actor', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-access-jwt-assertion': signAssertion(),
        },
        body: JSON.stringify({ title: 'From the board' }),
      }),
      testEnv,
    );
    assert.equal(response.status, 200);
    assert.equal(calls.length, 1);
    assert.equal(calls[0].url, "http://container/issues");
    const headers = calls[0].headers;
    assert.equal(headers.get('x-beads-actor'), 'founder');
    assert.equal(headers.get('x-beads-actor')?.includes('@'), false);
  });

  test('a write route with a made-up email forwards its mapped public name, not the email', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls, {
      BOARD_ACTORS: JSON.stringify({ 'someone-else@example.test': 'founder' }),
    });
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-access-jwt-assertion': signAssertion({ email: 'someone-else@example.test' }),
        },
        body: JSON.stringify({ title: 'From the board' }),
      }),
      testEnv,
    );
    assert.equal(response.status, 200);
    assert.equal(calls.length, 1);
    const headers = calls[0].headers;
    assert.equal(headers.get('x-beads-actor'), 'founder');
    assert.equal(headers.get('x-beads-actor')?.includes('@'), false);
  });

  test('a write route from an identity without a public name returns 401 and never calls the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-access-jwt-assertion': signAssertion({ email: 'unmapped@example.test' }),
        },
        body: JSON.stringify({ title: 'Nope' }),
      }),
      testEnv,
    );
    assert.equal(response.status, 401);
    assert.deepEqual(calls, []);
    assert.equal(JSON.stringify(await response.json()).includes('@'), false);
  });

  test('a write route with no BOARD_ACTORS setting returns 401 and never calls the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const { BOARD_ACTORS: _omitted, ...envWithoutActors } = env;
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-access-jwt-assertion': signAssertion(),
        },
        body: JSON.stringify({ title: 'Nope' }),
      }),
      envWithoutActors,
    );
    assert.equal(response.status, 401);
    assert.deepEqual(calls, []);
  });

  test('a read route without an assertion is forwarded to the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues?status=open&type=task&q=login`, { method: 'GET' }),
      testEnv,
    );
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), [{ id: 'bd-1', title: 'First' }]);
    assert.deepEqual(
      calls.map((call) => call.url),
      ['http://container/issues?status=open&type=task&q=login'],
    );
  });

  test('a request without a container binding returns 502', async () => {
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, { method: 'GET' }),
      env,
    );
    assert.equal(response.status, 502);
    assert.equal((await response.json()).error, 'container not configured');
  });

  test('a single-issue read is forwarded to the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues/bd-42`, { method: 'GET' }),
      testEnv,
    );
    assert.equal(response.status, 200);
    assert.deepEqual(
      calls.map((call) => call.url),
      ['http://container/issues/bd-42'],
    );
  });

  test('a respond route without an assertion returns 401 and never calls the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues/bd-42/respond`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ response: 'Nope' }),
      }),
      testEnv,
    );
    assert.equal(response.status, 401);
    assert.deepEqual(calls, []);
  });

  test('a respond route with a valid assertion forwards the public name as the actor', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues/bd-42/respond`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-access-jwt-assertion': signAssertion(),
        },
        body: JSON.stringify({ response: 'Approved' }),
      }),
      testEnv,
    );
    assert.equal(response.status, 200);
    assert.deepEqual(
      calls.map((call) => call.url),
      ['http://container/issues/bd-42/respond'],
    );
    const headers = calls[0].headers;
    assert.equal(headers.get('x-beads-actor'), 'founder');
  });

  test('a dismiss route with a valid assertion forwards to the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues/bd-42/dismiss`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-access-jwt-assertion': signAssertion(),
        },
      }),
      testEnv,
    );
    assert.equal(response.status, 200);
    assert.deepEqual(
      calls.map((call) => call.url),
      ['http://container/issues/bd-42/dismiss'],
    );
  });

  test('a known path with the wrong method returns 405 without calling the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(
      new Request(`${BOARD_URL}/api/issues`, { method: 'DELETE' }),
      testEnv,
    );
    assert.equal(response.status, 405);
    assert.deepEqual(calls, []);
  });

  test('unknown paths return 404 without calling the Container', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    stubJwksFetch();
    const testEnv = withBinding(calls);
    const response = await worker.fetch(new Request(`${BOARD_URL}/api/nope`, { method: 'GET' }), env);
    assert.equal(response.status, 404);
    assert.deepEqual(calls, []);
  });
});
