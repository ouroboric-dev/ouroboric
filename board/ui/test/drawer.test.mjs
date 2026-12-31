import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createBody, drawerFields, dependencyRecords, patchBody } from '../js/page.js';

test('drawerFields drops the "Closed" placeholder and keeps a real reason', () => {
  assert.deepEqual(drawerFields({ close_reason: 'Closed' }), {});
  assert.deepEqual(drawerFields({ close_reason: 'Done and verified' }), { closeReason: 'Done and verified' });
});

test('drawerFields omits closeReason when absent or empty', () => {
  assert.deepEqual(drawerFields({}), {});
  assert.deepEqual(drawerFields({ close_reason: '' }), {});
  assert.deepEqual(drawerFields(null), {});
  assert.deepEqual(drawerFields(undefined), {});
});

test('patchBody omits unchanged fields when compared with the current issue', () => {
  const current = { status: 'open', labels: ['ui'], assignee: 'someone' };
  assert.deepEqual(patchBody({ status: 'open', labels: ['ui'], assignee: 'someone' }, current), {});
  assert.deepEqual(patchBody({ status: 'review', labels: ['ui'], assignee: 'someone' }, current), { status: 'review' });
  assert.deepEqual(patchBody({ status: 'open', labels: ['ui', 'bug'], assignee: 'other' }, current), { labels: ['ui', 'bug'], assignee: 'other' });
});

test('patchBody includes present fields when no current issue is given', () => {
  assert.deepEqual(patchBody({ status: 'review', labels: ['a'], assignee: 'x' }), { status: 'review', labels: ['a'], assignee: 'x' });
  assert.deepEqual(patchBody({}), {});
  assert.deepEqual(patchBody({ status: undefined, labels: undefined, assignee: undefined }), {});
  assert.deepEqual(patchBody(), {});
});

test('patchBody never sends status "closed": closing goes through Close, not PATCH', () => {
  assert.deepEqual(patchBody({ status: 'closed' }), {});
  assert.deepEqual(patchBody({ status: 'closed', labels: ['a'] }), { labels: ['a'] });
  assert.deepEqual(patchBody({ status: 'closed' }, { status: 'open' }), {});
});

test('patchBody treats absent labels/assignee/status as the rendered defaults, so a no-op save sends nothing', () => {
  assert.deepEqual(patchBody({ labels: [], assignee: '' }, { labels: undefined, assignee: undefined }), {});
  assert.deepEqual(patchBody({ labels: [], assignee: '' }, { labels: null, assignee: null }), {});
  assert.deepEqual(patchBody({ status: 'open', labels: [], assignee: '' }, { status: undefined, labels: undefined, assignee: undefined }), {});
  // A real change away from the rendered defaults still sends.
  assert.deepEqual(patchBody({ status: 'review' }, { status: undefined }), { status: 'review' });
  assert.deepEqual(patchBody({ labels: ['a'], assignee: 'someone' }, { labels: undefined, assignee: undefined }), { labels: ['a'], assignee: 'someone' });
});

test('patchBody preserves labels replace-all semantics, including clearing', () => {
  assert.deepEqual(patchBody({ labels: ['a'] }, { labels: ['a', 'b'] }), { labels: ['a'] });
  assert.deepEqual(patchBody({ labels: [] }, { labels: ['a'] }), { labels: [] });
  assert.deepEqual(patchBody({ labels: [] }, { labels: [] }), {});
});

test('dependencyRecords reads both the list and the show dependency shapes', () => {
  assert.deepEqual(
    dependencyRecords({ dependencies: [
      { type: 'blocks', depends_on_id: 'ou-1' },
      { dependency_type: 'waits-for', id: 'ou-2', title: 'Second' },
      { type: 'related', depends_on_id: 'ou-3' },
    ] }),
    [
      { kind: 'blocks', targetId: 'ou-1', targetTitle: undefined },
      { kind: 'waits-for', targetId: 'ou-2', targetTitle: 'Second' },
      { kind: 'related', targetId: 'ou-3', targetTitle: undefined },
    ],
  );
  assert.deepEqual(dependencyRecords({}), []);
  assert.deepEqual(dependencyRecords(null), []);
  assert.deepEqual(dependencyRecords({ dependencies: 'nope' }), []);
  assert.deepEqual(dependencyRecords({ dependencies: [{ type: 'blocks' }] }), []);
});

test('createBody keeps exactly the contract create fields and omits empty optionals', () => {
  assert.deepEqual(
    createBody({ title: '  New issue  ', description: '', type: 'task', priority: '1', labels: 'ui, bug', assignee: '', notes: 'hello' }),
    { title: 'New issue', type: 'task', priority: 1, labels: ['ui', 'bug'], notes: 'hello' },
  );
  assert.deepEqual(createBody({ title: 'Only title' }), { title: 'Only title' });
  assert.deepEqual(createBody({ title: '  ', description: 'x' }), {});
});
