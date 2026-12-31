import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  COLUMNS,
  blockingDeps,
  isBlocked,
  columnOf,
  descendantsOf,
  epicProgress,
  filterIssues,
} from '../js/model.mjs';

function issue(overrides = {}) {
  return { id: 'ou-1', title: 'First issue', status: 'open', ...overrides };
}

function byIdOf(issues) {
  return new Map(issues.map((i) => [i.id, i]));
}

test('COLUMNS are in board order with drop actions', () => {
  assert.deepEqual(
    COLUMNS.map((c) => c.id),
    ['backlog', 'pinned', 'ready', 'blocked', 'in_progress', 'review', 'unknown', 'done'],
  );
  const byId = new Map(COLUMNS.map((c) => [c.id, c]));
  assert.equal(byId.get('backlog').dropStatus, 'deferred');
  assert.equal(byId.get('pinned').dropStatus, 'pinned');
  assert.equal(byId.get('ready').dropStatus, 'open');
  assert.equal(byId.get('in_progress').dropStatus, 'in_progress');
  assert.equal(byId.get('review').dropStatus, 'review');
  assert.equal(byId.get('blocked').droppable, false);
  assert.equal('dropStatus' in byId.get('done'), false);
  assert.equal(byId.get('done').droppable, true);
  for (const id of ['backlog', 'pinned', 'ready', 'in_progress', 'review']) {
    assert.equal(byId.get(id).droppable, true, `${id} should be droppable`);
  }
});

test('each known status maps to its column', () => {
  const cases = [
    ['deferred', 'backlog'],
    ['pinned', 'pinned'],
    ['ready', 'ready'],
    ['open', 'ready'],
    ['in_progress', 'in_progress'],
    ['hooked', 'in_progress'],
    ['review', 'review'],
    ['blocked', 'blocked'],
    ['closed', 'done'],
  ];
  for (const [status, expected] of cases) {
    assert.equal(columnOf(issue({ status }), new Map()), expected, status);
  }
});

test('an open issue with an open blocker lands in blocked, not ready', () => {
  const blocker = issue({ id: 'ou-2', status: 'open' });
  const blockedIssue = issue({
    id: 'ou-1',
    status: 'open',
    dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-2', type: 'blocks' }],
  });
  const byId = byIdOf([blocker, blockedIssue]);
  assert.deepEqual(blockingDeps(blockedIssue, byId), ['ou-2']);
  assert.equal(isBlocked(blockedIssue, byId), true);
  assert.equal(columnOf(blockedIssue, byId), 'blocked');
  assert.equal(columnOf(blocker, byId), 'ready');
});

test('blocking dependency types block; parent-child never does', () => {
  for (const type of ['blocks', 'conditional-blocks', 'waits-for']) {
    const target = issue({ id: 'ou-2', status: 'open' });
    const child = issue({
      id: 'ou-1',
      dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-2', type }],
    });
    assert.deepEqual(blockingDeps(child, byIdOf([target, child])), ['ou-2'], type);
  }
  const parent = issue({ id: 'ou-2', status: 'open' });
  const child = issue({
    id: 'ou-1',
    dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-2', type: 'parent-child' }],
  });
  assert.deepEqual(blockingDeps(child, byIdOf([parent, child])), []);
  assert.equal(isBlocked(child, byIdOf([parent, child])), false);
  assert.equal(columnOf(child, byIdOf([parent, child])), 'ready');
});

test('a closed blocker never blocks', () => {
  const target = issue({ id: 'ou-2', status: 'closed' });
  const child = issue({
    id: 'ou-1',
    dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-2', type: 'blocks' }],
  });
  assert.deepEqual(blockingDeps(child, byIdOf([target, child])), []);
  assert.equal(columnOf(child, byIdOf([target, child])), 'ready');
});

test('a blocker absent from byId counts as not closed', () => {
  const child = issue({
    id: 'ou-1',
    dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-missing', type: 'blocks' }],
  });
  assert.deepEqual(blockingDeps(child, new Map()), ['ou-missing']);
  assert.equal(isBlocked(child, new Map()), true);
  assert.equal(columnOf(child, new Map()), 'blocked');
});

test('an issue with no dependencies field is blocked only by status', () => {
  assert.equal(isBlocked(issue({ status: 'open' }), new Map()), false);
  assert.equal(columnOf(issue({ status: 'open' }), new Map()), 'ready');
  assert.equal(isBlocked(issue({ status: 'blocked' }), new Map()), true);
  assert.equal(columnOf(issue({ status: 'blocked' }), new Map()), 'blocked');
  assert.deepEqual(blockingDeps(issue({ status: 'open' }), new Map()), []);
});

test('a closed issue with blockers still lands in Done', () => {
  const target = issue({ id: 'ou-2', status: 'open' });
  const closed = issue({
    id: 'ou-1',
    status: 'closed',
    dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-2', type: 'blocks' }],
  });
  assert.equal(columnOf(closed, byIdOf([target, closed])), 'done');
});

test('deferred and pinned issues never land in Blocked', () => {
  const target = issue({ id: 'ou-2', status: 'open' });
  for (const status of ['deferred', 'pinned']) {
    const i = issue({
      id: 'ou-1',
      status,
      dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-2', type: 'blocks' }],
    });
    assert.notEqual(columnOf(i, byIdOf([target, i])), 'blocked', status);
  }
});

test('an unknown status returns a status: column', () => {
  assert.equal(columnOf(issue({ status: 'triaged' }), new Map()), 'status:triaged');
  assert.equal(isBlocked(issue({ status: 'triaged' }), new Map()), false);
});

test('descendantsOf walks two levels and survives a parent cycle', () => {
  const issues = [
    issue({ id: 'epic' }),
    issue({ id: 'child-1', parent: 'epic' }),
    issue({ id: 'child-2', parent: 'epic' }),
    issue({ id: 'grandchild', parent: 'child-1' }),
    issue({ id: 'unrelated', parent: 'other' }),
  ];
  assert.deepEqual(
    [...descendantsOf('epic', issues)].sort(),
    ['child-1', 'child-2', 'grandchild'],
  );

  const cyclic = [
    issue({ id: 'a', parent: 'c' }),
    issue({ id: 'b', parent: 'a' }),
    issue({ id: 'c', parent: 'b' }),
  ];
  assert.deepEqual([...descendantsOf('a', cyclic)].sort(), ['b', 'c']);
  assert.deepEqual([...descendantsOf('missing', issues)], []);
});

test('epicProgress counts direct children only', () => {
  const issues = [
    issue({ id: 'epic', status: 'open' }),
    issue({ id: 'child-1', parent: 'epic', status: 'closed' }),
    issue({ id: 'child-2', parent: 'epic', status: 'open' }),
    issue({ id: 'grandchild', parent: 'child-1', status: 'closed' }),
    issue({ id: 'other', parent: 'elsewhere', status: 'closed' }),
  ];
  assert.deepEqual(epicProgress('epic', issues), { closed: 1, total: 2 });
  assert.deepEqual(epicProgress('missing', issues), { closed: 0, total: 0 });
});

const filterFixture = () => [
  issue({ id: 'a', title: 'Fix login bug', status: 'open', issue_type: 'bug', priority: 1, assignee: 'founder', labels: ['ui', 'hot'], description: 'Session expires early', notes: 'Repro: refresh token' }),
  issue({ id: 'b', title: 'Fix logout', status: 'ready', issue_type: 'bug', priority: 2, assignee: 'founder', labels: ['ui'] }),
  issue({ id: 'c', title: 'Add export', status: 'in_progress', issue_type: 'task', priority: 1, assignee: 'other', labels: ['ui', 'hot'], parent: 'epic' }),
  issue({ id: 'd', title: 'Epic child work', status: 'open', issue_type: 'task', priority: 3, assignee: 'founder', labels: [], parent: 'epic' }),
  issue({ id: 'e', title: 'Nested work', status: 'closed', issue_type: 'task', priority: 3, labels: ['ui'], parent: 'c' }),
  issue({ id: 'f', title: 'Epic itself', status: 'open', issue_type: 'epic', priority: 1, labels: [], id: 'epic' }),
];

test('filterIssues with no filters matches everything', () => {
  assert.equal(filterIssues(filterFixture(), {}).length, 6);
  assert.equal(filterIssues(filterFixture(), undefined).length, 6);
});

test('filterIssues q matches title, id, assignee and labels, case-insensitively', () => {
  assert.deepEqual(filterIssues(filterFixture(), { q: 'FIX' }).map((i) => i.id), ['a', 'b']);
  assert.deepEqual(filterIssues(filterFixture(), { q: 'EPIC' }).map((i) => i.id), ['c', 'd', 'epic']);
  assert.deepEqual(filterIssues(filterFixture(), { q: 'founder' }).map((i) => i.id), ['a', 'b', 'd']);
  assert.deepEqual(filterIssues(filterFixture(), { q: 'hot' }).map((i) => i.id), ['a', 'c']);
  // 'task' appears only in issue_type values, which search does not cover.
  assert.deepEqual(filterIssues(filterFixture(), { q: 'task' }).map((i) => i.id), []);
});

test('filterIssues q matches description, notes and parent', () => {
  assert.deepEqual(filterIssues(filterFixture(), { q: 'session expires' }).map((i) => i.id), ['a']);
  assert.deepEqual(filterIssues(filterFixture(), { q: 'refresh token' }).map((i) => i.id), ['a']);
  assert.deepEqual(filterIssues(filterFixture(), { q: 'epic' }).map((i) => i.id).sort(), ['c', 'd', 'epic']);
});



test('filterIssues status, type, priority, assignee and labels compose', () => {
  // Status filters speak display words: Ready covers both open and ready.
  assert.deepEqual(filterIssues(filterFixture(), { status: 'Ready' }).map((i) => i.id), ['a', 'b', 'd', 'epic']);
  const mixed = [
    { id: 'r1', status: 'ready', title: 'ready one' },
    { id: 'r2', status: 'open', title: 'open one' },
    { id: 'h1', status: 'hooked', title: 'hooked one' },
    { id: 'p1', status: 'in_progress', title: 'progress one' },
  ];
  assert.deepEqual(filterIssues(mixed, { status: 'Ready' }).map((i) => i.id), ['r1', 'r2']);
  assert.deepEqual(filterIssues(mixed, { status: 'In progress' }).map((i) => i.id), ['h1', 'p1']);
  assert.deepEqual(filterIssues(filterFixture(), { type: 'bug' }).map((i) => i.id), ['a', 'b']);
  assert.deepEqual(filterIssues(filterFixture(), { priority: 1 }).map((i) => i.id), ['a', 'c', 'epic']);
  assert.deepEqual(filterIssues(filterFixture(), { assignee: 'founder' }).map((i) => i.id), ['a', 'b', 'd']);
  assert.deepEqual(filterIssues(filterFixture(), { labels: ['ui', 'hot'] }).map((i) => i.id), ['a', 'c']);
});

test('filterIssues epic keeps the epic and all descendants', () => {
  assert.deepEqual(
    filterIssues(filterFixture(), { epic: 'epic' }).map((i) => i.id).sort(),
    ['c', 'd', 'e', 'epic'],
  );
});

test('filterIssues composes q + epic', () => {
  assert.deepEqual(
    filterIssues(filterFixture(), { q: 'work', epic: 'epic' }).map((i) => i.id),
    ['d', 'e'],
  );
});

test('filtering does not change derivation: a filtered-out blocker still blocks', () => {
  const blocker = issue({ id: 'ou-2', status: 'open', title: 'Blocker task' });
  const blockedIssue = issue({
    id: 'ou-1',
    title: 'Waiting task',
    status: 'open',
    dependencies: [{ issue_id: 'ou-1', depends_on_id: 'ou-2', type: 'blocks' }],
  });
  const issues = [blocker, blockedIssue];
  const filtered = filterIssues(issues, { q: 'waiting' });
  assert.deepEqual(filtered.map((i) => i.id), ['ou-1']);
  assert.equal(isBlocked(blockedIssue, byIdOf(issues)), true);
  assert.equal(columnOf(blockedIssue, byIdOf(issues)), 'blocked');
});
