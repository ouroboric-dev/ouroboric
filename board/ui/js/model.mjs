// Pure model for the board UI: columns, Blocked derivation, epic
// filter/progress and client-side filtering. No DOM, no fetch.
// Consumes raw `bd list --json` arrays; only `id`, `title` and
// `status` are guaranteed, so every other field is read defensively.

export const COLUMNS = Object.freeze([
  Object.freeze({ id: 'backlog', name: 'Backlog', droppable: true, dropStatus: 'deferred' }),
  Object.freeze({ id: 'pinned', name: 'Pinned', droppable: true, dropStatus: 'pinned' }),
  Object.freeze({ id: 'ready', name: 'Ready', droppable: true, dropStatus: 'open' }),
  Object.freeze({ id: 'blocked', name: 'Blocked', droppable: false }),
  Object.freeze({ id: 'in_progress', name: 'In progress', droppable: true, dropStatus: 'in_progress' }),
  Object.freeze({ id: 'review', name: 'In review', droppable: true, dropStatus: 'review' }),
  Object.freeze({ id: 'unknown', name: 'Unknown', droppable: false }),
  Object.freeze({ id: 'done', name: 'Done', droppable: true }),
]);

const BLOCKING_TYPES = new Set(['blocks', 'conditional-blocks', 'waits-for']);
const LAYERING_TYPES = new Set([...BLOCKING_TYPES, 'parent-child']);

// The one vocabulary read surfaces use, matching the column heads:
// open and ready are the same Ready column, closed is Done. The
// status filter compares display words, so one Ready option covers
// both raw values.
export const DISPLAY_STATUSES = Object.freeze({
  open: 'Ready', ready: 'Ready', in_progress: 'In progress', hooked: 'In progress',
  review: 'In review', closed: 'Done', blocked: 'Blocked',
  deferred: 'Backlog', pinned: 'Pinned',
});

export function displayStatus(status) {
  if (status === undefined || status === null || status === '') return '';
  return DISPLAY_STATUSES[status] ?? String(status);
}

export function blockingDeps(issue, byId) {
  if (!issue || !Array.isArray(issue.dependencies)) return [];
  const result = [];
  for (const dep of issue.dependencies) {
    if (!dep || !BLOCKING_TYPES.has(dep.type)) continue;
    const targetId = dep.depends_on_id ?? dep.depends_on;
    if (targetId === undefined || targetId === null) continue;
    const target = byId instanceof Map ? byId.get(targetId) : undefined;
    // A target absent from byId counts as not closed.
    if (target && target.status === 'closed') continue;
    result.push(targetId);
  }
  return result;
}

export function isBlocked(issue, byId) {
  if (!issue) return false;
  if (issue.status === 'blocked') return true;
  if (issue.status === 'open') return blockingDeps(issue, byId).length > 0;
  return false;
}

export function columnOf(issue, byId) {
  const status = issue ? issue.status : undefined;
  if (status === 'deferred') return 'backlog';
  if (status === 'pinned') return 'pinned';
  if (status === 'ready' || (status === 'open' && !isBlocked(issue, byId))) return 'ready';
  if (status === 'in_progress' || status === 'hooked') return 'in_progress';
  if (status === 'review') return 'review';
  if (status === 'closed') return 'done';
  if (isBlocked(issue, byId)) return 'blocked';
  return `status:${status}`;
}

export function descendantsOf(epicId, issues) {
  const childrenByParent = new Map();
  for (const issue of issues ?? []) {
    if (!issue || issue.parent === undefined || issue.parent === null) continue;
    const siblings = childrenByParent.get(issue.parent);
    if (siblings) siblings.push(issue.id);
    else childrenByParent.set(issue.parent, [issue.id]);
  }
  const result = new Set();
  const visited = new Set([epicId]);
  const queue = [...(childrenByParent.get(epicId) ?? [])];
  while (queue.length > 0) {
    const id = queue.shift();
    if (visited.has(id)) continue;
    visited.add(id);
    result.add(id);
    queue.push(...(childrenByParent.get(id) ?? []));
  }
  return result;
}

export function epicProgress(epicId, issues) {
  let closed = 0;
  let total = 0;
  for (const issue of issues ?? []) {
    if (!issue || issue.parent !== epicId) continue;
    total += 1;
    if (issue.status === 'closed') closed += 1;
  }
  return { closed, total };
}

export function epicDescendantProgress(epicId, issues) {
  const list = (issues ?? []).filter(Boolean);
  const descendants = descendantsOf(epicId, list);
  let closed = 0;
  let total = 0;
  for (const issue of list) {
    if (!descendants.has(issue.id)) continue;
    total += 1;
    if (issue.status === 'closed') closed += 1;
  }
  return { closed, total };
}

function byPriorityThenIdMissingLast(a, b) {
  const aMissing = a.priority === undefined || a.priority === null;
  const bMissing = b.priority === undefined || b.priority === null;
  if (aMissing !== bMissing) return aMissing ? 1 : -1;
  if (!aMissing) {
    const priority = a.priority - b.priority;
    if (priority !== 0) return priority;
  }
  const aId = String(a.id);
  const bId = String(b.id);
  return aId < bId ? -1 : aId > bId ? 1 : 0;
}

export function childrenOf(parentId, issues) {
  return (issues ?? []).filter((issue) => issue && issue.parent === parentId)
    .sort(byPriorityThenIdMissingLast);
}

export function epicTree(epicId, issues) {
  const list = (issues ?? []).filter(Boolean);
  const root = list.find((issue) => issue.id === epicId);
  const visited = new Set([epicId]);
  const build = (id) => {
    const children = [];
    for (const child of childrenOf(id, list)) {
      if (visited.has(child.id)) continue;
      visited.add(child.id);
      children.push({ issue: child, children: build(child.id) });
    }
    return children;
  };
  return { issue: root, children: root ? build(epicId) : [] };
}

function lookupById(byId, id) {
  if (!byId) return undefined;
  if (byId instanceof Map) return byId.get(id);
  if (typeof byId === 'object') return byId[id];
  return undefined;
}

export function ancestorChain(issue, byId) {
  const chain = [];
  if (!issue) return chain;
  const visited = new Set([issue.id]);
  let current = issue;
  while (current && current.parent !== undefined && current.parent !== null) {
    if (visited.has(current.parent)) break;
    const parent = lookupById(byId, current.parent);
    if (!parent) break;
    visited.add(parent.id);
    chain.push(parent);
    current = parent;
  }
  return chain;
}

export function isOrphan(issue, byId) {
  if (!issue || isEpic(issue)) return false;
  return !ancestorChain(issue, byId).some(isEpic);
}

export function issueDependencies(issue, issues) {
  const list = (issues ?? []).filter(Boolean);
  const byId = new Map(list.map((item) => [item.id, item]));
  const byIdAndKind = (a, b) => {
    if (a.id !== b.id) return a.id < b.id ? -1 : 1;
    return a.kind < b.kind ? -1 : a.kind > b.kind ? 1 : 0;
  };
  const blockers = [];
  const blockerSeen = new Set();
  for (const dep of depRecords(issue)) {
    if (!BLOCKING_TYPES.has(dep.type)) continue;
    const key = `${dep.dependsOnId}\0${String(dep.type)}`;
    if (blockerSeen.has(key)) continue;
    blockerSeen.add(key);
    blockers.push({ id: dep.dependsOnId, title: byId.get(dep.dependsOnId)?.title, kind: dep.type });
  }
  blockers.sort(byIdAndKind);
  const dependents = [];
  const dependentSeen = new Set();
  for (const other of list) {
    if (!issue || other.id === issue.id) continue;
    for (const dep of depRecords(other)) {
      if (dep.dependsOnId !== issue.id || dep.type === 'parent-child') continue;
      const key = `${other.id}\0${String(dep.type)}`;
      if (dependentSeen.has(key)) continue;
      dependentSeen.add(key);
      dependents.push({ id: other.id, title: other.title, kind: dep.type, status: other.status });
    }
  }
  dependents.sort(byIdAndKind);
  return { blockers, dependents };
}

// The Needs You inbox, derived from the unfiltered list: human gates
// first, then flagged items. Blocked derivation goes through `isBlocked`
// against `byId`, so a missing or cyclic dependency graph never crashes
// the selection.
export function needsYou(issues, byId) {
  const gates = [];
  const flagged = [];
  const gateIds = new Set();
  for (const issue of issues ?? []) {
    if (!issue) continue;
    if ((issue.issue_type ?? issue.type) === 'gate' && issue.await_type === 'human'
        && issue.status !== 'closed' && !isBlocked(issue, byId)) {
      gates.push(issue);
      gateIds.add(issue.id);
    }
    const labels = Array.isArray(issue.labels) ? issue.labels : [];
    if (gateIds.has(issue.id)) continue;
    if ((labels.includes('needs-human') || labels.includes('human'))
        && issue.status !== 'closed' && issue.status !== 'deferred') {
      flagged.push(issue);
    }
  }
  return { gates, flagged };
}

// All dependency records of one issue, normalised to edges. The edge
// runs from the prerequisite (the issue depended on) to the dependent
// (the issue holding the record), so a source node — one with no
// incoming blocking edges — is a prerequisite. Both record shapes are
// accepted: the list's flat `depends_on_id` / `type` and the show
// record's `id` / `dependency_type`.
function dependencyEdges(issue) {
  if (!issue || !Array.isArray(issue.dependencies)) return [];
  const edges = [];
  const seen = new Set();
  for (const dep of issue.dependencies) {
    if (!dep || typeof dep !== 'object') continue;
    const type = dep.type ?? dep.dependency_type;
    const prerequisite = dep.depends_on_id ?? dep.id;
    const dependent = issue.id ?? dep.issue_id;
    if (prerequisite === undefined || prerequisite === null || prerequisite === '') continue;
    if (dependent === undefined || dependent === null || dependent === '') continue;
    const key = `${prerequisite}\0${dependent}\0${String(type)}`;
    if (seen.has(key)) continue;
    seen.add(key);
    edges.push({ from: prerequisite, to: dependent, type });
  }
  return edges;
}

// Normalised dependency records for one issue: `{ dependsOnId, type }`
// from either record shape (`depends_on_id` / `type` or `id` /
// `dependency_type`), skipping records without an id.
function depRecords(issue) {
  if (!issue || !Array.isArray(issue.dependencies)) return [];
  const records = [];
  for (const dep of issue.dependencies) {
    if (!dep || typeof dep !== 'object') continue;
    const dependsOnId = dep.depends_on_id ?? dep.id;
    if (dependsOnId === undefined || dependsOnId === null || dependsOnId === '') continue;
    records.push({ dependsOnId, type: dep.type ?? dep.dependency_type });
  }
  return records;
}

function isEpic(issue) {
  return (issue?.issue_type ?? issue?.type) === 'epic';
}

export function graphDisplayTitle(title) {
  // Strip parentheticals only, leaving surrounding whitespace untouched.
  return String(title ?? '').replace(/\([^)]*\)/g, '');
}

export function graphNodeSize(issue, outside = false) {
  const lines = Math.max(1, Math.ceil(graphDisplayTitle(issue?.title).length / 16));
  // +18 for the status · type meta line under the title.
  return { width: 170, height: 100 + 18 * lines + (outside ? 24 : 0) };
}

export function graphChildren(parentId, issues) {
  return (issues ?? []).filter((issue) => issue
    && depRecords(issue).some((dep) => dep.dependsOnId === parentId && dep.type === 'parent-child'));
}

export function liveOnlyBeads(issues, alwaysVisible = new Set()) {
  const list = (issues ?? []).filter(Boolean);
  const always = alwaysVisible instanceof Set ? alwaysVisible : new Set(alwaysVisible ?? []);
  // Closed beads drop out unless always-visible; epics stay (the
  // scoped-epic case is covered by alwaysVisible, but a closed epic
  // is kept on its own in the unscoped view too). The kept set is
  // the reference for "live" when linking other beads.
  const live = list.filter((issue) => issue.status !== 'closed' || always.has(issue.id) || isEpic(issue));
  const liveIds = new Set(live.map((issue) => issue.id));
  const linkedByNonParentChild = (issue, other) => depRecords(other)
    .some((dep) => dep.type !== 'parent-child' && dep.dependsOnId === issue.id && liveIds.has(other.id));
  return live.filter((issue) => {
    if (always.has(issue.id) || isEpic(issue)) return true;
    if (depRecords(issue).some((dep) => dep.type !== 'parent-child' && liveIds.has(dep.dependsOnId))) return true;
    if (depRecords(issue).some((dep) => dep.type === 'parent-child' && liveIds.has(dep.dependsOnId))) return true;
    if (live.some((other) => other.id !== issue.id && linkedByNonParentChild(issue, other))) return true;
    return false;
  });
}

export function graphNeighborhood(issues, visibleIds, focusId) {
  const list = (issues ?? []).filter(Boolean);
  const visible = visibleIds instanceof Set ? visibleIds : new Set(visibleIds ?? []);
  const byId = new Map(list.map((issue) => [issue.id, issue]));
  const focus = byId.get(focusId);
  const all = new Set();
  const edgeIds = new Set();
  const upSet = new Set();
  const downSet = new Set();
  if (!focus || !visible.has(focusId)) {
    return { all, up: 0, down: 0, edgeIds };
  }
  // Spotlight follows blocking and parent-child chains over the visible
  // beads, closed ones included: a closed epic's children and an open
  // bead's closed prerequisite are part of the chain the user clicked.
  // Related and discovered-from links stay visible context, not chains.
  const chainTypes = new Set([...BLOCKING_TYPES, 'parent-child']);
  const eligible = (issue) => issue && visible.has(issue.id);
  all.add(focusId);
  // Upstream: follow chain records from a node to its prerequisites.
  const upstreamQueue = [focusId];
  const upstreamSeen = new Set([focusId]);
  for (let head = 0; head < upstreamQueue.length; head += 1) {
    const current = byId.get(upstreamQueue[head]);
    for (const dep of depRecords(current)) {
      if (!chainTypes.has(dep.type)) continue;
      const target = byId.get(dep.dependsOnId);
      if (!eligible(target) || upstreamSeen.has(dep.dependsOnId)) continue;
      upstreamSeen.add(dep.dependsOnId);
      upSet.add(dep.dependsOnId);
      all.add(dep.dependsOnId);
      edgeIds.add(`${current.id}->${dep.dependsOnId}:${dep.type}`);
      upstreamQueue.push(dep.dependsOnId);
    }
  }
  // Downstream: walk issues holding a chain record to the node.
  const downstreamQueue = [focusId];
  const downstreamSeen = new Set([focusId]);
  for (let head = 0; head < downstreamQueue.length; head += 1) {
    const currentId = downstreamQueue[head];
    for (const issue of list) {
      if (!eligible(issue) || downstreamSeen.has(issue.id)) continue;
      for (const dep of depRecords(issue)) {
        if (!chainTypes.has(dep.type) || dep.dependsOnId !== currentId) continue;
        downstreamSeen.add(issue.id);
        downSet.add(issue.id);
        all.add(issue.id);
        edgeIds.add(`${issue.id}->${dep.dependsOnId}:${dep.type}`);
        downstreamQueue.push(issue.id);
        break;
      }
    }
  }
  return { all, up: upSet.size, down: downSet.size, edgeIds };
}

// The read-only graph scope. With no `epicId` every issue is a node
// and every dependency record an edge. With `epicId` the nodes are the
// epic, its descendants and one hop of outside context — issues
// connected to the subtree by a dependency in either direction — and
// only edges whose both ends are visible.
export function graphScope(issues, epicId) {
  const list = (issues ?? []).filter(Boolean);
  if (!present(epicId)) {
    return {
      nodes: [...list],
      edges: list.flatMap(dependencyEdges),
      insideIds: new Set(list.map((issue) => issue.id)),
      outsideIds: new Set(),
    };
  }
  const subtree = new Set([epicId, ...descendantsOf(epicId, list)]);
  const byId = new Map(list.map((issue) => [issue.id, issue]));
  const visible = new Set(subtree);
  for (const issue of list) {
    if (visible.has(issue.id)) continue;
    if (dependencyEdges(issue).some((edge) => subtree.has(edge.from) || subtree.has(edge.to))) {
      visible.add(issue.id);
    }
  }
  for (const id of [...subtree]) {
    for (const edge of dependencyEdges(byId.get(id))) {
      if (byId.has(edge.from) && !subtree.has(edge.from)) visible.add(edge.from);
      if (byId.has(edge.to) && !subtree.has(edge.to)) visible.add(edge.to);
    }
  }
  const nodes = list.filter((issue) => visible.has(issue.id));
  const edges = nodes
    .flatMap(dependencyEdges)
    .filter((edge) => visible.has(edge.from) && visible.has(edge.to));
  const insideIds = new Set(subtree);
  const outsideIds = new Set([...visible].filter((id) => !insideIds.has(id)));
  return { nodes, edges, insideIds, outsideIds };
}

// Layer of each node by longest path from a source, counting
// blocking and parent-child edges. Kahn's algorithm: nodes still in a cycle never reach
// indegree zero, so they keep the layer their processed prerequisites
// gave them (0 when none did) and the walk always terminates.
export function graphLayers(nodes, edges) {
  const ids = [];
  const seen = new Set();
  for (const node of nodes ?? []) {
    const id = typeof node === 'string' ? node : node?.id;
    if (id === undefined || id === null || seen.has(id)) continue;
    seen.add(id);
    ids.push(id);
  }
  const indegree = new Map(ids.map((id) => [id, 0]));
  const dependents = new Map(ids.map((id) => [id, []]));
  for (const edge of edges ?? []) {
    if (!edge || !seen.has(edge.from) || !seen.has(edge.to)) continue;
    if (edge.type !== undefined && edge.type !== null && !LAYERING_TYPES.has(edge.type)) continue;
    indegree.set(edge.to, indegree.get(edge.to) + 1);
    dependents.get(edge.from).push(edge.to);
  }
  const layers = new Map(ids.map((id) => [id, 0]));
  const queue = ids.filter((id) => indegree.get(id) === 0);
  for (let head = 0; head < queue.length; head += 1) {
    const current = queue[head];
    for (const next of dependents.get(current)) {
      if (layers.get(next) < layers.get(current) + 1) layers.set(next, layers.get(current) + 1);
      indegree.set(next, indegree.get(next) - 1);
      if (indegree.get(next) === 0) queue.push(next);
    }
  }
  return layers;
}

function edgeKind(type) {
  if (BLOCKING_TYPES.has(type)) return 'blocking';
  if (type === 'related' || type === 'relates-to') return 'related';
  return 'other';
}

function byPriorityThenId(a, b) {
  const priority = (a.priority ?? 2) - (b.priority ?? 2);
  if (priority !== 0) return priority;
  const aId = String(a.id);
  const bId = String(b.id);
  return aId < bId ? -1 : aId > bId ? 1 : 0;
}

function dedupeEdges(edges) {
  const seen = new Set();
  const result = [];
  for (const edge of edges ?? []) {
    if (!edge) continue;
    const key = `${edge.from}\0${edge.to}\0${String(edge.type)}`;
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(edge);
  }
  return result;
}

// Deterministic layout, no physics loop. `archived`-labelled issues are
// excluded first. Scoped (an `epicId` naming an issue in the list):
// graphScope, then graphLayers at 270 px pitch, sorted by priority
// then id within a layer, y accumulating node heights. Unscoped: each
// epic in its own 250 px column with its parent-child children
// stacked beneath it, then loose beads in a grid after the epic
// columns. `liveOnly` filters the scoped/unscoped candidate set via
// liveOnlyBeads and reports the dropped count as `hidden`. A plain
// string `options` is accepted as `{ epicId }` for the old call site.
// Node: `{ issue, id, x, y, width, height, outside, layer? }`; edge:
// `{ from, to, type, kind, x1, y1, x2, y2 }`.
export function graphLayout(issues, options = {}) {
  const opts = typeof options === 'string' ? { epicId: options } : (options ?? {});
  const nonArchived = (issues ?? []).filter((issue) => issue
    && !(Array.isArray(issue.labels) && issue.labels.includes('archived')));
  if (present(opts.epicId) && nonArchived.some((issue) => issue.id === opts.epicId)) {
    const scope = graphScope(nonArchived, opts.epicId);
    const considered = scope.nodes.length;
    const visible = opts.liveOnly
      ? liveOnlyBeads(scope.nodes, new Set([opts.epicId]))
      : scope.nodes;
    const visibleIds = new Set(visible.map((issue) => issue.id));
    const layers = graphLayers(
      visible,
      scope.edges.filter((edge) => visibleIds.has(edge.from) && visibleIds.has(edge.to)),
    );
    const byLayer = new Map();
    for (const issue of visible) {
      const layer = layers.get(issue.id) ?? 0;
      const group = byLayer.get(layer);
      if (group) group.push(issue);
      else byLayer.set(layer, [issue]);
    }
    const nodes = [];
    const byId = new Map();
    // Small scopes read better with a tighter layer pitch.
    const pitch = scope.nodes.length <= 10 ? 230 : 270;
    for (const layer of [...byLayer.keys()].sort((a, b) => a - b)) {
      let y = 0;
      for (const issue of [...byLayer.get(layer)].sort(byPriorityThenId)) {
        const outside = scope.outsideIds.has(issue.id);
        const size = graphNodeSize(issue, outside);
        const node = {
          issue, id: issue.id, layer, x: layer * pitch, y,
          width: size.width, height: size.height, outside,
        };
        byId.set(issue.id, node);
        nodes.push(node);
        y += size.height;
      }
    }
    const edges = [];
    for (const edge of dedupeEdges(scope.edges)) {
      if (!visibleIds.has(edge.from) || !visibleIds.has(edge.to)) continue;
      const from = byId.get(edge.from);
      const to = byId.get(edge.to);
      edges.push({
        from: edge.from, to: edge.to, type: edge.type, kind: edgeKind(edge.type),
        x1: from.x + from.width, y1: from.y + from.height / 2,
        x2: to.x, y2: to.y + to.height / 2,
      });
    }
    return { nodes, edges, considered, hidden: considered - visible.length };
  }
  const considered = nonArchived.length;
  const visible = opts.liveOnly ? liveOnlyBeads(nonArchived) : nonArchived;
  const placed = new Set();
  const nodes = [];
  const byId = new Map();
  const place = (issue, x, y, outside = false) => {
    const size = graphNodeSize(issue, outside);
    const node = { issue, id: issue.id, x, y, width: size.width, height: size.height, outside };
    byId.set(issue.id, node);
    nodes.push(node);
    placed.add(issue.id);
    return node;
  };
  const epics = visible.filter(isEpic).sort(byPriorityThenId);
  epics.forEach((epic, column) => {
    const x = column * 250;
    const epicNode = place(epic, x, 0);
    let y = epicNode.y + epicNode.height + 20;
    for (const child of graphChildren(epic.id, visible)) {
      if (placed.has(child.id)) continue;
      const childNode = place(child, x, y);
      y = childNode.y + childNode.height + 20;
    }
  });
  const loose = visible.filter((issue) => !isEpic(issue) && !placed.has(issue.id));
  const rows = Math.max(6, Math.ceil(Math.sqrt(loose.length * 2)));
  const columnY = new Map();
  loose.forEach((issue, index) => {
    const column = Math.floor(index / rows);
    const x = (epics.length + column) * 250;
    const y = columnY.get(column) ?? 0;
    const node = place(issue, x, y);
    columnY.set(column, node.y + node.height + 20);
  });
  const visibleIds = new Set(visible.map((issue) => issue.id));
  const edges = [];
  for (const edge of dedupeEdges(visible.flatMap(dependencyEdges))) {
    if (!visibleIds.has(edge.from) || !visibleIds.has(edge.to)) continue;
    const from = byId.get(edge.from);
    const to = byId.get(edge.to);
    edges.push({
      from: edge.from, to: edge.to, type: edge.type, kind: edgeKind(edge.type),
      x1: to.x + to.width / 2, y1: to.y + to.height,
      x2: from.x + from.width / 2, y2: from.y,
    });
  }
  return { nodes, edges, considered, hidden: considered - visible.length };
}

function present(value) {
  return value !== undefined && value !== null && value !== '';
}

export function filterIssues(issues, filters) {
  const list = issues ?? [];
  const f = filters ?? {};
  const descendants = present(f.epic) ? descendantsOf(f.epic, list) : null;
  return list.filter((issue) => {
    if (present(f.q)) {
      const needle = String(f.q).toLowerCase();
      const haystacks = [
        issue.title,
        issue.id,
        issue.assignee ?? issue.owner,
        issue.description,
        issue.notes,
        issue.parent,
        ...(Array.isArray(issue.labels) ? issue.labels : []),
      ];
      if (!haystacks.some((value) => typeof value === 'string' && value.toLowerCase().includes(needle))) return false;
    }
    if (present(f.status) && displayStatus(issue.status) !== f.status) return false;
    if (present(f.type) && (issue.issue_type ?? issue.type) !== f.type) return false;
    if (present(f.priority) && (!present(issue.priority) || String(issue.priority) !== String(f.priority))) return false;
    if (present(f.assignee) && (issue.assignee ?? issue.owner) !== f.assignee) return false;
    if (Array.isArray(f.labels) && f.labels.length > 0) {
      const labels = Array.isArray(issue.labels) ? issue.labels : [];
      if (!f.labels.every((label) => labels.includes(label))) return false;
    }
    if (descendants && issue.id !== f.epic && !descendants.has(issue.id)) return false;
    return true;
  });
}
