import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  ApiError,
  BoardApi,
  storePendingAction,
  takePendingAction,
  clearPendingAction,
  isSignInNeeded,
} from '../js/api.mjs';

function jsonResponse(status, body) {
  return {
    status,
    ok: status >= 200 && status < 300,
    async text() {
      return JSON.stringify(body);
    },
  };
}

function textResponse(status, body) {
  return {
    status,
    ok: status >= 200 && status < 300,
    async text() {
      return body;
    },
  };
}

function stubFetch(handler) {
  const calls = [];
  const fetchFn = async (url, init = {}) => {
    calls.push({ url, init });
    return handler(url, init);
  };
  return { calls, fetchFn };
}

function memoryStorage() {
  const data = new Map();
  return {
    getItem(key) {
      return data.has(key) ? data.get(key) : null;
    },
    setItem(key, value) {
      data.set(key, String(value));
    },
    removeItem(key) {
      data.delete(key);
    },
  };
}

test('list() calls exactly GET /api/issues with no query string', async () => {
  const { calls, fetchFn } = stubFetch(() =>
    jsonResponse(200, [{ id: 'ou-1', title: 'One', status: 'open' }]),
  );
  const api = new BoardApi(fetchFn, memoryStorage());
  const result = await api.list();
  assert.deepEqual(result, [{ id: 'ou-1', title: 'One', status: 'open' }]);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, '/api/issues');
  assert.equal(calls[0].init.method, 'GET');
  assert.equal('body' in calls[0].init, false);
  assert.equal(calls[0].init.headers?.['content-type'], undefined);
});

test('show() hits GET /api/issues/:id', async () => {
  const { calls, fetchFn } = stubFetch(() =>
    jsonResponse(200, { id: 'ou-2', title: 'Two', status: 'ready' }),
  );
  const api = new BoardApi(fetchFn, memoryStorage());
  const result = await api.show('ou-2');
  assert.deepEqual(result, { id: 'ou-2', title: 'Two', status: 'ready' });
  assert.equal(calls[0].url, '/api/issues/ou-2');
  assert.equal(calls[0].init.method, 'GET');
});

test('create() POSTs the contract body to /api/issues as JSON', async () => {
  const { calls, fetchFn } = stubFetch(() =>
    jsonResponse(201, { id: 'ou-3', title: 'New', status: 'open' }),
  );
  const api = new BoardApi(fetchFn, memoryStorage());
  const body = {
    title: 'New',
    description: 'Details',
    type: 'task',
    priority: 1,
    labels: ['ui'],
    assignee: 'founder',
    notes: 'Note',
  };
  const result = await api.create(body);
  assert.deepEqual(result, { id: 'ou-3', title: 'New', status: 'open' });
  assert.equal(calls[0].url, '/api/issues');
  assert.equal(calls[0].init.method, 'POST');
  assert.equal(calls[0].init.headers['content-type'], 'application/json');
  assert.deepEqual(JSON.parse(calls[0].init.body), body);
});

test('update() PATCHes only the given body to /api/issues/:id', async () => {
  const { calls, fetchFn } = stubFetch(() =>
    jsonResponse(200, { id: 'ou-4', title: 'Four', status: 'in_progress' }),
  );
  const api = new BoardApi(fetchFn, memoryStorage());
  await api.update('ou-4', { status: 'in_progress', labels: ['a'], assignee: 'founder' });
  assert.equal(calls[0].url, '/api/issues/ou-4');
  assert.equal(calls[0].init.method, 'PATCH');
  assert.equal(calls[0].init.headers['content-type'], 'application/json');
  assert.deepEqual(JSON.parse(calls[0].init.body), {
    status: 'in_progress',
    labels: ['a'],
    assignee: 'founder',
  });
});

test('close() without a reason sends an empty JSON object', async () => {
  const { calls, fetchFn } = stubFetch(() => jsonResponse(200, { id: 'ou-5', status: 'closed' }));
  const api = new BoardApi(fetchFn, memoryStorage());
  await api.close('ou-5');
  assert.equal(calls[0].url, '/api/issues/ou-5/close');
  assert.equal(calls[0].init.method, 'POST');
  assert.equal(calls[0].init.headers['content-type'], 'application/json');
  assert.deepEqual(JSON.parse(calls[0].init.body), {});
});

test('close() with a reason sends { reason }', async () => {
  const { calls, fetchFn } = stubFetch(() => jsonResponse(200, { id: 'ou-6', status: 'closed' }));
  const api = new BoardApi(fetchFn, memoryStorage());
  await api.close('ou-6', 'done');
  assert.equal(calls[0].url, '/api/issues/ou-6/close');
  assert.deepEqual(JSON.parse(calls[0].init.body), { reason: 'done' });
});

test('a 401 JSON error throws ApiError with status 401 and the server message', async () => {
  const { fetchFn } = stubFetch(() => jsonResponse(401, { error: 'sign in required' }));
  const api = new BoardApi(fetchFn, memoryStorage());
  await assert.rejects(api.create({ title: 'X' }), (err) => {
    assert.equal(err instanceof ApiError, true);
    assert.equal(err instanceof Error, true);
    assert.equal(err.status, 401);
    assert.equal(err.message, 'sign in required');
    return true;
  });
});

test('a 401 with an HTML body throws ApiError with status 401', async () => {
  const { fetchFn } = stubFetch(() => textResponse(401, '<html><body>Login</body></html>'));
  const api = new BoardApi(fetchFn, memoryStorage());
  await assert.rejects(api.update('ou-7', { status: 'review' }), (err) => {
    assert.equal(err instanceof ApiError, true);
    assert.equal(err.status, 401);
    return true;
  });
});

test('a 502 with an HTML body throws ApiError with status 502', async () => {
  const { fetchFn } = stubFetch(() => textResponse(502, '<html><body>Bad gateway</body></html>'));
  const api = new BoardApi(fetchFn, memoryStorage());
  await assert.rejects(api.list(), (err) => {
    assert.equal(err instanceof ApiError, true);
    assert.equal(err.status, 502);
    return true;
  });
});

test('a 200 with an HTML body (redirect followed to a login page) throws ApiError with status 401', async () => {
  const { fetchFn } = stubFetch(() => textResponse(200, '<html><body>Sign in</body></html>'));
  const api = new BoardApi(fetchFn, memoryStorage());
  await assert.rejects(api.create({ title: 'X' }), (err) => {
    assert.equal(err instanceof ApiError, true);
    assert.equal(err.status, 401);
    return true;
  });
});

test('a non-2xx JSON error without an error field still throws ApiError with the status', async () => {
  const { fetchFn } = stubFetch(() => jsonResponse(422, { detail: 'nope' }));
  const api = new BoardApi(fetchFn, memoryStorage());
  await assert.rejects(api.create({ title: '' }), (err) => {
    assert.equal(err instanceof ApiError, true);
    assert.equal(err.status, 422);
    assert.equal(typeof err.message, 'string');
    assert.notEqual(err.message, '');
    return true;
  });
});

test('an empty error string falls back to the status message', async () => {
  const { fetchFn } = stubFetch(() => jsonResponse(422, { error: '' }));
  const api = new BoardApi(fetchFn, memoryStorage());
  await assert.rejects(api.create({ title: '' }), (err) => {
    assert.equal(err instanceof ApiError, true);
    assert.equal(err.status, 422);
    assert.notEqual(err.message, '');
    return true;
  });
});

test('pending-action helpers round-trip through storage without clearing on take', () => {
  const storage = memoryStorage();
  assert.equal(takePendingAction(storage), null);
  const action = { kind: 'update', id: 'ou-8', body: { status: 'review' } };
  storePendingAction(storage, action);
  assert.deepEqual(takePendingAction(storage), action);
  assert.deepEqual(takePendingAction(storage), action);
  clearPendingAction(storage);
  assert.equal(takePendingAction(storage), null);
});

test('pending-action store queues create, close and drop shapes in order', () => {
  const storage = memoryStorage();
  storePendingAction(storage, { kind: 'create', body: { title: 'T' } });
  storePendingAction(storage, { kind: 'close', id: 'ou-9' });
  storePendingAction(storage, { kind: 'drop', id: 'ou-10', target: 'in_progress' });
  // A second write must not replace the first: take peeks at the head.
  assert.deepEqual(takePendingAction(storage), { kind: 'create', body: { title: 'T' } });
  clearPendingAction(storage);
  assert.deepEqual(takePendingAction(storage), { kind: 'close', id: 'ou-9' });
  clearPendingAction(storage);
  assert.deepEqual(takePendingAction(storage), { kind: 'drop', id: 'ou-10', target: 'in_progress' });
  clearPendingAction(storage);
  assert.equal(takePendingAction(storage), null);
});

test('pending-action store reads a legacy single-action value as a queue of one', () => {
  const storage = memoryStorage();
  storage.setItem('board-pending-action', JSON.stringify({ kind: 'update', id: 'ou-8', body: { status: 'review' } }));
  assert.deepEqual(takePendingAction(storage), { kind: 'update', id: 'ou-8', body: { status: 'review' } });
  storePendingAction(storage, { kind: 'close', id: 'ou-9' });
  assert.deepEqual(takePendingAction(storage), { kind: 'update', id: 'ou-8', body: { status: 'review' } });
  clearPendingAction(storage);
  assert.deepEqual(takePendingAction(storage), { kind: 'close', id: 'ou-9' });
});

test('isSignInNeeded is true only for 401', () => {
  assert.equal(isSignInNeeded(new ApiError(401, 'no')), true);
  assert.equal(isSignInNeeded(new ApiError(502, 'bad')), false);
  assert.equal(isSignInNeeded(new ApiError(422, 'bad')), false);
  assert.equal(isSignInNeeded(new ApiError(200, 'ok')), false);
  assert.equal(isSignInNeeded(null), false);
  assert.equal(isSignInNeeded(new Error('boom')), false);
});

test('without an injected fetchFn, the global fetch keeps its binding', async () => {
  const original = globalThis.fetch;
  const calls = [];
  globalThis.fetch = function (url, init = {}) {
    // A real global fetch rejects a detached call with "Illegal
    // invocation"; only accept the call when `this` is the global.
    assert.equal(this, globalThis);
    calls.push({ url, init });
    return jsonResponse(200, [{ id: 'ou-1', title: 'One', status: 'open' }]);
  };
  try {
    const api = new BoardApi();
    const result = await api.list();
    assert.deepEqual(result, [{ id: 'ou-1', title: 'One', status: 'open' }]);
    assert.equal(calls.length, 1);
    assert.equal(calls[0].url, '/api/issues');
  } finally {
    globalThis.fetch = original;
  }
});
