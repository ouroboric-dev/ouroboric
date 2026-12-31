import { test } from 'node:test';
import assert from 'node:assert/strict';
import { graphScope, graphLayers, liveOnlyBeads, graphNeighborhood, graphDisplayTitle, graphNodeSize, graphChildren, graphLayout } from '../js/model.mjs';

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

test('scoped graphLayout layers prerequisites left of dependents and flags outside nodes', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic' }),
    issue({ id: 'child', parent: 'epic', dependencies: [{ depends_on_id: 'epic', type: 'parent-child' }, { depends_on_id: 'outside', type: 'blocks' }] }),
    issue({ id: 'outside', status: 'open' }),
  ];
  const layout = graphLayout(issues, { epicId: 'epic' });
  const byId = new Map(layout.nodes.map((n) => [n.id, n]));
  assert.equal(layout.considered, 3);
  assert.equal(layout.hidden, 0);
  assert.equal(byId.get('epic').outside, false);
  assert.equal(byId.get('outside').outside, true);
  assert.ok(byId.get('outside').x < byId.get('child').x);
  assert.equal(byId.get('epic').layer, 0);
  assert.equal(byId.get('child').layer, 1);
  const edge = layout.edges.find((e) => e.from === 'outside' && e.to === 'child');
  assert.equal(edge.kind, 'blocking');
  assert.equal(edge.x1, byId.get('outside').x + byId.get('outside').width);
  assert.equal(edge.x2, byId.get('child').x);
  assert.equal(edge.y1, byId.get('outside').y + byId.get('outside').height / 2);
});

test('scoped graphLayout with liveOnly hides closed and unlinked nodes', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic', status: 'closed' }),
    issue({ id: 'work', parent: 'epic', status: 'open', dependencies: [{ depends_on_id: 'prereq', type: 'blocks' }] }),
    issue({ id: 'prereq', status: 'open' }),
    issue({ id: 'lonely', parent: 'epic', status: 'open' }),
  ];
  const layout = graphLayout(issues, { epicId: 'epic', liveOnly: true });
  assert.deepEqual(layout.nodes.map((n) => n.id).sort(), ['epic', 'prereq', 'work']);
  assert.equal(layout.considered, 4);
  assert.equal(layout.hidden, 1);
});

test('unscoped graphLayout puts epics in columns and wraps loose beads in a grid', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic' }),
    issue({ id: 'child', dependencies: [{ depends_on_id: 'epic', type: 'parent-child' }] }),
    issue({ id: 'loose1', status: 'open' }),
    issue({ id: 'loose2', status: 'open' }),
  ];
  const first = graphLayout(issues);
  const second = graphLayout(issues);
  assert.deepEqual(first, second);
  const byId = new Map(first.nodes.map((n) => [n.id, n]));
  assert.equal(byId.get('epic').x, 0);
  assert.equal(byId.get('child').x, 0);
  assert.ok(byId.get('child').y > byId.get('epic').y + byId.get('epic').height);
  assert.equal(byId.get('loose1').x, 250);
  assert.equal(byId.get('loose2').x, 250);
  assert.ok(byId.get('loose2').y > byId.get('loose1').y);
  const edge = first.edges.find((e) => e.from === 'epic' && e.to === 'child');
  assert.equal(edge.kind, 'other');
  assert.equal(edge.y1, byId.get('child').y + byId.get('child').height);
  assert.equal(edge.y2, byId.get('epic').y);
});

test('graphLayout falls back to unscoped when the scope id is not an epic', () => {
  const layout = graphLayout([issue({ id: 'a' }), issue({ id: 'b' })], { epicId: 'nope' });
  assert.equal(layout.nodes.length, 2);
});

test('graphLayout terminates on a parent-child cycle', () => {
  const issues = [
    issue({ id: 'a', dependencies: [{ depends_on_id: 'b', type: 'parent-child' }] }),
    issue({ id: 'b', dependencies: [{ depends_on_id: 'a', type: 'parent-child' }] }),
  ];
  const layout = graphLayout(issues, { epicId: 'a' });
  assert.equal(layout.nodes.length, 2);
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

test('graphNodeSize reserves height per title line, the meta line and the outside chip', () => {
  assert.deepEqual(graphNodeSize({ title: 'Short' }, false), { width: 170, height: 118 });
  assert.equal(graphNodeSize({ title: 'x'.repeat(33) }, false).height, 100 + 18 * 3);
  assert.equal(graphNodeSize({ title: 'Short' }, true).height, 118 + 24);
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

test('graphNeighborhood walks blocking and parent-child chains, including closed beads', () => {
  const issues = [
    issue({ id: 'a', status: 'open' }),
    issue({ id: 'b', status: 'open', dependencies: [{ depends_on_id: 'a', type: 'blocks' }] }),
    issue({ id: 'c', status: 'open', dependencies: [{ depends_on_id: 'b', type: 'parent-child' }] }),
    issue({ id: 'd', status: 'closed', dependencies: [{ depends_on_id: 'b', type: 'blocks' }] }),
    issue({ id: 'e', status: 'open', dependencies: [{ depends_on_id: 'b', type: 'blocks' }] }),
    issue({ id: 'rel', status: 'open', dependencies: [{ depends_on_id: 'b', type: 'related' }] }),
  ];
  const visible = new Set(issues.map((i) => i.id));
  const focus = graphNeighborhood(issues, visible, 'b');
  assert.deepEqual([...focus.all].sort(), ['a', 'b', 'c', 'd', 'e']);
  assert.equal(focus.up, 1);
  assert.equal(focus.down, 3);
  assert.deepEqual(
    [...focus.edgeIds].sort(),
    ['b->a:blocks', 'c->b:parent-child', 'd->b:blocks', 'e->b:blocks'],
  );
});

test('graphNeighborhood lights a closed epic and its parent-child chain', () => {
  const issues = [
    issue({ id: 'epic', issue_type: 'epic', status: 'closed' }),
    issue({ id: 'kid', status: 'open', dependencies: [{ depends_on_id: 'epic', type: 'parent-child' }] }),
    issue({ id: 'grand', status: 'closed', dependencies: [{ depends_on_id: 'kid', type: 'parent-child' }] }),
  ];
  const visible = new Set(issues.map((i) => i.id));
  const focus = graphNeighborhood(issues, visible, 'epic');
  assert.deepEqual([...focus.all].sort(), ['epic', 'grand', 'kid']);
  assert.equal(focus.up, 0);
  assert.equal(focus.down, 2);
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
