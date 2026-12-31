import { test } from 'node:test';
import assert from 'node:assert/strict';
import { graphScope, graphLayers, liveOnlyBeads, graphNeighborhood, graphDisplayTitle, graphNodeSize, graphChildren } from '../js/model.mjs';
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

test('graphLayers counts parent-child edges for layering', () => {
  const layers = graphLayers(['parent', 'child'], [{ from: 'parent', to: 'child', type: 'parent-child' }]);
  assert.equal(layers.get('parent'), 0);
  assert.equal(layers.get('child'), 1);
});

test('graphDisplayTitle strips parentheticals', () => {
  assert.equal(graphDisplayTitle('Fix the thing (see ou-1) now'), 'Fix the thing  now');
  assert.equal(graphDisplayTitle('Plain title'), 'Plain title');
  assert.equal(graphDisplayTitle(undefined), '');
});

test('graphNodeSize reserves height per title line and for the outside chip', () => {
  assert.deepEqual(graphNodeSize({ title: 'Short' }, false), { width: 170, height: 100 });
  assert.equal(graphNodeSize({ title: 'x'.repeat(33) }, false).height, 82 + 18 * 3);
  assert.equal(graphNodeSize({ title: 'Short' }, true).height, 100 + 24);
});

test('graphChildren returns parent-child children in input order', () => {
  const issues = [
    issue({ id: 'c2', dependencies: [{ depends_on_id: 'p', type: 'parent-child' }] }),
    issue({ id: 'other', dependencies: [{ depends_on_id: 'p', type: 'blocks' }] }),
    issue({ id: 'c1', dependencies: [{ depends_on_id: 'p', type: 'parent-child' }] }),
  ];
  assert.deepEqual(graphChildren('p', issues).map((i) => i.id), ['c2', 'c1']);
});

test('liveOnlyBeads drops closed and unlinked beads, keeps epics and linked work', () => {
  const issues = [
    issue({ id: 'done', status: 'closed' }),
    issue({ id: 'lonely', status: 'open' }),
    issue({ id: 'epic', issue_type: 'epic', status: 'closed' }),
    issue({ id: 'work', status: 'open', dependencies: [{ depends_on_id: 'prereq', type: 'blocks' }] }),
    issue({ id: 'prereq', status: 'open' }),
    issue({ id: 'kid', status: 'open', dependencies: [{ depends_on_id: 'epic', type: 'parent-child' }] }),
  ];
  assert.deepEqual(liveOnlyBeads(issues).map((i) => i.id), ['epic', 'work', 'prereq', 'kid']);
});

test('liveOnlyBeads keeps an always-visible closed bead', () => {
  const issues = [issue({ id: 'epic', issue_type: 'epic', status: 'closed' })];
  assert.deepEqual(liveOnlyBeads(issues, new Set(['epic'])).map((i) => i.id), ['epic']);
});

test('graphNeighborhood walks flow types only and excludes closed beads', () => {
  const issues = [
    issue({ id: 'a', status: 'open' }),
    issue({ id: 'b', status: 'open', dependencies: [{ depends_on_id: 'a', type: 'blocks' }] }),
    issue({ id: 'c', status: 'open', dependencies: [{ depends_on_id: 'b', type: 'parent-child' }] }),
    issue({ id: 'd', status: 'closed', dependencies: [{ depends_on_id: 'b', type: 'blocks' }] }),
    issue({ id: 'e', status: 'open', dependencies: [{ depends_on_id: 'b', type: 'blocks' }] }),
  ];
  const visible = new Set(issues.map((i) => i.id));
  const focus = graphNeighborhood(issues, visible, 'b');
  assert.deepEqual([...focus.all].sort(), ['a', 'b', 'e']);
  assert.equal(focus.up, 1);
  assert.equal(focus.down, 1);
  assert.deepEqual([...focus.edgeIds].sort(), ['b->a:blocks', 'e->b:blocks']);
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
