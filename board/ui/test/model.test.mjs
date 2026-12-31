import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  COLUMNS,
  blockingDeps,
  isBlocked,
  columnOf,
  descendantsOf,
  epicProgress,
  epicDescendantProgress,
  childrenOf,
  epicTree,
  ancestorChain,
  isOrphan,
  issueDependencies,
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

test('epicDescendantProgress counts grandchildren, not just direct children', () => {
  const issues = [
    issue({ id: 'epic', status: 'open' }),
    issue({ id: 'child-1', parent: 'epic', status: 'closed' }),
    issue({ id: 'child-2', parent: 'epic', status: 'open' }),
    issue({ id: 'grandchild', parent: 'child-1', status: 'closed' }),
    issue({ id: 'great-grandchild', parent: 'grandchild', status: 'open' }),
    issue({ id: 'other', parent: 'elsewhere', status: 'closed' }),
  ];
  assert.deepEqual(epicDescendantProgress('epic', issues), { closed: 2, total: 4 });
  assert.deepEqual(epicDescendantProgress('missing', issues), { closed: 0, total: 0 });
});

test('childrenOf returns direct children sorted by priority then id, missing priority last', () => {
  const issues = [
    issue({ id: 'epic' }),
    issue({ id: 'child-p2', parent: 'epic', priority: 2 }),
    issue({ id: 'child-no-priority', parent: 'epic' }),
    issue({ id: 'child-p0', parent: 'epic', priority: 0 }),
    issue({ id: 'child-p2-b', parent: 'epic', priority: 2 }),
    issue({ id: 'child-p2-a', parent: 'epic', priority: 2 }),
    issue({ id: 'grandchild', parent: 'child-p0', priority: 0 }),
    issue({ id: 'unrelated', parent: 'other', priority: 0 }),
  ];
  assert.deepEqual(
    childrenOf('epic', issues).map((i) => i.id),
    ['child-p0', 'child-p2', 'child-p2-a', 'child-p2-b', 'child-no-priority'],
  );
  assert.deepEqual(childrenOf('missing', issues), []);
});

test('epicTree nests two levels and terminates on a parent cycle', () => {
  const issues = [
    issue({ id: 'epic', title: 'Epic' }),
    issue({ id: 'child-1', parent: 'epic', title: 'Child 1' }),
    issue({ id: 'grandchild', parent: 'child-1', title: 'Grandchild' }),
    issue({ id: 'child-2', parent: 'epic', title: 'Child 2' }),
  ];
  const tree = epicTree('epic', issues);
  assert.equal(tree.issue.id, 'epic');
  assert.deepEqual(tree.children.map((c) => c.issue.id), ['child-1', 'child-2']);
  assert.deepEqual(tree.children[0].children.map((c) => c.issue.id), ['grandchild']);
  assert.deepEqual(tree.children[0].children[0].children, []);
  assert.deepEqual(tree.children[1].children, []);

  const cyclic = [
    issue({ id: 'a', parent: 'c' }),
    issue({ id: 'b', parent: 'a' }),
    issue({ id: 'c', parent: 'b' }),
  ];
  const cyclicTree = epicTree('a', cyclic);
  assert.equal(cyclicTree.issue.id, 'a');
  assert.deepEqual(cyclicTree.children.map((c) => c.issue.id), ['b']);
  assert.deepEqual(cyclicTree.children[0].children.map((c) => c.issue.id), ['c']);
  assert.deepEqual(cyclicTree.children[0].children[0].children, []);
});

test('ancestorChain walks to the root and stops at a missing parent or on a cycle', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic' }),
    issue({ id: 'child', parent: 'epic' }),
    issue({ id: 'grandchild', parent: 'child' }),
    issue({ id: 'orphan-child', parent: 'missing' }),
    issue({ id: 'parentless' }),
  ];
  const byId = byIdOf(issues);
  assert.deepEqual(ancestorChain(byId.get('grandchild'), byId).map((i) => i.id), ['child', 'epic']);
  assert.deepEqual(ancestorChain(byId.get('orphan-child'), byId), []);
  assert.deepEqual(ancestorChain(byId.get('parentless'), byId), []);
  assert.deepEqual(ancestorChain(byId.get('epic'), byId), []);

  const cyclic = [
    issue({ id: 'a', parent: 'c' }),
    issue({ id: 'b', parent: 'a' }),
    issue({ id: 'c', parent: 'b' }),
  ];
  const cyclicById = byIdOf(cyclic);
  assert.deepEqual(ancestorChain(cyclicById.get('a'), cyclicById).map((i) => i.id), ['c', 'b']);
});

test('isOrphan is true only for non-epics with no epic ancestor', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic' }),
    issue({ id: 'child', parent: 'epic' }),
    issue({ id: 'plain-parent' }),
    issue({ id: 'under-plain', parent: 'plain-parent' }),
    issue({ id: 'parentless' }),
    issue({ id: 'missing-parent', parent: 'missing' }),
  ];
  const byId = byIdOf(issues);
  assert.equal(isOrphan(byId.get('child'), byId), false);
  assert.equal(isOrphan(byId.get('epic'), byId), false);
  assert.equal(isOrphan(byId.get('under-plain'), byId), true);
  assert.equal(isOrphan(byId.get('parentless'), byId), true);
  assert.equal(isOrphan(byId.get('missing-parent'), byId), true);
});

test('issueDependencies separates blockers from dependents, excludes parent-child dependents, includes closed blockers', () => {
  const target = issue({
    id: 'ou-1', title: 'Target task', status: 'open',
    dependencies: [
      { issue_id: 'ou-1', depends_on_id: 'ou-blocker', type: 'blocks' },
      { issue_id: 'ou-1', depends_on_id: 'ou-closed', type: 'waits-for' },
      { issue_id: 'ou-1', depends_on_id: 'ou-parent', type: 'parent-child' },
      { issue_id: 'ou-1', depends_on_id: 'ou-related', type: 'related' },
    ],
  });
  const blocker = issue({ id: 'ou-blocker', title: 'Open blocker', status: 'open' });
  const closed = issue({ id: 'ou-closed', title: 'Closed blocker', status: 'closed' });
  const parent = issue({ id: 'ou-parent', title: 'Parent', status: 'open' });
  const related = issue({ id: 'ou-related', title: 'Related', status: 'open' });
  const dependent = issue({
    id: 'ou-2', title: 'Dependent task', status: 'in_progress',
    dependencies: [{ issue_id: 'ou-2', depends_on_id: 'ou-1', type: 'blocks' }],
  });
  const child = issue({
    id: 'ou-3', title: 'Child task', status: 'open',
    dependencies: [{ issue_id: 'ou-3', depends_on_id: 'ou-1', type: 'parent-child' }],
  });
  const issues = [target, blocker, closed, parent, related, dependent, child];
  const { blockers, dependents } = issueDependencies(target, issues);
  assert.deepEqual(blockers, [
    { id: 'ou-blocker', title: 'Open blocker', kind: 'blocks' },
    { id: 'ou-closed', title: 'Closed blocker', kind: 'waits-for' },
  ]);
  assert.deepEqual(dependents, [
    { id: 'ou-2', title: 'Dependent task', kind: 'blocks', status: 'in_progress' },
  ]);
});
