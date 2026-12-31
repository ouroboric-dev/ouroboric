import { test } from 'node:test';
import assert from 'node:assert/strict';
import { needsYou } from '../js/model.mjs';

function issue(overrides = {}) {
  return { id: 'ou-1', title: 'First issue', status: 'open', ...overrides };
}

function byIdOf(issues) {
  return new Map(issues.map((i) => [i.id, i]));
}

test('a needs-human open item is flagged', () => {
  const flaggedIssue = issue({ id: 'a', labels: ['needs-human'] });
  const result = needsYou([flaggedIssue], byIdOf([flaggedIssue]));
  assert.deepEqual(result.gates, []);
  assert.deepEqual(result.flagged.map((i) => i.id), ['a']);
});

test('a human-labelled item is flagged', () => {
  const flaggedIssue = issue({ id: 'a', labels: ['ui', 'human'] });
  assert.deepEqual(needsYou([flaggedIssue], byIdOf([flaggedIssue])).flagged.map((i) => i.id), ['a']);
});

test('a closed or deferred flagged item is not flagged', () => {
  for (const status of ['closed', 'deferred']) {
    const flaggedIssue = issue({ id: 'a', status, labels: ['needs-human'] });
    assert.deepEqual(needsYou([flaggedIssue], byIdOf([flaggedIssue])), { gates: [], flagged: [] }, status);
  }
});

test('an open human gate is a gate', () => {
  const gate = issue({ id: 'g', issue_type: 'gate', await_type: 'human' });
  assert.deepEqual(needsYou([gate], byIdOf([gate])), { gates: [gate], flagged: [] });
});

test('a blocked human gate is excluded', () => {
  const blocker = issue({ id: 'blocker', status: 'open' });
  const blockedGate = issue({
    id: 'g',
    issue_type: 'gate',
    await_type: 'human',
    dependencies: [{ issue_id: 'g', depends_on_id: 'blocker', type: 'blocks' }],
  });
  const issues = [blocker, blockedGate];
  assert.deepEqual(needsYou(issues, byIdOf(issues)), { gates: [], flagged: [] });

  const statusBlocked = issue({ id: 'g2', issue_type: 'gate', await_type: 'human', status: 'blocked' });
  assert.deepEqual(needsYou([statusBlocked], byIdOf([statusBlocked])), { gates: [], flagged: [] });
});

test('a closed human gate is excluded', () => {
  const gate = issue({ id: 'g', issue_type: 'gate', await_type: 'human', status: 'closed' });
  assert.deepEqual(needsYou([gate], byIdOf([gate])), { gates: [], flagged: [] });
});

test('a non-human gate is excluded', () => {
  const gate = issue({ id: 'g', issue_type: 'gate', await_type: 'gh:pr' });
  assert.deepEqual(needsYou([gate], byIdOf([gate])), { gates: [], flagged: [] });
});

test('gates come before flagged items, each in list order', () => {
  const issues = [
    issue({ id: 'flagged-1', labels: ['needs-human'] }),
    issue({ id: 'gate-1', issue_type: 'gate', await_type: 'human' }),
    issue({ id: 'flagged-2', labels: ['human'] }),
    issue({ id: 'gate-2', issue_type: 'gate', await_type: 'human' }),
    issue({ id: 'plain' }),
  ];
  const result = needsYou(issues, byIdOf(issues));
  assert.deepEqual(result.gates.map((i) => i.id), ['gate-1', 'gate-2']);
  assert.deepEqual(result.flagged.map((i) => i.id), ['flagged-1', 'flagged-2']);
});

test('a gate that is also flagged appears only in gates', () => {
  const gate = issue({ id: 'g', issue_type: 'gate', await_type: 'human', labels: ['needs-human'] });
  const result = needsYou([gate], byIdOf([gate]));
  assert.deepEqual(result.gates.map((i) => i.id), ['g']);
  assert.deepEqual(result.flagged, []);
});

test('needsYou handles empty and missing input', () => {
  assert.deepEqual(needsYou([], new Map()), { gates: [], flagged: [] });
  assert.deepEqual(needsYou(undefined, new Map()), { gates: [], flagged: [] });
  assert.deepEqual(needsYou(null, new Map()), { gates: [], flagged: [] });
});
