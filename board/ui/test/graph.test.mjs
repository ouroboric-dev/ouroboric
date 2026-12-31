import { test } from 'node:test';
import assert from 'node:assert/strict';
import { graphScope, graphLayers } from '../js/model.mjs';
import { graphLayout } from '../js/page.js';

function issue(overrides = {}) {
  return { id: 'ou-1', title: 'First issue', status: 'open', ...overrides };
}

function fixture() {
  return [
    issue({ id: 'epic', issue_type: 'epic' }),
    issue({
      id: 'child',
      parent: 'epic',
      dependencies: [{ issue_id: 'child', depends_on_id: 'outside', type: 'blocks' }],
    }),
    issue({
      id: 'grandchild',
      parent: 'child',
      dependencies: [{ issue_id: 'grandchild', depends_on_id: 'child', type: 'blocks' }],
    }),
    issue({ id: 'outside', status: 'open' }),
    issue({ id: 'unrelated', status: 'open' }),
  ];
}

test('unscoped graphScope returns all nodes and all edges', () => {
  const issues = fixture();
  const { nodes, edges } = graphScope(issues);
  assert.deepEqual(nodes.map((n) => n.id), ['epic', 'child', 'grandchild', 'outside', 'unrelated']);
  assert.deepEqual(
    edges.map((e) => [e.from, e.to, e.type]).sort(),
    [['child', 'grandchild', 'blocks'], ['outside', 'child', 'blocks']],
  );
});

test('unscoped graphScope handles issues without a dependencies field', () => {
  const { nodes, edges } = graphScope([issue({ id: 'a' }), issue({ id: 'b' })]);
  assert.equal(nodes.length, 2);
  assert.deepEqual(edges, []);
});

test('epic-scoped graphScope includes descendants and one outside neighbour only', () => {
  const { nodes, edges } = graphScope(fixture(), 'epic');
  assert.deepEqual(nodes.map((n) => n.id).sort(), ['child', 'epic', 'grandchild', 'outside']);
  assert.deepEqual(
    edges.map((e) => [e.from, e.to, e.type]).sort(),
    [['child', 'grandchild', 'blocks'], ['outside', 'child', 'blocks']],
  );
});

test('epic-scoped graphScope includes an outside issue that depends on the subtree', () => {
  const issues = fixture();
  issues.find((i) => i.id === 'outside').dependencies = [
    { issue_id: 'outside', depends_on_id: 'child', type: 'blocks' },
  ];
  const { nodes, edges } = graphScope(issues, 'epic');
  assert.ok(nodes.some((n) => n.id === 'outside'));
  assert.ok(edges.some((e) => e.from === 'child' && e.to === 'outside' && e.type === 'blocks'));
  assert.ok(!nodes.some((n) => n.id === 'unrelated'));
});

test('epic-scoped graphScope drops edges to issues outside the visible set', () => {
  const issues = fixture();
  // A dependency record naming a missing issue must not leak an edge
  // into the scoped view (neither end is visible).
  issues.find((i) => i.id === 'child').dependencies.push(
    { issue_id: 'child', depends_on_id: 'missing', type: 'blocks' },
  );
  const { nodes, edges } = graphScope(issues, 'epic');
  assert.ok(!nodes.some((n) => n.id === 'missing'));
  assert.ok(!edges.some((e) => e.from === 'missing' || e.to === 'missing'));
});

test('graphLayers puts a prerequisite at layer 0 and its dependent at layer 1', () => {
  const layers = graphLayers(
    [issue({ id: 'prereq' }), issue({ id: 'dependent' })],
    [{ from: 'prereq', to: 'dependent', type: 'blocks' }],
  );
  assert.equal(layers.get('prereq'), 0);
  assert.equal(layers.get('dependent'), 1);
});

test('graphLayers follows the longest path and ignores non-blocking edges', () => {
  const layers = graphLayers(
    ['a', 'b', 'c', 'd'],
    [
      { from: 'a', to: 'b', type: 'blocks' },
      { from: 'b', to: 'c', type: 'blocks' },
      { from: 'a', to: 'c', type: 'related' },
      { from: 'a', to: 'd', type: 'waits-for' },
    ],
  );
  assert.equal(layers.get('a'), 0);
  assert.equal(layers.get('b'), 1);
  assert.equal(layers.get('c'), 2);
  assert.equal(layers.get('d'), 1);
});

test('graphLayout places prerequisites left of dependents, deterministically', () => {
  const issues = [
    issue({ id: 'prereq', status: 'closed' }),
    issue({ id: 'dependent', dependencies: [{ depends_on_id: 'prereq', type: 'blocks' }] }),
    issue({ id: 'alone' }),
  ];
  const first = graphLayout(issues);
  const second = graphLayout(issues);
  assert.deepEqual(first, second);
  const byId = new Map(first.nodes.map((n) => [n.id, n]));
  assert.ok(byId.get('prereq').x < byId.get('dependent').x);
  assert.equal(byId.get('prereq').layer, 0);
  assert.equal(byId.get('dependent').layer, 1);
  assert.deepEqual(first.edges, [
    { from: 'prereq', to: 'dependent', type: 'blocks', x1: byId.get('prereq').x, y1: byId.get('prereq').y, x2: byId.get('dependent').x, y2: byId.get('dependent').y },
  ]);
});

test('graphLayers terminates on a two-node cycle', () => {
  const layers = graphLayers(
    ['a', 'b'],
    [
      { from: 'a', to: 'b', type: 'blocks' },
      { from: 'b', to: 'a', type: 'blocks' },
    ],
  );
  assert.ok(layers instanceof Map);
  assert.equal(layers.size, 2);
  assert.ok(Number.isInteger(layers.get('a')));
  assert.ok(Number.isInteger(layers.get('b')));
});
