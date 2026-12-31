import { test } from 'node:test';
import assert from 'node:assert/strict';
import { dropAction, performAction } from '../js/page.js';
import { ApiError, takePendingAction } from '../js/api.mjs';

function memoryStorage() {
  const data = new Map();
  return {
    getItem: (key) => (data.has(key) ? data.get(key) : null),
    setItem: (key, value) => data.set(key, String(value)),
    removeItem: (key) => data.delete(key),
  };
}

function stubApi(impl = {}) {
  const calls = [];
  const wrap = (name, fn) => async (...args) => {
    calls.push({ name, args });
    return fn ? fn(...args) : {};
  };
  return {
    calls,
    create: wrap('create', impl.create),
    update: wrap('update', impl.update),
    close: wrap('close', impl.close),
  };
}

function issue(overrides = {}) {
  return { id: 'ou-1', title: 'First issue', status: 'open', ...overrides };
}

test('dropAction maps droppable status columns to update actions with their dropStatus', () => {
  assert.deepEqual(dropAction('backlog', issue()), { kind: 'update', body: { status: 'deferred' } });
  assert.deepEqual(dropAction('pinned', issue()), { kind: 'update', body: { status: 'pinned' } });
  assert.deepEqual(dropAction('in_progress', issue()), { kind: 'update', body: { status: 'in_progress' } });
  assert.deepEqual(dropAction('review', issue()), { kind: 'update', body: { status: 'review' } });
});

test('dropAction maps ready to an update writing "open"', () => {
  assert.deepEqual(dropAction('ready', issue({ status: 'in_progress' })), { kind: 'update', body: { status: 'open' } });
});

test('dropAction maps done to a close action', () => {
  assert.deepEqual(dropAction('done', issue()), { kind: 'close', body: {} });
});

test('dropAction returns null for blocked and unknown-status columns', () => {
  assert.equal(dropAction('blocked', issue()), null);
  assert.equal(dropAction('status:triaged', issue()), null);
  assert.equal(dropAction('unknown', issue()), null);
  assert.equal(dropAction('no-such-column', issue()), null);
});

test('dropAction returns null when dropping onto the current column', () => {
  assert.equal(dropAction('ready', issue({ status: 'open' })), null);
  assert.equal(dropAction('ready', issue({ status: 'ready' })), null);
  assert.equal(dropAction('backlog', issue({ status: 'deferred' })), null);
  assert.equal(dropAction('pinned', issue({ status: 'pinned' })), null);
  assert.equal(dropAction('in_progress', issue({ status: 'in_progress' })), null);
  assert.equal(dropAction('in_progress', issue({ status: 'hooked' })), null);
  assert.equal(dropAction('review', issue({ status: 'review' })), null);
  assert.equal(dropAction('done', issue({ status: 'closed' })), null);
});

test('dropAction returns null for a missing issue', () => {
  assert.equal(dropAction('review', null), null);
  assert.equal(dropAction('review', undefined), null);
});

test('performAction updates and closes through the API and re-fetches on success', async () => {
  let refreshes = 0;
  const api = stubApi();
  await performAction({ kind: 'update', id: 'ou-1', body: { status: 'review' }, target: 'review' }, { api, storage: memoryStorage(), refresh: async () => { refreshes += 1; } });
  await performAction({ kind: 'close', id: 'ou-1', body: {} }, { api, storage: memoryStorage(), refresh: async () => { refreshes += 1; } });
  assert.deepEqual(api.calls, [
    { name: 'update', args: ['ou-1', { status: 'review' }] },
    { name: 'close', args: ['ou-1', undefined] },
  ]);
  assert.equal(refreshes, 2);
});

test('performAction stores the action on 401 and a successful retry clears it', async () => {
  const storage = memoryStorage();
  let fail = true;
  const api = stubApi({ update: async () => { if (fail) throw new ApiError(401, 'sign in required'); } });
  let refreshes = 0;
  const action = { kind: 'update', id: 'ou-1', body: { status: 'review' }, target: 'review' };
  await performAction(action, { api, storage, refresh: async () => { refreshes += 1; } });
  assert.deepEqual(takePendingAction(storage), action);
  assert.equal(refreshes, 0);
  fail = false;
  await performAction(takePendingAction(storage), { api, storage, isRetry: true, refresh: async () => { refreshes += 1; } });
  assert.equal(takePendingAction(storage), null);
  assert.equal(refreshes, 1);
});

test('performAction clears the store on a second 401 after retry', async () => {
  const storage = memoryStorage();
  const api = stubApi({ update: async () => { throw new ApiError(401, 'sign in required'); } });
  const action = { kind: 'update', id: 'ou-1', body: { status: 'review' }, target: 'review' };
  await performAction(action, { api, storage, refresh: async () => {} });
  assert.deepEqual(takePendingAction(storage), action);
  await performAction(takePendingAction(storage), { api, storage, isRetry: true, refresh: async () => { throw new Error('must not refresh'); } });
  assert.equal(takePendingAction(storage), null);
});

test('performAction dispatches create through the API and re-fetches on success', async () => {
  let refreshes = 0;
  const api = stubApi();
  await performAction({ kind: 'create', body: { title: 'New issue' } }, { api, storage: memoryStorage(), refresh: async () => { refreshes += 1; } });
  assert.deepEqual(api.calls, [{ name: 'create', args: [{ title: 'New issue' }] }]);
  assert.equal(refreshes, 1);
});

test('performAction swallows a non-ApiError network failure without re-fetching', async () => {
  const api = stubApi({ update: async () => { throw new TypeError('fetch failed'); } });
  await performAction(
    { kind: 'update', id: 'ou-1', body: { status: 'review' } },
    { api, storage: memoryStorage(), refresh: async () => { throw new Error('must not refresh'); } },
  );
});

test('performAction shows a 422 and a 502 without storing or re-fetching', async () => {
  for (const status of [422, 502]) {
    const storage = memoryStorage();
    const api = stubApi({ update: async () => { throw new ApiError(status, 'nope'); } });
    await performAction(
      { kind: 'update', id: 'ou-1', body: { status: 'review' } },
      { api, storage, refresh: async () => { throw new Error('must not refresh'); } },
    );
    assert.equal(takePendingAction(storage), null, String(status));
  }
});
