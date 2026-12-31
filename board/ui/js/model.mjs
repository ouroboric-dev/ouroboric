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
  for (const issue of issues ?? []) {
    if (!issue) continue;
    if ((issue.issue_type ?? issue.type) === 'gate' && issue.await_type === 'human'
        && issue.status !== 'closed' && !isBlocked(issue, byId)) {
      gates.push(issue);
    }
    const labels = Array.isArray(issue.labels) ? issue.labels : [];
    if ((labels.includes('needs-human') || labels.includes('human'))
        && issue.status !== 'closed' && issue.status !== 'deferred') {
      flagged.push(issue);
    }
  }
  return { gates, flagged };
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
