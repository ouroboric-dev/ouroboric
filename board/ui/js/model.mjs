// Pure model for the board UI: columns, Blocked derivation, epic
// filter/progress and client-side filtering. No DOM, no fetch.
// Consumes raw `bd list --json` arrays; only `id`, `title` and
// `status` are guaranteed, so every other field is read defensively.

export const COLUMNS = Object.freeze([
  Object.freeze({ id: 'backlog', name: 'Backlog', droppable: true, dropStatus: 'deferred' }),
  Object.freeze({ id: 'pinned', name: 'Pinned', droppable: true, dropStatus: 'pinned' }),
  Object.freeze({ id: 'ready', name: 'Ready', droppable: true, dropStatus: 'open' }),
  Object.freeze({ id: 'in_progress', name: 'In Progress', droppable: true, dropStatus: 'in_progress' }),
  Object.freeze({ id: 'review', name: 'Review', droppable: true, dropStatus: 'review' }),
  Object.freeze({ id: 'unknown', name: 'Unknown', droppable: false }),
  Object.freeze({ id: 'blocked', name: 'Blocked', droppable: false }),
  Object.freeze({ id: 'done', name: 'Done', droppable: true }),
]);

const BLOCKING_TYPES = new Set(['blocks', 'conditional-blocks', 'waits-for']);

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

// The read-only graph scope. With no `epicId` every issue is a node
// and every dependency record an edge. With `epicId` the nodes are the
// epic, its descendants and one hop of outside context — issues
// connected to the subtree by a dependency in either direction — and
// only edges whose both ends are visible.
export function graphScope(issues, epicId) {
  const list = (issues ?? []).filter(Boolean);
  if (!present(epicId)) {
    return { nodes: [...list], edges: list.flatMap(dependencyEdges) };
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
  return { nodes, edges };
}

// Layer of each node by longest path from a source, counting only
// blocking edges. Kahn's algorithm: nodes still in a cycle never reach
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
    if (edge.type !== undefined && edge.type !== null && !BLOCKING_TYPES.has(edge.type)) continue;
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

function present(value) {
  return value !== undefined && value !== null && value !== '';
}

export function filterIssues(issues, filters) {
  const list = issues ?? [];
  const f = filters ?? {};
  const descendants = present(f.epic) ? descendantsOf(f.epic, list) : null;
  return list.filter((issue) => {
    if (present(f.q)) {
      const title = typeof issue.title === 'string' ? issue.title : '';
      if (!title.toLowerCase().includes(String(f.q).toLowerCase())) return false;
    }
    if (present(f.status) && issue.status !== f.status) return false;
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
