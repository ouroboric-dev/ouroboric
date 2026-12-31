import { test } from 'node:test';
import assert from 'node:assert/strict';
import { REFRESH_INTERVAL_MS, cardModel, depKindLabel, displayStatus, drawerStatusOptions, effectiveStatus, groupByColumn, issueShowFailureMessage, mergeEmptyRails, parseIssueHash, priorityLabel, relativeTime, statusFilterOptions, statusLabel, statusTone, syncFilterValue, typeLabel, viewControls, graphViewKey } from '../js/page.js';

function issue(overrides = {}) {
  return { id: 'ou-1', title: 'First issue', status: 'open', ...overrides };
}

function byIdOf(issues) {
  return new Map(issues.map((i) => [i.id, i]));
}

test('cardModel on a bare issue has no counts and no epic progress', () => {
  const model = cardModel(issue(), new Map());
  assert.equal(model.id, 'ou-1');
  assert.equal(model.title, 'First issue');
  assert.equal(model.type, undefined);
  assert.equal(model.priority, undefined);
  assert.equal(model.assignee, undefined);
  assert.equal(model.labels, undefined);
  assert.equal(model.dependencyCount, undefined);
  assert.equal(model.dependentCount, undefined);
  assert.equal('epicProgress' in model, false);
});

test('cardModel passes counts and fields through when present', () => {
  const model = cardModel(
    issue({
      issue_type: 'bug',
      priority: 1,
      assignee: 'someone',
      labels: ['ui'],
      dependency_count: 2,
      dependent_count: 0,
    }),
    new Map(),
  );
  assert.equal(model.type, 'bug');
  assert.equal(model.priority, 1);
  assert.equal(model.assignee, 'someone');
  assert.deepEqual(model.labels, ['ui']);
  assert.equal(model.dependencyCount, 2);
  assert.equal(model.dependentCount, 0);
});

test('cardModel computes epic progress from children in byId', () => {
  const epic = issue({ id: 'epic', issue_type: 'epic', status: 'open' });
  const children = [
    issue({ id: 'c1', parent: 'epic', status: 'closed' }),
    issue({ id: 'c2', parent: 'epic', status: 'closed' }),
    issue({ id: 'c3', parent: 'epic', status: 'open' }),
    issue({ id: 'other', parent: 'elsewhere', status: 'closed' }),
  ];
  const byId = byIdOf([epic, ...children]);
  assert.deepEqual(cardModel(epic, byId).epicProgress, { closed: 2, total: 3 });
});

test('cardModel has no epic progress for an epic without children or a non-epic', () => {
  assert.equal('epicProgress' in cardModel(issue({ id: 'epic', issue_type: 'epic' }), new Map()), false);
  const child = issue({ id: 'c1', parent: 'epic', status: 'closed' });
  const byId = byIdOf([issue({ id: 'epic', issue_type: 'epic' }), child]);
  assert.equal('epicProgress' in cardModel(issue({ id: 'task', issue_type: 'task', parent: 'epic' }), byId), false);
});

test('cardModel passes the parent id through when present', () => {
  assert.equal(cardModel(issue({ parent: 'epic-1' }), new Map()).parent, 'epic-1');
  assert.equal('parent' in cardModel(issue(), new Map()), false);
});

test('the periodic refresh interval is 60 seconds', () => {
  assert.equal(REFRESH_INTERVAL_MS, 60_000);
});

test('statusLabel renders human status words and falls back to the raw value', () => {
  assert.equal(statusLabel('in_progress'), 'In progress');
  assert.equal(statusLabel('open'), 'Open');
  assert.equal(statusLabel('closed'), 'Closed');
  assert.equal(statusLabel('weird-status'), 'weird-status');
  assert.equal(statusLabel(undefined), '');
});

test('graphViewKey changes with scope, liveOnly or the node bounds, not with node order', () => {
  const nodes = [{ x: 0, y: 0, width: 170, height: 100 }, { x: 270, y: 0, width: 170, height: 100 }];
  const base = graphViewKey(nodes, { scope: '', liveOnly: false });
  assert.equal(graphViewKey([...nodes].reverse(), { scope: '', liveOnly: false }), base);
  assert.notEqual(graphViewKey(nodes, { scope: 'ou-1', liveOnly: false }), base);
  assert.notEqual(graphViewKey(nodes, { scope: '', liveOnly: true }), base);
  assert.notEqual(graphViewKey(nodes.slice(0, 1), { scope: '', liveOnly: false }), base);
});

test('depKindLabel renders human dependency kinds', () => {
  assert.equal(depKindLabel('blocks'), 'Blocked by');
  assert.equal(depKindLabel('parent-child'), 'Child of');
  assert.equal(depKindLabel('unknown-kind'), 'unknown-kind');
  assert.equal(depKindLabel(undefined), 'Depends on');
});

test('relativeTime renders recent dates in words', () => {
  assert.equal(relativeTime(new Date().toISOString()), 'today');
  assert.equal(relativeTime(new Date(Date.now() - 86_400_000).toISOString()), 'yesterday');
  assert.equal(relativeTime(new Date(Date.now() - 5 * 86_400_000).toISOString()), '5 days ago');
  assert.equal(relativeTime('not-a-date'), 'not-a-date');
});

test('mergeEmptyRails merges two or more empty side rails into one Other', () => {
  const groups = new Map([
    ['backlog', []], ['pinned', []], ['ready', [{ id: 'r' }]], ['blocked', []],
    ['in_progress', [{ id: 'w' }]], ['review', []], ['unknown', []], ['done', [{ id: 'd' }]],
  ]);
  assert.deepEqual([...mergeEmptyRails(groups).keys()],
    ['other', 'ready', 'blocked', 'in_progress', 'review', 'done']);
});

test('mergeEmptyRails keeps a single empty side rail and non-empty side rails', () => {
  const groups = new Map([
    ['backlog', [{ id: 'b' }]], ['pinned', []], ['ready', [{ id: 'r' }]], ['blocked', []],
    ['in_progress', []], ['review', []], ['unknown', [{ id: 'u' }]], ['done', []],
  ]);
  assert.deepEqual([...mergeEmptyRails(groups).keys()],
    ['backlog', 'pinned', 'ready', 'blocked', 'in_progress', 'review', 'unknown', 'done']);
});

test('typeLabel capitalises known types and passes others through', () => {
  assert.equal(typeLabel('epic'), 'Epic');
  assert.equal(typeLabel('task'), 'Task');
  assert.equal(typeLabel('story'), 'Story');
  assert.equal(typeLabel('weird-kind'), 'weird-kind');
  assert.equal(typeLabel(undefined), undefined);
});

test('displayStatus speaks one vocabulary on read surfaces', () => {
  assert.equal(displayStatus('open'), 'Ready');
  assert.equal(displayStatus('ready'), 'Ready');
  assert.equal(displayStatus('in_progress'), 'In progress');
  assert.equal(displayStatus('hooked'), 'In progress');
  assert.equal(displayStatus('review'), 'In review');
  assert.equal(displayStatus('closed'), 'Done');
  assert.equal(displayStatus('blocked'), 'Blocked');
  assert.equal(displayStatus('deferred'), 'Backlog');
  assert.equal(displayStatus('pinned'), 'Pinned');
  assert.equal(displayStatus('triaged'), 'triaged');
});

test('statusFilterOptions group raw values under one display word', () => {
  assert.deepEqual(statusFilterOptions(['open', 'ready', 'in_progress', 'hooked', 'closed']), [
    { value: 'Ready', text: 'Ready' },
    { value: 'In progress', text: 'In progress' },
    { value: 'Done', text: 'Done' },
  ]);
  assert.deepEqual(statusFilterOptions(['open']), [{ value: 'Ready', text: 'Ready' }]);
});

test('priorityLabel spells the priority out', () => {
  assert.equal(priorityLabel(0), 'P0 · urgent');
  assert.equal(priorityLabel(2), 'P2 · medium');
  assert.equal(priorityLabel(4), 'P4 · lowest');
  assert.equal(priorityLabel(9), 'P9');
});

test('viewControls shows only the current view controls in the top bar', () => {
  assert.deepEqual(viewControls('board'), { board: true, graph: false });
  assert.deepEqual(viewControls('graph'), { board: false, graph: true });
  assert.deepEqual(viewControls('needs-you'), { board: false, graph: false });
  assert.deepEqual(viewControls('epics'), { board: false, graph: false });
  assert.deepEqual(viewControls('unknown'), { board: true, graph: false });
});

test('syncFilterValue keeps a current value still present and clears a stale one', () => {
  assert.equal(syncFilterValue(['open', 'closed'], 'closed'), 'closed');
  assert.equal(syncFilterValue(['open'], 'closed'), '');
  assert.equal(syncFilterValue(['open'], ''), '');
  assert.equal(syncFilterValue([], 'open'), '');
});

test('drawerStatusOptions prepends an unknown or closed status as a display-only option', () => {
  assert.deepEqual(drawerStatusOptions('closed').map((entry) => [entry.value, entry.displayOnly]), [
    ['closed', true], ['open', false], ['in_progress', false], ['deferred', false], ['pinned', false], ['review', false],
  ]);
  assert.deepEqual(drawerStatusOptions('triaged').map((entry) => entry.value), ['triaged', 'open', 'in_progress', 'deferred', 'pinned', 'review']);
  assert.equal(drawerStatusOptions('triaged')[0].displayOnly, true);
  assert.deepEqual(drawerStatusOptions('blocked').map((entry) => [entry.value, entry.displayOnly])[0], ['blocked', true]);
  // One Ready option writes `open`; a stored `ready` is the same Ready.
  // One In progress option writes `in_progress`; a stored `hooked`
  // shows display-only and selects it.
  assert.deepEqual(drawerStatusOptions('open').map((entry) => entry.value), ['open', 'in_progress', 'deferred', 'pinned', 'review']);
  assert.deepEqual(drawerStatusOptions('ready').map((entry) => entry.value), ['open', 'in_progress', 'deferred', 'pinned', 'review']);
  assert.equal(drawerStatusOptions('hooked')[0].displayOnly, true);
  assert.deepEqual(drawerStatusOptions(undefined).map((entry) => entry.value), ['open', 'in_progress', 'deferred', 'pinned', 'review']);
  assert.equal(drawerStatusOptions('open')[0].label, 'Ready');
});

test('groupByColumn orders columns and inserts unknown statuses between review and blocked', () => {
  const blocker = issue({ id: 'blocker', status: 'open' });
  const issues = [
    issue({ id: 'backlog', status: 'deferred' }),
    issue({ id: 'pinned', status: 'pinned' }),
    issue({ id: 'ready', status: 'open' }),
    issue({ id: 'in-progress', status: 'in_progress' }),
    issue({ id: 'review', status: 'review' }),
    issue({ id: 'triaged', status: 'triaged' }),
    issue({ id: 'blocked', status: 'open', dependencies: [{ issue_id: 'blocked', depends_on_id: 'blocker', type: 'blocks' }] }),
    issue({ id: 'done', status: 'closed' }),
    blocker,
  ];
  const groups = groupByColumn(issues, byIdOf(issues));
  assert.deepEqual(
    [...groups.keys()],
    ['backlog', 'pinned', 'ready', 'blocked', 'in_progress', 'review', 'status:triaged', 'done'],
  );
  assert.deepEqual(groups.get('ready').map((i) => i.id), ['ready', 'blocker']);
  assert.deepEqual(groups.get('blocked').map((i) => i.id), ['blocked']);
  assert.deepEqual(groups.get('status:triaged').map((i) => i.id), ['triaged']);
});

test('groupByColumn includes every column even when empty', () => {
  const groups = groupByColumn([], new Map());
  assert.deepEqual(
    [...groups.keys()],
    ['backlog', 'pinned', 'ready', 'blocked', 'in_progress', 'review', 'done'],
  );
  for (const column of groups.values()) assert.deepEqual(column, []);
});

test('a derived-blocked card resolves to the blocked tone, not its raw status tone', () => {
  const blocker = issue({ id: 'blocker', status: 'open' });
  const blocked = issue({
    id: 'waiting',
    status: 'open',
    dependencies: [{ issue_id: 'waiting', depends_on_id: 'blocker', type: 'blocks' }],
  });
  const byId = byIdOf([blocker, blocked]);
  assert.equal(statusTone(blocked.status), 'muted');
  assert.equal(effectiveStatus(blocked, byId), 'blocked');
  assert.equal(statusTone(effectiveStatus(blocked, byId)), 'warn');
  // A raw blocked status and an unblocked issue keep their own status.
  assert.equal(effectiveStatus(issue({ status: 'blocked' }), byId), 'blocked');
  assert.equal(effectiveStatus(blocker, byId), 'open');
  assert.equal(effectiveStatus(issue({ status: 'closed' }), byId), 'closed');
});

test('parseIssueHash extracts the issue id from an issue hash only', () => {
  assert.equal(parseIssueHash('#/issue/ou-9s6.6'), 'ou-9s6.6');
  assert.equal(parseIssueHash('#/issue/ou-1'), 'ou-1');
  assert.equal(parseIssueHash('#/issue/'), null);
  assert.equal(parseIssueHash('#'), null);
  assert.equal(parseIssueHash(''), null);
  assert.equal(parseIssueHash('#/graph'), null);
  assert.equal(parseIssueHash('#/issue/ou-1?x=1'), null);
  assert.equal(parseIssueHash('#/issue/ou-1#extra'), null);
  assert.equal(parseIssueHash(undefined), null);
});

test('issueShowFailureMessage reads 404 and 422 as not-found', () => {
  assert.equal(issueShowFailureMessage(404, 'ou-1'), 'Issue not found: ou-1');
  assert.equal(issueShowFailureMessage(422, 'ou-1'), 'Issue not found: ou-1');
  assert.equal(issueShowFailureMessage(500, 'ou-1'), 'Could not load this issue');
  assert.equal(issueShowFailureMessage(undefined, 'ou-1'), 'Could not load this issue');
});

test('statusTone uses the pinned mapping and never crit', () => {
  assert.equal(statusTone('closed'), 'ok');
  assert.equal(statusTone('blocked'), 'warn');
  for (const status of ['in_progress', 'hooked', 'review']) {
    assert.equal(statusTone(status), 'accent', status);
  }
  for (const status of ['open', 'ready', 'deferred', 'pinned', 'triaged', 'unknown']) {
    assert.equal(statusTone(status), 'muted', status);
  }
  assert.notEqual(statusTone('blocked'), 'crit');
});
