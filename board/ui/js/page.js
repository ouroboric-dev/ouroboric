// The board page: fetch once, derive columns through the pure model,
// render the board, graph, Needs You inbox, drawer and New form, and
// wire the top-bar filters.
import { COLUMNS, ancestorChain, blockingDeps, childrenOf, columnOf, displayStatus, epicDescendantProgress, epicProgress, epicTree, filterIssues, graphDisplayTitle, graphLayout, graphNeighborhood, graphScope, isBlocked, isOrphan, issueDependencies, needsYou } from './model.mjs';

export { displayStatus };
import { ApiError, BoardApi, clearPendingAction, isSignInNeeded, storePendingAction, takePendingAction } from './api.mjs';

export const DEFAULT_CACHE_TTL_MS = 31_000;
export const SEARCH_DEBOUNCE_MS = 200;
export const REFRESH_INTERVAL_MS = 60_000;

// The post-write second refresh waits past the Worker read cache. The
// fixed 31 s default is the chosen value (spec §14 permits it);
// BOARD_CACHE_TTL, when a host sets it, overrides it in seconds.
export function cacheTtlMs() {
  const raw = globalThis.BOARD_CACHE_TTL;
  const seconds = typeof raw === 'number' ? raw : Number.parseInt(String(raw ?? ''), 10);
  return Number.isFinite(seconds) && seconds > 0 ? seconds * 1000 : DEFAULT_CACHE_TTL_MS;
}

export function statusTone(status) {
  if (status === 'closed') return 'ok';
  if (status === 'blocked') return 'warn';
  if (status === 'in_progress' || status === 'hooked' || status === 'review') return 'accent';
  return 'muted';
}

const STATUS_LABELS = {
  open: 'Open',
  ready: 'Ready',
  in_progress: 'In progress',
  hooked: 'Claimed',
  blocked: 'Blocked',
  deferred: 'Deferred',
  pinned: 'Pinned',
  review: 'In review',
  closed: 'Closed',
};

// Human words for the machine status values; unknown values show as-is.
export function statusLabel(status) {
  if (!present(status)) return '';
  return STATUS_LABELS[status] ?? String(status);
}

const TYPE_LABELS = {
  task: 'Task', bug: 'Bug', feature: 'Feature', epic: 'Epic',
  chore: 'Chore', decision: 'Decision', spike: 'Spike', gate: 'Gate', story: 'Story',
};

// Human words for issue types; unknown values show as-is.
export function typeLabel(type) {
  if (!present(type)) return undefined;
  return TYPE_LABELS[type] ?? String(type);
}

// Status filter options group raw values under one display word:
// one Ready option covers both open and ready.
export function statusFilterOptions(statuses) {
  return [...new Set((statuses ?? []).map((value) => displayStatus(value)).filter(Boolean))]
    .map((label) => ({ value: label, text: label }));
}

const PRIORITY_LABELS = { 0: 'urgent', 1: 'high', 2: 'medium', 3: 'low', 4: 'lowest' };

export function priorityLabel(priority) {
  if (!present(priority)) return '';
  const word = PRIORITY_LABELS[Number(priority)];
  return word ? `P${priority} · ${word}` : `P${priority}`;
}

// The status a card shows: a derived Blocked issue (raw `open` with an
// open blocker) is `blocked` for both its dot tone and its text, so a
// card in the Blocked column never renders a `muted` dot beside `open`.
export function effectiveStatus(issue, byId) {
  if (isBlocked(issue, byId)) return 'blocked';
  return issue?.status;
}

function present(value) {
  return value !== undefined && value !== null && value !== '';
}

function byIdValues(byId) {
  if (!byId) return [];
  if (byId instanceof Map) return [...byId.values()];
  if (Array.isArray(byId)) return byId;
  return [];
}

export function cardModel(issue, byId) {
  const model = {
    id: issue?.id,
    title: issue?.title,
    type: issue?.issue_type ?? issue?.type,
    priority: issue?.priority,
    assignee: issue?.assignee ?? issue?.owner,
    labels: Array.isArray(issue?.labels) ? [...issue.labels] : undefined,
    dependencyCount: present(issue?.dependency_count) ? issue.dependency_count : undefined,
    dependentCount: present(issue?.dependent_count) ? issue.dependent_count : undefined,
  };
  if (present(issue?.parent)) model.parent = issue.parent;
  if ((issue?.issue_type ?? issue?.type) === 'epic') {
    const progress = epicProgress(issue.id, byIdValues(byId));
    if (progress.total > 0) model.epicProgress = progress;
  }
  return model;
}

export function groupByColumn(issues, byId) {
  const unknownKeys = [];
  const buckets = new Map();
  for (const issue of issues ?? []) {
    const key = columnOf(issue, byId);
    if (!buckets.has(key)) {
      buckets.set(key, []);
      if (key.startsWith('status:') && !unknownKeys.includes(key)) unknownKeys.push(key);
    }
    buckets.get(key).push(issue);
  }
  const groups = new Map();
  for (const column of COLUMNS) {
    if (column.id === 'unknown') {
      for (const key of unknownKeys) groups.set(key, buckets.get(key) ?? []);
      continue;
    }
    groups.set(column.id, buckets.get(column.id) ?? []);
  }
  return groups;
}

// The side rails (backlog, pinned, unknown-status groups) are usually
// empty; two or more of them empty collapse into one slim "Other" rail
// so the board fits more real columns at desktop widths. A single
// empty rail stays as itself, and a non-empty rail is never merged.
export function mergeEmptyRails(groups) {
  const sideKeys = ['backlog', 'pinned', 'unknown', ...[...groups.keys()].filter((key) => key.startsWith('status:'))];
  const empty = sideKeys.filter((key) => groups.has(key) && groups.get(key).length === 0);
  if (empty.length < 2) return groups;
  const merged = new Map();
  for (const [key, issues] of groups) {
    if (key === empty[0]) merged.set('other', []);
    if (empty.includes(key)) continue;
    merged.set(key, issues);
  }
  return merged;
}

export function emptyState(text) {
  const el = document.createElement('div');
  el.className = 'empty';
  const heading = document.createElement('h2');
  heading.textContent = text;
  el.append(heading);
  return el;
}

function columnName(key) {
  if (key === 'other') return 'Other';
  const known = COLUMNS.find((column) => column.id === key);
  if (known) return known.name;
  return key.startsWith('status:') ? key.slice('status:'.length) : key;
}

function cardElement(issue, byId) {
  const model = cardModel(issue, byId);
  const card = document.createElement('article');
  card.className = 'card';
  card.dataset.id = String(model.id);
  card.draggable = true;
  card.tabIndex = 0;
  card.setAttribute('role', 'button');
  card.setAttribute('aria-label', `Open ${String(model.title ?? model.id)} — ${displayStatus(effectiveStatus(issue, byId))}${present(model.type) ? `, ${typeLabel(model.type)}` : ''}${present(model.priority) ? `, ${priorityLabel(model.priority)}` : ''}`);
  card.addEventListener('click', () => { void openDrawer(model.id); });
  card.addEventListener('keydown', (event) => {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      void openDrawer(model.id);
    }
  });
  card.addEventListener('dragstart', (event) => {
    event.dataTransfer?.setData('text/plain', String(model.id));
    if (event.dataTransfer) event.dataTransfer.effectAllowed = 'move';
  });

  const title = document.createElement('p');
  title.className = 'card-title';
  title.textContent = model.title ?? '';
  card.append(title);
  if (present(model.id)) card.append(cardIdLine(model.id));
  if (present(model.parent)) card.append(cardParentLine(model.parent));

  // Two lines at most: status + priority, then type, assignee and the
  // blocked-by count. Labels and waiting counts live in the drawer.
  const meta = document.createElement('p');
  meta.className = 'card-meta';
  const shownStatus = effectiveStatus(issue, byId);
  const dot = document.createElement('span');
  dot.className = `dot dot-${statusTone(shownStatus)}`;
  dot.setAttribute('aria-hidden', 'true');
  meta.append(dot);
  const status = document.createElement('span');
  status.textContent = displayStatus(shownStatus);
  meta.append(status);
  if (present(model.priority)) meta.append(textSpan(priorityLabel(model.priority)));
  card.append(meta);
  const meta2 = document.createElement('p');
  meta2.className = 'card-meta';
  if (present(model.type)) meta2.append(textSpan(typeLabel(model.type)));
  if (present(model.assignee) && model.assignee !== 'agent') meta2.append(textSpan(String(model.assignee)));
  const blockerCount = blockingDeps(issue, byId).length;
  if (blockerCount) meta2.append(textSpan(`Blocked by ${blockerCount}`));
  if (model.epicProgress) meta2.append(textSpan(`${model.epicProgress.closed}/${model.epicProgress.total} closed`));
  if (meta2.childNodes.length) card.append(meta2);
  if (model.epicProgress) card.append(epicProgressBar(model.epicProgress));
  return card;
}

function textSpan(text) {
  const span = document.createElement('span');
  span.textContent = text;
  return span;
}

function cardIdLine(id) {
  const line = document.createElement('p');
  line.className = 'card-id mono';
  line.textContent = String(id);
  return line;
}

function cardParentLine(parent) {
  const line = document.createElement('p');
  line.className = 'card-parent mono';
  line.textContent = `Parent: ${String(parent)}`;
  return line;
}

function epicProgressBar(progress) {
  const bar = document.createElement('div');
  bar.className = 'progress';
  bar.setAttribute('aria-hidden', 'true');
  const fill = document.createElement('div');
  fill.className = 'progress-fill';
  fill.style.width = `${progress.total ? Math.round((progress.closed / progress.total) * 100) : 0}%`;
  bar.append(fill);
  return bar;
}

function columnElement(key, issues, byId) {
  const section = document.createElement('section');
  section.className = issues.length === 0 ? 'column column--empty' : 'column';
  section.dataset.column = key;
  section.dataset.droppable = isDroppableColumn(key) ? 'true' : 'false';
  const head = document.createElement('div');
  head.className = 'column-head';
  const heading = document.createElement('h2');
  heading.textContent = columnName(key);
  if (key === 'other') {
    heading.setAttribute('aria-label', 'Backlog and Pinned, both empty');
    heading.title = 'Backlog and Pinned, both empty';
  }
  const count = document.createElement('span');
  count.className = 'column-count';
  count.textContent = String(issues.length);
  head.append(heading, count);
  const railNote = key === 'other' ? (() => {
    const note = document.createElement('p');
    note.className = 'column-note';
    note.textContent = 'Backlog and Pinned, both empty';
    return note;
  })() : null;
  const cards = document.createElement('div');
  cards.className = 'column-cards';
  if (issues.length === 0 && !railNote) {
    const empty = document.createElement('p');
    empty.className = 'column-empty';
    empty.textContent = 'No issues';
    cards.append(empty);
  } else if (issues.length) {
    for (const issue of issues) cards.append(cardElement(issue, byId));
  }
  section.append(head, ...(railNote ? [railNote] : []), cards);
  return section;
}

function filtersActive(filters) {
  return ['q', 'status', 'type', 'priority', 'epic'].some((key) => present(filters?.[key]));
}

function clearFilters() {
  state.filters = { q: '', status: '', type: '', priority: '', epic: '' };
  for (const id of ['search', 'filter-status', 'filter-type', 'filter-priority', 'filter-epic']) {
    const el = document.getElementById(id);
    if (el) el.value = '';
  }
  render();
}

export function renderBoard(container, issues, byId, filters) {
  const scroll = new Map();
  for (const el of container.querySelectorAll('.column-cards')) {
    if (el.scrollTop > 0) scroll.set(el.closest('.column')?.dataset.column, el.scrollTop);
  }
  const visible = filterIssues(issues ?? [], filters);
  const resultCount = document.getElementById('result-count');
  if (resultCount) {
    resultCount.textContent = filtersActive(filters)
      ? ` · ${visible.length} of ${issues?.length ?? 0} issues`
      : '';
  }
  const filterBar = document.getElementById('filter-bar');
  if (filterBar) filterBar.hidden = !filtersActive(filters);
  // Derivation uses the unfiltered byId, so filtered-out blockers and
  // children still place their issues correctly.
  const groups = groupByColumn(visible, byId);
  container.replaceChildren();
  if (visible.length === 0 && (issues ?? []).length > 0 && filtersActive(filters)) {
    const empty = emptyState('No issues match these filters');
    const clear = document.createElement('button');
    clear.type = 'button';
    clear.className = 'btn';
    clear.textContent = 'Clear filters';
    clear.addEventListener('click', clearFilters);
    empty.append(clear);
    container.append(empty);
    return;
  }
  const doneToggle = document.getElementById('done-toggle');
  if (doneToggle) {
    const doneCount = groups.get('done')?.length ?? 0;
    doneToggle.textContent = state.showDone ? `Hide Done (${doneCount})` : `Show Done (${doneCount})`;
    doneToggle.setAttribute('aria-pressed', String(Boolean(state.showDone)));
  }
  for (const [key, columnIssues] of mergeEmptyRails(groups)) {
    if (key === 'done' && !state.showDone) continue;
    // Priority first, then id: a stable scan order within a column.
    const ordered = [...columnIssues].sort((a, b) =>
      ((a?.priority ?? 2) - (b?.priority ?? 2)) || String(a?.id).localeCompare(String(b?.id)));
    container.append(columnElement(key, ordered, byId));
  }
  for (const el of container.querySelectorAll('.column-cards')) {
    const top = scroll.get(el.closest('.column')?.dataset.column);
    if (top) el.scrollTop = top;
  }
}

// The Needs You inbox is read-only: cards open the drawer, and there
// are no respond, dismiss or approve controls (ou-b7s.14). It is built
// from the unfiltered list, so board filters never hide it (spec §9).
export function needsYouCount(issues, byId) {
  const { gates, flagged } = needsYou(issues ?? [], byId);
  return gates.length + flagged.length;
}

function needsYouCardElement(issue, byId) {
  const card = document.createElement('article');
  card.className = 'card';
  card.dataset.id = String(issue?.id);
  card.tabIndex = 0;
  card.setAttribute('role', 'button');
  card.setAttribute('aria-label', `Open ${String(issue?.title ?? issue?.id)} — ${displayStatus(effectiveStatus(issue, byId))}`);
  card.addEventListener('click', () => { void openDrawer(issue?.id); });
  card.addEventListener('keydown', (event) => {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      void openDrawer(issue?.id);
    }
  });

  const title = document.createElement('p');
  title.className = 'card-title';
  title.textContent = issue?.title ?? '';
  card.append(title);
  if (present(issue?.id)) card.append(cardIdLine(issue.id));
  if (present(issue?.parent)) card.append(cardParentLine(issue.parent));

  const meta = document.createElement('p');
  meta.className = 'card-meta';
  const dot = document.createElement('span');
  dot.className = `dot dot-${statusTone(effectiveStatus(issue, byId))}`;
  dot.setAttribute('aria-hidden', 'true');
  meta.append(dot);
  const status = document.createElement('span');
  status.textContent = displayStatus(effectiveStatus(issue, byId));
  meta.append(status);
  const type = issue?.issue_type ?? issue?.type;
  if (present(type)) meta.append(textSpan(typeLabel(type)));
  const needsAssignee = issue?.assignee ?? issue?.owner;
  if (present(needsAssignee) && needsAssignee !== 'agent') meta.append(textSpan(String(needsAssignee)));
  card.append(meta);

  if (present(issue?.description)) {
    const description = document.createElement('p');
    description.className = 'small';
    description.textContent = String(issue.description);
    card.append(description);
  }
  return card;
}

function needsYouSection(title, issues, byId) {
  const section = document.createElement('section');
  const head = document.createElement('div');
  head.className = 'column-head';
  const heading = document.createElement('h2');
  heading.textContent = title;
  const count = document.createElement('span');
  count.className = 'column-count';
  count.textContent = String(issues.length);
  head.append(heading, count);
  section.append(head);
  for (const issue of issues) section.append(needsYouCardElement(issue, byId));
  return section;
}

function renderNeedsYouEmpty(container) {
  container.replaceChildren();
  const el = document.createElement('div');
  el.className = 'empty';
  const heading = document.createElement('h2');
  heading.textContent = 'Nothing is waiting on you';
  const note = document.createElement('p');
  note.textContent = 'This is where a human decision is needed: a gate that pauses a build, or an issue flagged for a person. Right now, nothing is.';
  el.append(heading, note);
  container.append(el);
}

export function renderNeedsYou(container, issues, byId) {
  const { gates, flagged } = needsYou(issues ?? [], byId);
  if (gates.length === 0 && flagged.length === 0) {
    renderNeedsYouEmpty(container);
    return;
  }
  container.replaceChildren();
  const note = document.createElement('p');
  note.className = 'small';
  note.textContent = 'The board shows gates and flags; the decision itself happens in the factory run — an automated build session that pauses for a person — not here.';
  container.append(note);
  if (gates.length) container.append(needsYouSection('Gates', gates, byId));
  if (flagged.length) container.append(needsYouSection('Flagged', flagged, byId));
}

// The Epics front door: an index of epics with descendant progress, and
// a recursive tree for the open epic. Children are grouped by their
// display status in column order, then unknown words; closed rows are
// dimmed. Rows open the drawer; the epic row opens its tree.
const EPIC_GROUP_ORDER = ['Backlog', 'Pinned', 'Ready', 'Blocked', 'In progress', 'In review', 'Done'];

function epicRowElement(epic, issues) {
  const progress = epicDescendantProgress(epic.id, issues);
  const row = document.createElement('button');
  row.type = 'button';
  row.className = 'epic-row';
  row.dataset.id = String(epic.id);
  row.setAttribute('aria-label', `Open epic ${String(epic.title ?? epic.id)} — ${progress.closed} of ${progress.total} descendants closed`);
  row.addEventListener('click', () => {
    state.epicsId = epic.id;
    render();
  });
  const title = document.createElement('span');
  title.className = 'epic-row-title';
  title.textContent = epic.title ?? '';
  row.append(title);
  if (present(epic.id)) row.append(cardIdLine(epic.id));
  const meta = document.createElement('p');
  meta.className = 'card-meta';
  meta.append(textSpan(`${progress.closed}/${progress.total} closed`));
  row.append(meta);
  row.append(epicProgressBar(progress));
  return row;
}

function taskRowElement(issue, byId) {
  const row = document.createElement('button');
  row.type = 'button';
  row.className = issue?.status === 'closed' ? 'task-row dimmed' : 'task-row';
  row.dataset.id = String(issue?.id);
  row.setAttribute('aria-label', `Open ${String(issue?.title ?? issue?.id)} — ${displayStatus(effectiveStatus(issue, byId))}${present(issue?.priority) ? `, ${priorityLabel(issue.priority)}` : ''}`);
  row.addEventListener('click', () => { void openDrawer(issue?.id); });
  const title = document.createElement('span');
  title.className = 'task-row-title';
  title.textContent = issue?.title ?? '';
  row.append(title);
  const meta = document.createElement('span');
  meta.className = 'task-row-meta';
  const parts = [String(issue?.id), displayStatus(effectiveStatus(issue, byId)), priorityLabel(issue?.priority)].filter(present);
  meta.textContent = parts.join(' · ');
  if (parts.length) row.append(meta);
  return row;
}

function groupEpicNodes(nodes, byId) {
  const buckets = new Map();
  const unknownOrder = [];
  for (const node of nodes ?? []) {
    const key = displayStatus(effectiveStatus(node.issue, byId));
    if (!buckets.has(key)) {
      buckets.set(key, []);
      if (!EPIC_GROUP_ORDER.includes(key)) unknownOrder.push(key);
    }
    buckets.get(key).push(node);
  }
  return [...EPIC_GROUP_ORDER.filter((key) => buckets.has(key)), ...unknownOrder]
    .map((key) => [key, buckets.get(key)]);
}

function epicNodesElement(nodes, byId) {
  const tree = document.createElement('div');
  tree.className = 'epic-tree';
  for (const [groupName, groupNodes] of groupEpicNodes(nodes, byId)) {
    const group = document.createElement('section');
    group.className = 'epic-group';
    const heading = document.createElement('h3');
    heading.textContent = groupName;
    const count = document.createElement('span');
    count.className = 'column-count';
    count.textContent = String(groupNodes.length);
    heading.append(count);
    group.append(heading);
    for (const node of groupNodes) {
      group.append(taskRowElement(node.issue, byId));
      if (node.children?.length) group.append(epicNodesElement(node.children, byId));
    }
    tree.append(group);
  }
  return tree;
}

function renderEpicsIndex(container, issues) {
  const epics = (issues ?? [])
    .filter((issue) => issue && (issue.issue_type ?? issue.type) === 'epic')
    .sort((a, b) => String(a.id).localeCompare(String(b.id)));
  container.replaceChildren();
  if (epics.length === 0) {
    container.append(emptyState('No epics yet'));
    return;
  }
  for (const epic of epics) container.append(epicRowElement(epic, issues));
}

function renderEpicsTree(container, epic, issues, byId) {
  container.replaceChildren();
  const crumbs = document.createElement('nav');
  crumbs.className = 'breadcrumb';
  crumbs.setAttribute('aria-label', 'Breadcrumb');
  const home = document.createElement('button');
  home.type = 'button';
  home.className = 'breadcrumb-link';
  home.textContent = 'Epics';
  home.addEventListener('click', () => {
    state.epicsId = undefined;
    render();
  });
  const separator = document.createElement('span');
  separator.setAttribute('aria-hidden', 'true');
  separator.textContent = '/';
  const current = document.createElement('span');
  current.setAttribute('aria-current', 'page');
  current.textContent = epic.title ?? String(epic.id);
  crumbs.append(home, separator, current);
  container.append(crumbs);
  const tree = epicTree(epic.id, issues);
  if (tree.children.length) container.append(epicNodesElement(tree.children, byId));
  else {
    const empty = document.createElement('p');
    empty.className = 'small';
    empty.textContent = 'No issues under this epic yet.';
    container.append(empty);
  }
  const orphans = (issues ?? []).filter((issue) => issue && isOrphan(issue, byId));
  if (orphans.length) {
    const section = document.createElement('section');
    section.className = 'epic-group';
    const heading = document.createElement('h3');
    heading.textContent = 'No epic';
    const count = document.createElement('span');
    count.className = 'column-count';
    count.textContent = String(orphans.length);
    heading.append(count);
    section.append(heading);
    section.append(epicNodesElement(orphans.map((issue) => ({ issue, children: [] })), byId));
    container.append(section);
  }
}

export function renderEpics(container, issues, byId) {
  const list = issues ?? [];
  const root = present(state.epicsId)
    ? (byId instanceof Map ? byId.get(state.epicsId) : list.find((issue) => issue && String(issue.id) === String(state.epicsId)))
    : undefined;
  if (root && (root.issue_type ?? root.type) === 'epic') renderEpicsTree(container, root, list, byId);
  else renderEpicsIndex(container, list);
}

// The deep link for one issue: `#/issue/<id>`. Anything else — an
// empty id, a bare `#`, another view — is not an issue hash.
export function parseIssueHash(hash) {
  if (typeof hash !== 'string') return null;
  const match = /^#\/issue\/([^/?#]+)$/.exec(hash);
  return match && match[1] ? match[1] : null;
}

// The `api.show` fallback only runs when the list already loaded, so
// the backend is reachable: a failed show for an id the list lacks
// means no such issue. The contract promises 404 only for unknown
// paths, and the bridge answers a failed `bd show` with 422, so both
// read as not-found here.
export function issueShowFailureMessage(failure, id) {
  if (failure === 404 || failure === 422) return `Issue not found: ${id}`;
  return 'Could not load this issue';
}

function issueSection(title) {
  const section = document.createElement('section');
  section.className = 'issue-section';
  const heading = document.createElement('h3');
  heading.textContent = title;
  section.append(heading);
  return section;
}

function issueLink(entry, extra) {
  const link = document.createElement('a');
  link.className = 'issue-link';
  link.href = `#/issue/${entry.id}`;
  link.textContent = present(entry.title) ? `${entry.title} (${entry.id})` : String(entry.id);
  if (extra) link.append(document.createTextNode(` · ${extra}`));
  return link;
}

export function renderIssuePage(container, issue, issues, byId) {
  container.replaceChildren();
  if (!issue) return;
  const page = document.createElement('div');
  page.className = 'issue-page';

  const crumbs = document.createElement('nav');
  crumbs.className = 'breadcrumb';
  crumbs.setAttribute('aria-label', 'Breadcrumb');
  const ancestors = [...ancestorChain(issue, byId)].reverse();
  ancestors.forEach((ancestor, index) => {
    const link = document.createElement('a');
    link.className = 'breadcrumb-link';
    link.href = `#/issue/${ancestor.id}`;
    link.textContent = ancestor.title ?? String(ancestor.id);
    crumbs.append(link);
    if (index < ancestors.length - 1) {
      const separator = document.createElement('span');
      separator.setAttribute('aria-hidden', 'true');
      separator.textContent = '/';
      crumbs.append(separator);
    }
  });
  if (ancestors.length) {
    const separator = document.createElement('span');
    separator.setAttribute('aria-hidden', 'true');
    separator.textContent = '/';
    crumbs.append(separator);
  }
  const current = document.createElement('span');
  current.setAttribute('aria-current', 'page');
  current.textContent = issue.title ?? String(issue.id);
  crumbs.append(current);
  page.append(crumbs);

  const title = document.createElement('h2');
  title.className = 'issue-title';
  title.textContent = issue.title ?? String(issue.id);
  page.append(title);

  const edit = document.createElement('button');
  edit.type = 'button';
  edit.className = 'btn';
  edit.textContent = 'Edit';
  edit.addEventListener('click', () => { void openDrawer(issue.id); });
  page.append(edit);

  const isGate = (issue?.issue_type ?? issue?.type) === 'gate'
    || (Array.isArray(issue?.labels) && issue.labels.some((label) => label === 'needs-human' || label === 'human'));
  if (isGate) {
    const banner = document.createElement('p');
    banner.className = 'drawer-gate-note';
    banner.textContent = 'This needs a human decision in a factory run — an automated build session that pauses for a person. The board shows it; it cannot decide it. Ask the operator to decide it in the factory run; flagging it here does not pause the build.';
    page.append(banner);
  }

  const type = issue?.issue_type ?? issue?.type;
  const facts = document.createElement('div');
  facts.className = 'issue-facts';
  if (present(issue?.id)) facts.append(drawerRow('ID', issue.id));
  if (present(type)) facts.append(drawerRow('Type', typeLabel(type)));
  if (present(issue?.status)) facts.append(drawerRow('Status', displayStatus(effectiveStatus(issue, byId))));
  if (present(issue?.priority)) facts.append(drawerRow('Priority', priorityLabel(issue.priority)));
  if (present(issue?.assignee ?? issue?.owner)) facts.append(drawerRow('Assignee', issue.assignee ?? issue.owner));
  if (present(issue?.created_at)) facts.append(drawerRow('Created', relativeTime(issue.created_at)));
  if (present(issue?.updated_at)) facts.append(drawerRow('Updated', relativeTime(issue.updated_at)));
  if (present(issue?.started_at)) facts.append(drawerRow('Started', relativeTime(issue.started_at)));
  if (present(issue?.closed_at)) facts.append(drawerRow('Closed', relativeTime(issue.closed_at)));
  if (facts.childNodes.length) page.append(facts);

  if (type === 'epic') {
    const progress = epicDescendantProgress(issue.id, issues ?? []);
    const line = document.createElement('p');
    line.className = 'issue-progress';
    line.textContent = `${progress.closed}/${progress.total} descendants closed`;
    page.append(line);
    if (progress.total > 0) page.append(epicProgressBar(progress));
  }

  if (present(issue?.description)) {
    const section = issueSection('Description');
    const prose = document.createElement('p');
    prose.className = 'issue-prose';
    prose.textContent = String(issue.description);
    section.append(prose);
    page.append(section);
  }
  if (present(issue?.notes)) {
    const section = issueSection('Notes');
    const prose = document.createElement('p');
    prose.className = 'issue-prose';
    prose.textContent = String(issue.notes);
    section.append(prose);
    page.append(section);
  }

  const { blockers, dependents } = issueDependencies(issue, issues ?? []);
  if (blockers.length) {
    const section = issueSection('Blockers');
    const list = document.createElement('ul');
    list.className = 'issue-dep-list';
    for (const blocker of blockers) {
      const item = document.createElement('li');
      item.append(issueLink(blocker, depKindLabel(blocker.kind)));
      list.append(item);
    }
    section.append(list);
    page.append(section);
  }
  if (dependents.length) {
    const section = issueSection('Dependents');
    const list = document.createElement('ul');
    list.className = 'issue-dep-list';
    for (const dependent of dependents) {
      const item = document.createElement('li');
      item.append(issueLink(dependent, present(dependent.status) ? displayStatus(dependent.status) : depKindLabel(dependent.kind)));
      list.append(item);
    }
    section.append(list);
    page.append(section);
  }

  const children = childrenOf(issue.id, issues ?? []);
  if (children.length) {
    const section = issueSection('Children');
    for (const child of children) section.append(taskRowElement(child, byId));
    page.append(section);
  }

  const { closeReason } = drawerFields(issue);
  if (present(closeReason)) {
    const section = issueSection('Close reason');
    const prose = document.createElement('p');
    prose.className = 'issue-prose';
    prose.textContent = String(closeReason);
    section.append(prose);
    page.append(section);
  }

  container.append(page);
}

const SVG_NS = 'http://www.w3.org/2000/svg';

function svgElement(tag, attrs = {}) {
  const el = document.createElementNS(SVG_NS, tag);
  for (const [key, value] of Object.entries(attrs)) {
    if (value !== undefined && value !== null) el.setAttribute(key, value);
  }
  return el;
}

function graphApplyTransform(viewport, view) {
  viewport.setAttribute('transform', `translate(${view.x} ${view.y}) scale(${view.k})`);
}

function graphZoom(viewport, view, factor, cx, cy) {
  const next = Math.min(3, Math.max(0.25, view.k * factor));
  const ratio = next / view.k;
  view.x = cx - (cx - view.x) * ratio;
  view.y = cy - (cy - view.y) * ratio;
  view.k = next;
  graphApplyTransform(viewport, view);
}

// The graph is read-only against `GET /api/issues`. Nodes are cards
// in `<foreignObject>` elements inside the pan/zoom SVG viewport; the
// scope select, Spotlight and Live checkboxes and Center live in the
// top bar (`#graph-controls`), the panel keeps only its heading,
// subtitle and canvas. Pan by dragging the background or the arrow keys, zoom
// by wheel or `+`/`-`; with Spotlight off, selecting a node opens the
// drawer; with it on, selecting spotlights and double-clicking opens
// the drawer.
const GRAPH_TYPE_ICONS = {
  epic: 'star',
  bug: 'alert',
  feature: 'plus',
  task: 'circle',
  decision: 'file-text',
  spike: 'info',
  chore: 'minus',
  gate: 'clock',
};

// What a saved pan/zoom belongs to: the scope and liveOnly flag plus
// the node bounds and count. A refresh that leaves these alone keeps
// the user's pan and zoom; a scope or layout change re-fits.
export function graphViewKey(nodes, options = {}) {
  const list = nodes ?? [];
  let minX = Infinity; let minY = Infinity; let maxX = -Infinity; let maxY = -Infinity;
  for (const node of list) {
    minX = Math.min(minX, node.x);
    minY = Math.min(minY, node.y);
    maxX = Math.max(maxX, node.x + node.width);
    maxY = Math.max(maxY, node.y + node.height);
  }
  const bounds = list.length ? `${minX},${minY},${maxX},${maxY}` : 'empty';
  return `${options.scope ?? ''}|${options.liveOnly ? 1 : 0}|${list.length}|${bounds}`;
}

const GRAPH_PREFS_KEY = 'board-graph-prefs';

function persistGraphPrefs() {
  try {
    globalThis.sessionStorage?.setItem(GRAPH_PREFS_KEY, JSON.stringify({
      scope: state.graph?.scope, scopeTouched: state.graph?.scopeTouched,
      liveOnly: state.graph?.liveOnly, spotlight: state.graph?.spotlight,
    }));
  } catch { /* storage unavailable: prefs stay for the session only */ }
}

function restoreGraphPrefs() {
  try {
    const raw = globalThis.sessionStorage?.getItem(GRAPH_PREFS_KEY);
    if (!raw) return;
    const prefs = JSON.parse(raw);
    if (typeof prefs?.scope === 'string') state.graph.scope = prefs.scope;
    state.graph.scopeTouched = prefs?.scopeTouched === true;
    if (typeof prefs?.liveOnly === 'boolean') state.graph.liveOnly = prefs.liveOnly;
    if (typeof prefs?.spotlight === 'boolean') state.graph.spotlight = prefs.spotlight;
  } catch { /* corrupt or unavailable: fall back to defaults */ }
}

export function renderGraph(container, issues, byId, controlsContainer) {
  const freshGraph = state.graph === undefined;
  state.graph ??= { scope: '', liveOnly: false, spotlight: false, focusId: null, scopeTouched: false };
  if (freshGraph) restoreGraphPrefs();
  const list = issues ?? [];
  // Until the user picks a scope, default to the smallest epic by
  // scope size (priority, then id, breaks ties): the unscoped hairball
  // of every issue is not readable, and a first-by-priority epic can
  // be a 97-issue mega-epic. A scoped layering is the view the graph
  // is for.
  const firstEpicId = list
    .filter((issue) => issue && (issue.issue_type ?? issue.type) === 'epic'
      && !(Array.isArray(issue.labels) && issue.labels.includes('archived')))
    .sort((a, b) => (graphScope(list, a.id).nodes.length - graphScope(list, b.id).nodes.length)
      || ((a.priority ?? 2) - (b.priority ?? 2))
      || (String(a.id) < String(b.id) ? -1 : String(a.id) > String(b.id) ? 1 : 0))[0]?.id;
  const effectiveScope = state.graph.scopeTouched
    ? (state.graph.scope || undefined)
    : (state.graph.scope || firstEpicId || undefined);
  const layout = graphLayout(list, { epicId: effectiveScope, liveOnly: state.graph.liveOnly });
  const nodeIds = new Set(layout.nodes.map((node) => node.id));
  const spotlightActive = state.graph.spotlight && present(state.graph.focusId) && nodeIds.has(state.graph.focusId);
  const focus = spotlightActive
    ? graphNeighborhood(list, nodeIds, state.graph.focusId)
    : null;
  const active = spotlightActive
    ? (focus.all.size ? focus.all : new Set([state.graph.focusId]))
    : null;
  const rerender = () => renderGraph(container, list, byId, controlsContainer);
  // The fit is defined once the SVG exists, below; the Center button in
  // the top-bar controls calls through this ref so it can be built first.
  const fitRef = { fn: () => {} };
  const zoomRef = { fn: () => {} };

  if (controlsContainer) {
    controlsContainer.replaceChildren();
    const scope = document.createElement('select');
    scope.id = 'graph-scope';
    scope.setAttribute('aria-label', 'Graph scope');
    const allOption = document.createElement('option');
    allOption.value = '';
    allOption.textContent = 'All issues';
    scope.append(allOption);
    const epics = list
      .filter((issue) => issue && (issue.issue_type ?? issue.type) === 'epic'
        && !(Array.isArray(issue.labels) && issue.labels.includes('archived')))
      .sort((a, b) => ((a.priority ?? 2) - (b.priority ?? 2))
        || (String(a.id) < String(b.id) ? -1 : String(a.id) > String(b.id) ? 1 : 0));
    for (const epic of epics) {
      const option = document.createElement('option');
      option.value = String(epic.id);
      option.textContent = `${epic.id} · ${epic.title ?? epic.id}`;
      scope.append(option);
    }
    scope.value = effectiveScope ?? '';
    scope.addEventListener('change', () => {
      state.graph.scope = scope.value;
      state.graph.scopeTouched = true;
      state.graph.focusId = null;
      persistGraphPrefs();
      rerender();
    });
    const scopeField = document.createElement('label');
    scopeField.className = 'select';
    const scopeLabel = document.createElement('span');
    scopeLabel.className = 'small';
    scopeLabel.textContent = 'Scope';
    scopeField.append(scopeLabel, scope);
    controlsContainer.append(scopeField);
    const checkbox = (id, labelText, checked, onChange, hint) => {
      const label = document.createElement('label');
      label.className = 'graph-check';
      if (hint) label.title = hint;
      const input = document.createElement('input');
      input.type = 'checkbox';
      input.id = id;
      input.checked = checked;
      input.addEventListener('change', onChange);
      const text = document.createElement('span');
      text.textContent = labelText;
      label.append(input, text);
      if (!hint) return label;
      // Visible hint, not just a hover tooltip: touch has no hover.
      const wrap = document.createElement('span');
      wrap.className = 'graph-check-wrap';
      const hintEl = document.createElement('span');
      hintEl.className = 'graph-check-hint';
      hintEl.textContent = hint;
      wrap.append(label, hintEl);
      return wrap;
    };
    controlsContainer.append(checkbox('graph-spotlight', 'Spotlight dependencies', state.graph.spotlight, (event) => {
      state.graph.spotlight = event.target.checked;
      state.graph.focusId = null;
      persistGraphPrefs();
      rerender();
    }, 'Highlight chains'));
    controlsContainer.append(checkbox('graph-live', 'Live dependencies only', state.graph.liveOnly, (event) => {
      state.graph.liveOnly = event.target.checked;
      state.graph.focusId = null;
      persistGraphPrefs();
      rerender();
    }, 'Hide closed & unlinked'));
    const center = document.createElement('button');
    center.type = 'button';
    center.id = 'graph-center';
    center.className = 'btn';
    center.textContent = 'Center';
    center.addEventListener('click', () => fitRef.fn());
    const zoomReadout = document.createElement('span');
    zoomReadout.id = 'graph-zoom';
    zoomReadout.className = 'small';
    zoomReadout.setAttribute('aria-label', 'Graph zoom');
    zoomReadout.setAttribute('aria-live', 'polite');
    const zoomOut = document.createElement('button');
    zoomOut.type = 'button';
    zoomOut.className = 'btn';
    zoomOut.setAttribute('aria-label', 'Zoom out');
    const minusIcon = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    minusIcon.setAttribute('class', 'icon icon-16');
    minusIcon.setAttribute('aria-hidden', 'true');
    const minusUse = document.createElementNS('http://www.w3.org/2000/svg', 'use');
    minusUse.setAttribute('href', '#icon-minus');
    minusIcon.append(minusUse);
    zoomOut.append(minusIcon);
    zoomOut.addEventListener('click', () => zoomRef.fn(1 / 1.25));
    const zoomIn = document.createElement('button');
    zoomIn.type = 'button';
    zoomIn.className = 'btn';
    zoomIn.setAttribute('aria-label', 'Zoom in');
    const plusIcon = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    plusIcon.setAttribute('class', 'icon icon-16');
    plusIcon.setAttribute('aria-hidden', 'true');
    const plusUse = document.createElementNS('http://www.w3.org/2000/svg', 'use');
    plusUse.setAttribute('href', '#icon-plus');
    plusIcon.append(plusUse);
    zoomIn.append(plusIcon);
    zoomIn.addEventListener('click', () => zoomRef.fn(1.25));
    const zoomGroup = document.createElement('span');
    zoomGroup.className = 'graph-zoom-group';
    zoomGroup.append(zoomOut, zoomIn, center, zoomReadout);
    controlsContainer.append(zoomGroup);
  }

  container.replaceChildren();
  const header = document.createElement('div');
  header.className = 'graph-header';
  const heading = document.createElement('h2');
  heading.textContent = 'Dependency graph';
  header.append(heading);
  const subtitle = document.createElement('span');
  subtitle.className = 'graph-subtitle';
  subtitle.textContent = state.graph.spotlight
    ? 'Select an issue to highlight its blocked-by and parent-child chains; select it again to open it.'
    : 'Select an issue to open it. Drag to pan, scroll to zoom. Tab to the graph, then arrow keys pan and +/− zoom.';
  if (state.graph.liveOnly) subtitle.textContent += ' Live dependencies only: closed and unlinked issues are hidden.';
  subtitle.append(document.createTextNode(` · ${layout.nodes.length} issues shown`));
  if (!effectiveScope && layout.nodes.length > 50) {
    subtitle.append(document.createTextNode(' · Scope to an epic to read the graph.'));
  }
  if (layout.hidden > 0) {
    const hidden = document.createElement('span');
    hidden.textContent = ` · ${layout.hidden} hidden by filter`;
    hidden.title = 'Turn off Live dependencies only to include closed and unlinked issues.';
    subtitle.append(hidden);
  }
  header.append(subtitle);
  container.append(header);

  if (state.graph.spotlight) {
    const row = document.createElement('div');
    row.className = 'graph-spotlight-row';
    if (spotlightActive) {
      const clear = document.createElement('button');
      clear.type = 'button';
      clear.id = 'graph-spotlight-clear';
      clear.className = 'btn';
      clear.textContent = `${state.graph.focusId} · ${focus.up} upstream · ${focus.down} downstream`;
      clear.addEventListener('click', () => {
        state.graph.focusId = null;
        rerender();
      });
      row.append(clear);
      const open = document.createElement('button');
      open.type = 'button';
      open.className = 'btn';
      open.textContent = `Open ${state.graph.focusId}`;
      open.addEventListener('click', () => { void openDrawer(state.graph.focusId); });
      row.append(open);
    } else {
      const hint = document.createElement('p');
      hint.className = 'graph-spotlight-hint';
      hint.textContent = 'Choose an issue to highlight its blocked-by and parent-child chains.';
      row.append(hint);
    }
    container.append(row);
  }

  const canvas = document.createElement('div');
  canvas.className = 'graph-canvas';
  container.append(canvas);

  if (layout.nodes.length === 0) {
    const empty = emptyState(state.graph.liveOnly && layout.considered > 0
      ? 'No live dependencies'
      : 'No issues to show');
    if (state.graph.liveOnly && layout.considered > 0) {
      const showAll = document.createElement('button');
      showAll.type = 'button';
      showAll.className = 'btn';
      showAll.textContent = 'Show all issues';
      showAll.addEventListener('click', () => {
        state.graph.liveOnly = false;
        rerender();
      });
      empty.append(showAll);
    }
    canvas.append(empty);
    return;
  }

  const svg = svgElement('svg', { class: 'graph-svg', role: 'group', 'aria-label': 'Dependency graph' });
  svg.setAttribute('tabindex', '0');
  const viewKey = graphViewKey(layout.nodes, { scope: effectiveScope, liveOnly: state.graph.liveOnly });
  const view = state.graphView && state.graphViewKey === viewKey ? { ...state.graphView } : { x: 0, y: 0, k: 1 };
  const saveView = () => { state.graphView = { ...view }; state.graphViewKey = viewKey; };
  const viewport = svgElement('g', { class: 'graph-viewport' });
  svg.append(viewport);

  const background = svgElement('rect', { class: 'graph-background', x: -10000, y: -10000, width: 20000, height: 20000 });
  viewport.append(background);

  for (const edge of layout.edges) {
    const classes = ['graph-edge'];
    if (edge.kind === 'blocking') classes.push('graph-edge-blocking');
    else if (edge.kind === 'related') classes.push('graph-edge-related');
    if (spotlightActive && !focus.edgeIds.has(`${edge.to}->${edge.from}:${edge.type}`)) {
      classes.push('graph-edge-dim');
    }
    viewport.append(svgElement('line', { class: classes.join(' '), x1: edge.x1, y1: edge.y1, x2: edge.x2, y2: edge.y2 }));
  }

  for (const node of layout.nodes) {
    const issue = node.issue;
    const group = svgElement('g', { class: 'graph-node', 'data-id': String(node.id), tabindex: '0', role: 'button', 'aria-label': state.graph.spotlight ? `Spotlight ${String(issue.title ?? node.id)}` : `Open ${String(issue.title ?? node.id)}` });
    if (spotlightActive && node.id === state.graph.focusId) group.classList.add('is-selected');
    if (active && !active.has(node.id)) group.style.opacity = '0.2';
    const title = svgElement('title');
    title.textContent = `${node.id} — ${issue.title ?? ''}`;
    group.append(title);
    const foreign = svgElement('foreignObject', { x: node.x, y: node.y, width: node.width, height: node.height });
    const card = document.createElement('div');
    card.className = 'graph-node-card';
    const top = document.createElement('div');
    top.className = 'graph-node-top';
    const dot = document.createElement('span');
    dot.className = `dot dot-${statusTone(effectiveStatus(issue, byId))}`;
    dot.setAttribute('aria-hidden', 'true');
    const idEl = document.createElement('span');
    idEl.className = 'graph-node-id';
    idEl.textContent = String(node.id);
    const type = issue?.issue_type ?? issue?.type;
    const icon = document.createElement('svg');
    icon.className = 'icon icon-16';
    icon.setAttribute('aria-hidden', 'true');
    const use = document.createElement('use');
    use.setAttribute('href', `#icon-${GRAPH_TYPE_ICONS[type] ?? 'circle'}`);
    icon.append(use);
    top.append(dot, idEl, icon);
    card.append(top);
    if (node.outside) {
      const chip = document.createElement('div');
      chip.className = 'graph-node-chip';
      chip.textContent = 'Outside epic';
      card.append(chip);
    }
    const nodeTitle = document.createElement('p');
    nodeTitle.className = 'graph-node-title';
    nodeTitle.textContent = graphDisplayTitle(issue.title);
    card.append(nodeTitle);
    const metaParts = [displayStatus(effectiveStatus(issue, byId)), typeLabel(type)].filter(present);
    if (metaParts.length) {
      const meta = document.createElement('p');
      meta.className = 'graph-node-meta';
      meta.textContent = metaParts.join(' · ');
      card.append(meta);
    }
    foreign.append(card);
    group.append(foreign);
    const activate = () => {
      if (state.graph.spotlight) {
        // First selection spotlights; selecting the focused issue again
        // (click or Enter/Space) opens it, so the drawer needs no mouse.
        if (state.graph.focusId === node.id) void openDrawer(node.id);
        else {
          state.graph.focusId = node.id;
          rerender();
        }
      } else {
        void openDrawer(node.id);
      }
    };
    group.addEventListener('click', activate);
    group.addEventListener('dblclick', () => {
      if (state.graph.spotlight) void openDrawer(node.id);
    });
    group.addEventListener('keydown', (event) => {
      if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); activate(); }
    });
    viewport.append(group);
  }

  const syncZoom = () => {
    const readout = document.getElementById('graph-zoom');
    if (readout) readout.textContent = `Zoom ${Math.round(view.k * 100)}%`;
  };
  const zoom = (...args) => { graphZoom(...args); syncZoom(); saveView(); };
  const panBy = (dx, dy) => {
    view.x += dx;
    view.y += dy;
    graphApplyTransform(viewport, view);
    saveView();
  };
  const fit = (force = false) => {
    const w = canvas.clientWidth;
    const h = canvas.clientHeight;
    if (!(w > 0 && h > 0) || layout.nodes.length === 0) return;
    if (!force && state.graphView && state.graphViewKey === viewKey) {
      graphApplyTransform(viewport, view);
      return;
    }
    let minX = Infinity; let minY = Infinity; let maxX = -Infinity; let maxY = -Infinity;
    for (const node of layout.nodes) {
      minX = Math.min(minX, node.x);
      minY = Math.min(minY, node.y);
      maxX = Math.max(maxX, node.x + node.width);
      maxY = Math.max(maxY, node.y + node.height);
    }
    const bboxW = maxX - minX;
    const bboxH = maxY - minY;
    if (!(bboxW > 0 && bboxH > 0)) return;
    // On a phone the canvas pans instead of becoming an unreadable
  // strip; narrow canvases may go lower so something is visible.
  // Small layouts fit tighter so the right half does not sit empty.
  view.k = Math.min(1, Math.max(w < 480 ? (layout.nodes.length <= 10 ? 0.5 : 0.25) : 0.7, Math.min(w / bboxW, h / bboxH) * (layout.nodes.length <= 10 ? 1 : 0.8)));
    view.x = (w - bboxW * view.k) / 2 - minX * view.k;
    view.y = (h - bboxH * view.k) / 2 - minY * view.k;
    graphApplyTransform(viewport, view);
    saveView();
  };
  fitRef.fn = () => fit(true);
  zoomRef.fn = (factor) => zoom(viewport, view, factor, canvas.clientWidth / 2, canvas.clientHeight / 2);

  let drag = null;
  let dragged = false;
  const pointers = new Map();
  svg.addEventListener('pointerdown', (event) => {
    if (event.target !== svg && event.target !== background) return;
    pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    drag = { startX: event.clientX, startY: event.clientY, x: view.x, y: view.y };
    dragged = false;
    svg.setPointerCapture?.(event.pointerId);
  });
  svg.addEventListener('pointermove', (event) => {
    if (!pointers.has(event.pointerId)) return;
    const previous = pointers.get(event.pointerId);
    const other = [...pointers.entries()].find(([id]) => id !== event.pointerId)?.[1];
    pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pointers.size === 2 && other) {
      // Two pointers: pinch zoom about the midpoint, no pan.
      const oldDist = Math.hypot(other.x - previous.x, other.y - previous.y);
      const newDist = Math.hypot(other.x - event.clientX, other.y - event.clientY);
      if (oldDist > 0) {
        const rect = svg.getBoundingClientRect();
        zoom(viewport, view, newDist / oldDist, (a.x + b.x) / 2 - rect.left, (a.y + b.y) / 2 - rect.top);
      }
      dragged = true;
      return;
    }
    if (!drag) return;
    if (Math.abs(event.clientX - drag.startX) > 3 || Math.abs(event.clientY - drag.startY) > 3) dragged = true;
    view.x = drag.x + (event.clientX - drag.startX);
    view.y = drag.y + (event.clientY - drag.startY);
    graphApplyTransform(viewport, view);
  });
  const endDrag = () => {
    drag = null;
    if (pointers.size <= 1) pointers.clear();
  };
  svg.addEventListener('pointerup', endDrag);
  svg.addEventListener('pointercancel', endDrag);
  svg.addEventListener('click', (event) => {
    if (dragged) { dragged = false; return; }
    if ((event.target === svg || event.target === background) && state.graph.spotlight && state.graph.focusId) {
      state.graph.focusId = null;
      rerender();
    }
  });
  svg.addEventListener('wheel', (event) => {
    event.preventDefault();
    const rect = svg.getBoundingClientRect();
    zoom(viewport, view, event.deltaY < 0 ? 1.1 : 1 / 1.1, event.clientX - rect.left, event.clientY - rect.top);
  }, { passive: false });
  svg.addEventListener('keydown', (event) => {
    const step = event.shiftKey ? 96 : 24;
    switch (event.key) {
      case 'ArrowLeft': event.preventDefault(); panBy(step, 0); break;
      case 'ArrowRight': event.preventDefault(); panBy(-step, 0); break;
      case 'ArrowUp': event.preventDefault(); panBy(0, step); break;
      case 'ArrowDown': event.preventDefault(); panBy(0, -step); break;
      case '+': case '=': event.preventDefault(); zoom(viewport, view, 1.1, canvas.clientWidth / 2, canvas.clientHeight / 2); break;
      case '-': case '_': event.preventDefault(); zoom(viewport, view, 1 / 1.1, canvas.clientWidth / 2, canvas.clientHeight / 2); break;
      case '0': event.preventDefault(); fit(true); break;
      default: break;
    }
  });
  canvas.append(svg);

  const legend = document.createElement('div');
  legend.className = 'graph-legend';
  legend.setAttribute('role', 'img');
  legend.setAttribute('aria-label', 'Edge kinds: blocked by, parent-child, related');
  for (const [swatchClass, label] of [
    ['graph-legend-swatch-blocking', 'Blocked by'],
    ['graph-legend-swatch-parent-child', 'Child of'],
    ['graph-legend-swatch-related', 'Related'],
  ]) {
    const item = document.createElement('span');
    item.className = 'graph-legend-item';
    const swatch = document.createElement('span');
    swatch.className = `graph-legend-swatch ${swatchClass}`;
    item.append(swatch, document.createTextNode(label));
    legend.append(item);
  }
  // A static row below the canvas, never an overlay on the nodes.
  container.append(legend);

  const restored = Boolean(state.graphView && state.graphViewKey === viewKey);
  fit();
  syncZoom();
  // The first fit can run before the flex layout settles (the canvas
  // height grows as the page lays out), leaving the nodes top-aligned.
  // Refit once, on the next frame, only when this render did not
  // restore a saved view — a user's pan is never reset.
  if (!restored && typeof requestAnimationFrame === 'function') {
    requestAnimationFrame(() => { fit(true); syncZoom(); });
  }
}

function showFetchError(error) {
  // Above the views in the page column, so it shows whichever view is
  // active — not only the board.
  const host = document.querySelector?.('.page') ?? document.body;
  let banner = host.querySelector?.('.fetch-error');
  if (!banner) {
    banner = document.createElement('p');
    banner.className = 'fetch-error';
    banner.setAttribute('role', 'alert');
    host.prepend(banner);
  }
  banner.replaceChildren();
  const message = document.createElement('span');
  const status = error?.status;
  if (!state.loaded) {
    message.textContent = 'Could not load issues. Check your connection and try again.';
  } else {
    message.textContent = (status === 502 || status === undefined)
      ? 'The tracker could not be reached. Showing the last loaded issues.'
      : status >= 500
        ? 'The tracker returned an error. Showing the last loaded issues.'
        : 'Could not load issues. Showing the last loaded issues.';
  }
  const retry = document.createElement('button');
  retry.type = 'button';
  retry.className = 'btn';
  retry.textContent = 'Retry';
  retry.addEventListener('click', () => { void load(); });
  banner.append(message, retry);
}

function clearFetchError() {
  document.querySelector?.('.page .fetch-error')?.remove();
}

const state = {
  api: new BoardApi(),
  issues: [],
  loaded: false,
  lastUpdated: undefined,
  signedIn: false,
  loadFailed: false,
  byId: new Map(),
  filters: { q: '', status: '', type: '', priority: '', epic: '' },
  graph: { scope: '', liveOnly: false, spotlight: false, focusId: null, scopeTouched: false },
  view: 'board',
  lastView: 'board',
  epicsId: undefined,
  issueId: undefined,
  issueShowAttemptedFor: undefined,
  issueShowInFlightFor: undefined,
  issueShowFailedFor: undefined,
  issueShowFailure: undefined,
  issueShowCache: new Map(),
  drawerId: undefined,
};

function currentFilters() {
  const read = (id) => document.getElementById(id)?.value ?? '';
  return {
    q: read('search'),
    status: read('filter-status'),
    type: read('filter-type'),
    priority: read('filter-priority'),
    epic: read('filter-epic'),
  };
}

// The value a rebuilt select should hold: the current filter when it
// is still among the values, else ''. Keeping this single decision in
// one place lets populateFilters write the same value back into
// state.filters, so the select and the filter cannot diverge when a
// status, type or epic disappears on a refresh.
export function syncFilterValue(values, current) {
  if (!present(current)) return '';
  return (values ?? []).some((value) => present(value) && String(value) === String(current)) ? String(current) : '';
}

function populateSelect(select, entries, current) {
  if (!select) return syncFilterValue(entries?.map((entry) => entry.value), current);
  const first = select.querySelector('option[value=""]');
  select.replaceChildren();
  if (first) select.append(first);
  for (const entry of entries ?? []) {
    if (!present(entry?.value)) continue;
    const option = document.createElement('option');
    option.value = String(entry.value);
    option.textContent = present(entry.text) ? String(entry.text) : String(entry.value);
    select.append(option);
  }
  const effective = syncFilterValue(entries?.map((entry) => entry.value), current);
  select.value = effective;
  return effective;
}

function populateFilters() {
  const statuses = [...new Set(state.issues.map((i) => i.status).filter(present))];
  state.filters.status = populateSelect(
    document.getElementById('filter-status'),
    statusFilterOptions(statuses),
    state.filters.status,
  );
  const types = [...new Set(state.issues.map((i) => i.issue_type ?? i.type).filter(present))];
  state.filters.type = populateSelect(
    document.getElementById('filter-type'),
    types.map((value) => ({ value, text: typeLabel(value) })),
    state.filters.type,
  );
  state.filters.priority = populateSelect(
    document.getElementById('filter-priority'),
    [0, 1, 2, 3, 4].map((value) => ({ value: String(value), text: priorityLabel(value) })),
    state.filters.priority,
  );
  const epics = state.issues.filter((i) => (i.issue_type ?? i.type) === 'epic');
  state.filters.epic = populateSelect(
    document.getElementById('filter-epic'),
    epics.map((epic) => ({ value: epic.id, text: epic.title ?? epic.id })),
    state.filters.epic,
  );
}

// An issue known from the loaded list wins; a successful api.show
// fallback is cached so a re-render does not lose it to the loading
// state (the once-per-id attempt guard would block a refetch).
function lookupKnownIssue(id) {
  const fromList = state.byId instanceof Map ? state.byId.get(id)
    : state.issues.find((entry) => entry && String(entry.id) === String(id));
  return fromList ?? state.issueShowCache?.get(id);
}

function render() {
  // Preserve keyboard focus across the full rebuild: remember the
  // focused control/card, then focus its replacement.
  const active = typeof document !== 'undefined' ? document.activeElement : null;
  const focusKey = active instanceof Element
    ? (active.id ? `#${CSS.escape(active.id)}`
      : active.dataset?.id ? `.card[data-id="${CSS.escape(active.dataset.id)}"], .graph-node[data-id="${CSS.escape(active.dataset.id)}"], .task-row[data-id="${CSS.escape(active.dataset.id)}"], .epic-row[data-id="${CSS.escape(active.dataset.id)}"]`
      : null)
    : null;
  populateFilters();
  const container = document.getElementById('board');
  if (container) {
    clearFetchError(container);
    if (!state.loaded) {
      container.replaceChildren(emptyState(state.loadFailed ? 'Could not load issues' : 'Loading issues…'));
    } else {
      renderBoard(container, state.issues, state.byId, state.filters);
    }
  }
  const graphContainer = document.getElementById('graph');
  if (graphContainer) renderGraph(graphContainer, state.issues, state.byId, document.getElementById('graph-controls'));
  const needsYouContainer = document.getElementById('needs-you');
  if (needsYouContainer) renderNeedsYou(needsYouContainer, state.issues, state.byId);
  const epicsContainer = document.getElementById('epics');
  if (epicsContainer) {
    if (!state.loaded) {
      epicsContainer.replaceChildren(emptyState(state.loadFailed ? 'Could not load issues' : 'Loading issues…'));
    } else {
      renderEpics(epicsContainer, state.issues, state.byId);
    }
  }
  const issueContainer = document.getElementById('issue-page');
  if (issueContainer && present(state.issueId)) {
    const known = lookupKnownIssue(state.issueId);
    const heading = document.querySelector('.page-head h1');
    if (known) {
      if (heading) heading.textContent = known.title ?? 'Task';
      state.issueShowAttemptedFor = undefined;
      state.issueShowFailedFor = undefined;
      renderIssuePage(issueContainer, known, state.issues, state.byId);
    } else if (!state.loaded) {
      if (heading) heading.textContent = 'Task';
      issueContainer.replaceChildren(emptyState(state.loadFailed ? 'Could not load issues' : 'Loading issues…'));
    } else if (state.issueShowFailedFor === state.issueId) {
      if (heading) heading.textContent = 'Task';
      issueContainer.replaceChildren(emptyState(
        issueShowFailureMessage(state.issueShowFailure, state.issueId)));
    } else {
      if (heading) heading.textContent = 'Task';
      issueContainer.replaceChildren(emptyState('Loading issue…'));
      void fetchIssuePage(state.issueId);
    }
  }
  const count = document.getElementById('needs-you-count');
  if (count) {
    const n = needsYouCount(state.issues, state.byId);
    count.textContent = String(n);
    count.classList.toggle('has-items', n > 0);
  }
  if (focusKey) {
    const replacement = document.querySelector(focusKey);
    if (replacement && replacement !== active) replacement.focus({ preventScroll: true });
  }
}

// The dedicated page falls back to `api.show` only when the id is
// absent from the loaded list, and only once per id: the loading
// state is shown first, then not-found on 404/422, an error otherwise
// (see issueShowFailureMessage).
async function fetchIssuePage(id) {
  if (state.issueShowAttemptedFor === id || state.issueShowInFlightFor === id) return;
  state.issueShowAttemptedFor = id;
  state.issueShowInFlightFor = id;
  try {
    const result = await state.api.show(id);
    if (state.issueId !== id) return;
    const issue = Array.isArray(result) ? result[0] : result?.issues?.[0] ?? result;
    if (!issue) {
      state.issueShowFailedFor = id;
      state.issueShowFailure = 404;
      render();
      return;
    }
    state.issueShowCache.set(id, issue);
    const container = document.getElementById('issue-page');
    const heading = document.querySelector('.page-head h1');
    if (heading) heading.textContent = issue?.title ?? 'Task';
    if (container) renderIssuePage(container, issue, state.issues, state.byId);
  } catch (error) {
    if (state.issueId !== id) return;
    state.issueShowFailedFor = id;
    state.issueShowFailure = error instanceof ApiError ? error.status : undefined;
    render();
  } finally {
    if (state.issueShowInFlightFor === id) state.issueShowInFlightFor = undefined;
  }
}

async function load() {
  const refreshButton = document.getElementById('refresh');
  const updated = document.getElementById('last-updated');
  if (refreshButton) refreshButton.disabled = true;
  if (updated) updated.textContent = 'Updating…';
  try {
    const result = await state.api.list();
    const issues = Array.isArray(result) ? result : result?.issues ?? [];
    state.issues = issues;
    state.byId = new Map(issues.map((issue) => [issue.id, issue]));
    state.loaded = true;
    state.lastUpdated = new Date();
    if (updated) updated.textContent = `Updated ${state.lastUpdated.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}`;
    render();
    return true;
  } catch (error) {
    // Keep the previous list; only report the failure. On the first
    // load there is nothing to keep, so the Loading state gives way
    // to the error state instead of spinning forever.
    state.loadFailed = !state.loaded;
    if (updated) {
      updated.textContent = state.lastUpdated
        ? `Update failed — last updated ${state.lastUpdated.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}`
        : '';
    }
    render();
    showFetchError(error);
    return false;
  } finally {
    if (refreshButton) refreshButton.disabled = false;
  }
}

// Re-fetch immediately after a write, then again past the Worker read
// cache so the board converges on post-write state.
export async function refreshAfterWrite() {
  await load();
  setTimeout(() => { void load(); }, cacheTtlMs());
}

export function isDroppableColumn(columnId) {
  return COLUMNS.find((column) => column.id === columnId)?.droppable === true;
}

// The column a status alone places an issue in, without the dependency
// derivation `columnOf` needs `byId` for. Used only to recognise a
// drop onto the column the issue already sits in.
function currentColumnId(issue) {
  switch (issue?.status) {
    case 'deferred': return 'backlog';
    case 'pinned': return 'pinned';
    case 'open': case 'ready': return 'ready';
    case 'in_progress': case 'hooked': return 'in_progress';
    case 'review': return 'review';
    case 'closed': return 'done';
    case 'blocked': return 'blocked';
    default: return issue?.status === undefined ? undefined : `status:${issue.status}`;
  }
}

// What dropping an issue on a column writes. `done` closes, the other
// droppable columns update to their `dropStatus` (`ready` writes
// `"open"`); Blocked, unknown-status and non-droppable columns, and a
// drop onto the current column, write nothing.
export function dropAction(columnId, issue) {
  if (!issue) return null;
  if (columnId === currentColumnId(issue)) return null;
  const column = COLUMNS.find((entry) => entry.id === columnId);
  if (!column?.droppable) return null;
  if (columnId === 'done') return { kind: 'close', body: {} };
  if (column.dropStatus) return { kind: 'update', body: { status: column.dropStatus } };
  return null;
}

// One option per read-surface word: `ready` writes `open` (the
// dropStatus precedent), so Open and Ready are never separate choices
// in the UI. `blocked` is deliberately absent: it is derived from open
// blockers, never written. A derived status shows display-only, like
// `closed`.
export const DRAWER_STATUSES = Object.freeze([
  { value: 'open', label: 'Ready' },
  { value: 'in_progress', label: 'In progress' },
  { value: 'deferred', label: 'Backlog' },
  { value: 'pinned', label: 'Pinned' },
  { value: 'review', label: 'In review' },
]);

// The drawer status select's options: a current status that is not in
// DRAWER_STATUSES (e.g. `closed`, or an unknown status) is prepended
// as a display-only option so the select is never blank; patchBody
// still refuses to send `closed`. A stored `ready` is the Ready option.
export function drawerStatusOptions(current) {
  const options = DRAWER_STATUSES.map((entry) => ({ ...entry, displayOnly: false }));
  if (present(current) && String(current) !== 'ready' && !DRAWER_STATUSES.some((entry) => entry.value === String(current))) {
    return [{ value: String(current), label: displayStatus(current), displayOnly: true }, ...options];
  }
  return options;
}

// The drawer shows a close reason only when one was really recorded:
// `bd` writes the placeholder `"Closed"` for a bare close.
export function drawerFields(issue) {
  const reason = issue?.close_reason;
  if (!present(reason) || reason === 'Closed') return {};
  return { closeReason: reason };
}

// Dependency records arrive in two shapes: the list's flat
// `type`/`depends_on_id` and the show record's `dependency_type`/`id`
// (possibly expanding the target with a title). Normalise both.
export function dependencyRecords(issue) {
  if (!Array.isArray(issue?.dependencies)) return [];
  const records = [];
  for (const dep of issue.dependencies) {
    if (!dep || typeof dep !== 'object') continue;
    const kind = dep.type ?? dep.dependency_type;
    const targetId = dep.depends_on_id ?? dep.id;
    if (targetId === undefined || targetId === null || targetId === '') continue;
    records.push({ kind, targetId, targetTitle: present(dep.title) ? dep.title : undefined });
  }
  return records;
}

// Empty representations compare equal: the drawer renders an absent
// `labels` as an empty input (parsed to `[]`), an absent assignee as
// `''`, and an absent status as the select's `'open'` default. Without
// normalising, a no-op Save would look like a change on all three.
function normalizeLabels(labels) {
  return Array.isArray(labels) ? labels : [];
}

function normalizeAssignee(assignee) {
  return assignee === undefined || assignee === null ? '' : assignee;
}

function labelsEqual(a, b) {
  const left = normalizeLabels(a);
  const right = normalizeLabels(b);
  return left.length === right.length && left.every((label, i) => label === right[i]);
}

// The PATCH body for a drawer edit. With a current issue, only fields
// that actually changed are sent; without one, every present field is.
// `status: 'closed'` is never sent: closing goes through Close.
export function patchBody(changes, current) {
  const body = {};
  if (!changes || typeof changes !== 'object') return body;
  if (present(changes.status) && changes.status !== 'closed') {
    const currentStatus = current === undefined ? undefined : (current.status ?? 'open');
    const sameStatus = (a, b) => (a === 'ready' ? 'open' : a) === (b === 'ready' ? 'open' : b);
    if (currentStatus === undefined || !sameStatus(changes.status, currentStatus)) body.status = changes.status;
  }
  if (changes.labels !== undefined) {
    if (current === undefined || !labelsEqual(changes.labels, current.labels)) body.labels = changes.labels;
  }
  if (changes.assignee !== undefined) {
    const currentAssignee = current === undefined ? undefined : normalizeAssignee(current.assignee ?? current.owner);
    if (currentAssignee === undefined || changes.assignee !== currentAssignee) body.assignee = changes.assignee;
  }
  return body;
}

// A datalist of values already in the loaded list, so assignee and
// label fields suggest without forbidding free text.
function suggestionList(id, values) {
  const list = document.createElement('datalist');
  list.id = id;
  for (const value of values) {
    const option = document.createElement('option');
    option.value = value;
    list.append(option);
  }
  return list;
}

function assigneeSuggestions() {
  return [...new Set((state.issues ?? []).map((issue) => issue?.assignee ?? issue?.owner).filter((value) => typeof value === 'string' && value))].sort();
}

function labelSuggestions() {
  return [...new Set((state.issues ?? []).flatMap((issue) => Array.isArray(issue?.labels) ? issue.labels : []))].sort();
}

// The POST /api/issues body from raw form values: exactly the contract's
// create fields, title trimmed, empty optionals omitted. An empty or
// blank title yields no body, so the caller can keep the form as-is.
export function createBody(values) {
  const title = typeof values?.title === 'string' ? values.title.trim() : '';
  if (!title) return {};
  const body = { title };
  if (present(values.description)) body.description = values.description;
  if (present(values.type)) body.type = values.type;
  if (present(values.priority)) {
    body.priority = /^-?\d+$/.test(String(values.priority).trim()) ? Number(String(values.priority).trim()) : values.priority;
  }
  if (present(values.labels)) {
    const labels = String(values.labels).split(',').map((label) => label.trim()).filter(Boolean);
    if (labels.length) body.labels = labels;
  }
  if (present(values.assignee)) body.assignee = values.assignee;
  if (present(values.notes)) body.notes = values.notes;
  return body;
}

function defaultPendingStorage() {
  // localStorage survives a tab close, so a "change waiting" promise
  // holds after it; sessionStorage was the fallback of last resort.
  for (const name of ['localStorage', 'sessionStorage']) {
    const store = globalThis[name];
    if (store) return store;
  }
  const data = new Map();
  return {
    getItem: (key) => (data.has(key) ? data.get(key) : null),
    setItem: (key, value) => data.set(key, String(value)),
    removeItem: (key) => data.delete(key),
  };
}

function pendingStorage(api, options) {
  return options.storage ?? api.storage ?? defaultPendingStorage();
}

// The sign-in prompt and the error / pending banners are page-level
// notices. They are DOM-only; without a document (Node tests) the
// write path still stores the pending action and re-fetches.
function noticeElement(className) {
  if (typeof document === 'undefined' || !document.body) return null;
  let el = document.querySelector(`.${className}`);
  if (!el) {
    el = document.createElement('p');
    el.className = className;
    el.setAttribute('role', 'alert');
    // Inside the page column, above the views, not above the header.
    (document.querySelector('.page') ?? document.body).prepend(el);
  }
  return el;
}

const ACTION_SUCCESS = {
  create: 'Issue created.',
  update: 'Saved.',
  close: 'Issue closed.',
};

function showActionSuccess(action, undo) {
  const text = ACTION_SUCCESS[action?.kind];
  if (!text) return;
  const el = noticeElement('action-success');
  if (!el) return;
  el.replaceChildren();
  const message = document.createElement('span');
  message.textContent = text;
  el.append(message);
  if (undo?.apply) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'btn';
    button.textContent = 'Undo';
    button.addEventListener('click', async () => {
      el.remove();
      await undo.apply();
    });
    el.append(button);
    const dismiss = document.createElement('button');
    dismiss.type = 'button';
    dismiss.className = 'btn';
    dismiss.textContent = 'Dismiss';
    dismiss.addEventListener('click', () => removeNotice('action-success'));
    el.append(dismiss);
  } else {
    setTimeout(() => removeNotice('action-success'), 4000);
  }
}

function removeNotice(className) {
  if (typeof document === 'undefined') return;
  document.querySelector(`.${className}`)?.remove();
}

// Errors land inside the drawer or sheet that produced them (so they
// are visible while it is open), or in the page column when there is
// no such surface. Dismissable; focused when rendered in a surface.
// A `note` tone (no-op saves, same-column drops) is green and fades.
function showActionError(text, target, tone = 'error') {
  if (typeof document === 'undefined') return;
  const className = tone === 'note' ? 'action-note' : 'action-error';
  const parent = target ?? document.querySelector('.page') ?? document.body;
  if (!parent) return;
  let el = target
    ? target.querySelector(`:scope > .${className}`)
    : document.querySelector(`.${className}`);
  if (!el) {
    el = document.createElement('p');
    el.className = className;
    if (tone === 'error') el.setAttribute('role', 'alert');
    parent.prepend(el);
  }
  el.replaceChildren();
  const message = document.createElement('span');
  message.textContent = text;
  const dismiss = document.createElement('button');
  dismiss.type = 'button';
  dismiss.className = 'btn';
  dismiss.textContent = 'Dismiss';
  dismiss.setAttribute('aria-label', tone === 'note' ? 'Dismiss message' : 'Dismiss error');
  dismiss.addEventListener('click', () => el.remove());
  el.append(message, dismiss);
  if (tone === 'note') {
    setTimeout(() => el.remove(), 4000);
  } else {
    el.tabIndex = -1;
    el.focus({ preventScroll: true });
  }
}

function showSignInPrompt() {
  const el = noticeElement('signin-prompt');
  if (!el) return;
  el.replaceChildren();
  const url = typeof document !== 'undefined'
    ? document.documentElement?.getAttribute('data-signin-url') ?? ''
    : '';
  const message = document.createElement('span');
  message.textContent = 'Sign in with GitHub to make changes. ';
  el.append(message);
  if (url) {
    const link = document.createElement('a');
    link.href = url;
    link.textContent = 'Sign in';
    el.append(link);
  } else {
    const hint = document.createElement('span');
    hint.textContent = '1. Open this board’s main address in your browser — Cloudflare Access will ask you to sign in with GitHub. 2. Come back here and press Retry.';
    el.append(hint);
  }
}

function showPendingBanner(storage) {
  if (typeof document === 'undefined' || !document.body) return;
  const pending = takePendingAction(storage ?? pendingStorage(state.api, {}));
  if (!pending) {
    removeNotice('pending-banner');
    return;
  }
  const el = noticeElement('pending-banner');
  if (!el) return;
  el.replaceChildren();
  const message = document.createElement('span');
  message.textContent = `You have a change waiting: ${describePending(pending)}.${pendingCount(storage ?? pendingStorage(state.api, {})) > 1 ? ' More are queued behind it.' : ''} `;
  el.append(message);
  const retry = document.createElement('button');
  retry.type = 'button';
  retry.className = 'btn';
  retry.textContent = 'Retry';
  retry.addEventListener('click', async () => {
    await performAction(pending, { isRetry: true, storage });
    showPendingBanner(storage);
  });
  el.append(retry);
  const discard = document.createElement('button');
  discard.type = 'button';
  discard.className = 'btn';
  discard.textContent = 'Discard';
  let discardArmed = false;
  discard.addEventListener('click', () => {
    if (!discardArmed) {
      discardArmed = true;
      discard.textContent = 'Confirm discard';
      discard.focus();
      return;
    }
    clearPendingAction(storage ?? pendingStorage(state.api, {}));
    showPendingBanner(storage);
  });
  el.append(discard);
}

function syncSignInButton() {
  if (typeof document === 'undefined') return;
  const button = document.getElementById('signin');
  if (button) button.textContent = state.signedIn ? 'Signed in' : 'Sign in';
  try { sessionStorage.setItem('board-signed-in', state.signedIn ? '1' : ''); } catch { /* private mode */ }
}

function restoreSignInFlag() {
  try {
    if (sessionStorage.getItem('board-signed-in') === '1') { state.signedIn = true; syncSignInButton(); }
  } catch { /* private mode */ }
}

// The shared write path for drag-and-drop, the drawer and the New form.
// On success it re-fetches (the UI renders from re-fetched data, never
// from the payload sent). On `401` it stores the action and shows the
// sign-in prompt; a Retry that meets a second `401` clears the store
// and reports that sign-in did not grant write access. On `422` the
// server message is shown and nothing changes; on `502` the tracker is
// reported unreachable.
// How many changes are queued in storage (the pending queue).
function pendingCount(storage) {
  if (!storage || typeof storage.getItem !== 'function') return 1;
  try {
    const parsed = JSON.parse(storage.getItem('board-pending-action'));
    return Array.isArray(parsed) ? parsed.length : (parsed ? 1 : 0);
  } catch { return 1; }
}

// A plain-language name for a queued change, so the banner says what
// is waiting instead of only that something is.
export function describePending(action) {
  if (!action || typeof action !== 'object') return 'a change';
  const who = present(action.id) ? String(action.id) : 'an issue';
  switch (action.kind) {
    case 'create': return `create “${String(action.body?.title ?? 'an issue')}”`;
    case 'close': return `close ${who}`;
    case 'update': return present(action.body?.status) ? `move ${who} to ${displayStatus(action.body.status)}` : `update ${who}`;
    default: return 'a change';
  }
}

export async function performAction(action, options = {}) {
  if (!action || typeof action.kind !== 'string') return false;
  const api = options.api ?? state.api;
  const storage = pendingStorage(api, options);
  const isRetry = options.isRetry ?? false;
  const refresh = options.refresh ?? refreshAfterWrite;
  const errorTarget = options.errorTarget ?? null;
  let result;
  try {
    switch (action.kind) {
      case 'create':
        result = await api.create(action.body);
        break;
      case 'update':
        if (action.id === undefined || action.id === null) return false;
        result = await api.update(action.id, action.body);
        break;
      case 'close':
        if (action.id === undefined || action.id === null) return false;
        result = await api.close(action.id, action.body?.reason);
        break;
      default:
        return false;
    }
  } catch (error) {
    if (isSignInNeeded(error)) {
      state.signedIn = false;
      syncSignInButton();
      if (isRetry) {
        clearPendingAction(storage);
        removeNotice('pending-banner');
        showActionError('Sign-in did not grant write access.', errorTarget);
      } else {
        storePendingAction(storage, action);
        showSignInPrompt();
        showPendingBanner(storage);
        if (errorTarget) {
          showActionError('Sign in with GitHub to make changes. Your change is saved and will retry after sign-in.', errorTarget);
        }
      }
      return false;
    }
    if (error instanceof ApiError && error.status === 422) {
      showActionError(error.message, errorTarget);
      return false;
    }
    // Any other status gets plain language; server text is kept only
    // for 422, where it names the field that failed.
    const status = error instanceof ApiError ? error.status : undefined;
    showActionError(
      status === 403 ? 'You do not have permission to change this.'
        : status === 404 ? 'Issue not found.'
        : status === 409 ? 'The tracker changed since you loaded it. Refresh and try again.'
        : status >= 500 ? 'The tracker returned an error. Try again.'
        : 'The tracker could not be reached. Try again.',
      errorTarget);
    return false;
  }
  if (isRetry || JSON.stringify(takePendingAction(storage)) === JSON.stringify(action)) {
    clearPendingAction(storage);
  }
  removeNotice('signin-prompt');
  removeNotice('pending-banner');
  state.signedIn = true;
  syncSignInButton();
  const undo = options.undo ?? (typeof options.undoFactory === 'function' ? options.undoFactory(result) : undefined);
  showActionSuccess(action, undo);
  await refresh();
  return result ?? true;
}

const DEP_KIND_LABELS = {
  'parent-child': 'Child of',
  blocks: 'Blocked by',
  'conditional-blocks': 'Conditionally blocked by',
  'waits-for': 'Waits for',
  related: 'Related to',
  'relates-to': 'Related to',
  'discovered-from': 'Discovered from',
};

export function depKindLabel(kind) {
  if (!present(kind)) return 'Depends on';
  return DEP_KIND_LABELS[kind] ?? String(kind);
}

export function relativeTime(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return String(value);
  const days = Math.floor((Date.now() - date.getTime()) / 86_400_000);
  if (days < 0) return date.toLocaleDateString();
  if (days === 0) return 'today';
  if (days === 1) return 'yesterday';
  if (days < 30) return `${days} days ago`;
  return date.toLocaleDateString();
}

function drawerRow(label, value) {
  const row = document.createElement('p');
  const term = document.createElement('span');
  term.className = 'small';
  term.textContent = `${label}: `;
  const val = document.createElement('span');
  val.textContent = String(value);
  row.append(term, val);
  return row;
}

function field(labelText, control) {
  const wrap = document.createElement('div');
  wrap.className = 'field';
  const label = document.createElement('label');
  label.textContent = labelText;
  if (control.id) label.htmlFor = control.id;
  wrap.append(label, control);
  return wrap;
}

function textInput(id, value, placeholder) {
  const input = document.createElement('input');
  input.type = 'text';
  input.id = id;
  if (present(value)) input.value = String(value);
  if (placeholder) input.placeholder = placeholder;
  return input;
}

// After a drawer write, re-fetch both the drawer record and the board
// list; the UI renders from the re-fetched data, never from the payload.
async function refreshDrawerAndBoard() {
  await load();
  if (state.drawerId !== undefined) await fetchDrawer(state.drawerId);
}

async function fetchDrawer(id) {
  try {
    const result = await state.api.show(id);
    // `bd show --json` returns an array of one issue; the Worker may
    // return the object directly. Render the issue, never the array.
    renderDrawer(Array.isArray(result) ? result[0] : result?.issues?.[0] ?? result);
    return true;
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) {
      state.drawerId = undefined;
      const drawer = document.getElementById('drawer');
      if (drawer) drawer.hidden = true;
      showActionError('Issue not found.');
    } else {
      showActionError('The tracker could not be reached. Try again.');
    }
    return false;
  }
}

function renderDrawerLoading(id) {
  const drawer = document.getElementById('drawer');
  if (!drawer) return;
  state.drawerId = id;
  drawer.replaceChildren();
  drawer.hidden = false;
  drawer.setAttribute('role', 'dialog');
  drawer.setAttribute('aria-modal', 'true');
  drawer.setAttribute('aria-labelledby', 'drawer-heading');
  const head = document.createElement('div');
  head.className = 'drawer-head';
  const heading = document.createElement('h2');
  heading.id = 'drawer-heading';
  heading.textContent = 'Loading issue…';
  const close = document.createElement('button');
  close.type = 'button';
  close.className = 'btn';
  close.textContent = 'Close';
  close.setAttribute('aria-label', 'Close drawer');
  close.addEventListener('click', closeOverlays);
  head.append(heading, close);
  drawer.append(head);
}

export async function openDrawer(id) {
  if (id === undefined || id === null) return;
  if (typeof document !== 'undefined' && document.activeElement instanceof Element) {
    state.invoker = document.activeElement;
  }
  state.drawerId = id;
  renderDrawerLoading(id);
  await fetchDrawer(id);
}

function renderDrawer(issue) {
  const drawer = document.getElementById('drawer');
  if (!drawer) return;
  state.drawerId = issue?.id;
  const wasHidden = drawer.hidden;
  drawer.replaceChildren();
  drawer.hidden = false;
  drawer.setAttribute('role', 'dialog');
  drawer.setAttribute('aria-modal', 'true');
  drawer.setAttribute('aria-labelledby', 'drawer-heading');

  const head = document.createElement('div');
  head.className = 'drawer-head';
  const heading = document.createElement('h2');
  heading.id = 'drawer-heading';
  heading.textContent = issue?.title ?? '';
  const close = document.createElement('button');
  close.type = 'button';
  close.className = 'btn';
  close.textContent = 'Close';
  close.setAttribute('aria-label', 'Close drawer');
  close.addEventListener('click', closeOverlays);
  head.append(heading, close);
  drawer.append(head);

  // Actions first: moving the issue is the drawer's main action, so the
  // Move-to control sits above the gate banner and the details, not
  // buried in the edit form below. `closed` is not an option here —
  // closing goes through Close issue, below.
  if (present(issue?.id)) {
    const actionBar = document.createElement('form');
    actionBar.className = 'form';
    const statusSelect = document.createElement('select');
    statusSelect.id = 'drawer-status';
    for (const entry of drawerStatusOptions(issue?.status)) {
      const option = document.createElement('option');
      option.value = entry.value;
      option.textContent = entry.label ?? displayStatus(entry.value);
      if (entry.displayOnly) option.disabled = true;
      statusSelect.append(option);
    }
    statusSelect.value = present(issue?.status) && !['ready', 'hooked'].includes(issue.status) ? String(issue.status) : (issue?.status === 'hooked' ? 'in_progress' : 'open');
    const move = document.createElement('button');
    move.type = 'submit';
    move.className = 'btn btn-primary';
    move.textContent = 'Move';
    const openFull = document.createElement('button');
    openFull.type = 'button';
    openFull.className = 'btn';
    openFull.textContent = 'Open full task';
    openFull.addEventListener('click', () => {
      location.hash = `#/issue/${issue.id}`;
    });
    const moveHint = document.createElement('p');
    moveHint.className = 'graph-check-hint';
    moveHint.textContent = 'Blocked is derived from open blockers — it cannot be chosen.';
    actionBar.append(field('Move to', statusSelect), move, openFull, moveHint);
    actionBar.addEventListener('submit', async (event) => {
      event.preventDefault();
      const body = patchBody({ status: statusSelect.value }, { status: issue?.status });
      if (!Object.keys(body).length) {
        showActionError('No changes to save.', drawer, 'note');
        return;
      }
      move.disabled = true;
      try {
        const previous = {};
        if ('status' in body) previous.status = issue?.status;
        const undo = Object.keys(previous).length
          ? { apply: () => performAction({ kind: 'update', id: issue.id, body: previous }, { refresh: refreshDrawerAndBoard, errorTarget: drawer }) }
          : undefined;
        await performAction({ kind: 'update', id: issue.id, body }, { refresh: refreshDrawerAndBoard, errorTarget: drawer, undo });
      } finally {
        move.disabled = false;
      }
    });
    drawer.append(actionBar);
  }

  const isGate = (issue?.issue_type ?? issue?.type) === 'gate'
    || (Array.isArray(issue?.labels) && issue.labels.some((label) => label === 'needs-human' || label === 'human'));
  if (isGate) {
    const banner = document.createElement('p');
    banner.className = 'drawer-gate-note';
    banner.textContent = 'This needs a human decision in a factory run — an automated build session that pauses for a person. The board shows it; it cannot decide it. Ask the operator to decide it in the factory run; flagging it here does not pause the build.';
    drawer.append(banner);
  }

  const type = issue?.issue_type ?? issue?.type;
  if (present(issue?.id)) drawer.append(drawerRow('ID', issue.id));
  if (present(type)) drawer.append(drawerRow('Type', typeLabel(type)));
  if (present(issue?.status)) drawer.append(drawerRow('Status', displayStatus(issue.status)));
  if (present(issue?.priority)) drawer.append(drawerRow('Priority', priorityLabel(issue.priority)));
  if (present(issue?.assignee ?? issue?.owner)) drawer.append(drawerRow('Assignee', issue.assignee ?? issue.owner));
  if (present(issue?.created_by)) drawer.append(drawerRow('Created by', issue.created_by));
  if (present(issue?.description)) drawer.append(drawerRow('Description', issue.description));
  if (present(issue?.notes)) drawer.append(drawerRow('Notes', issue.notes));
  if (Array.isArray(issue?.labels) && issue.labels.length) drawer.append(drawerRow('Labels', issue.labels.join(', ')));
  if (present(issue?.created_at)) drawer.append(drawerRow('Created', relativeTime(issue.created_at)));
  if (present(issue?.updated_at)) drawer.append(drawerRow('Updated', relativeTime(issue.updated_at)));
  if (present(issue?.started_at)) drawer.append(drawerRow('Started', relativeTime(issue.started_at)));
  if (present(issue?.closed_at)) drawer.append(drawerRow('Closed', relativeTime(issue.closed_at)));
  const { closeReason } = drawerFields(issue);
  if (present(closeReason)) drawer.append(drawerRow('Close reason', closeReason));

  const blockers = dependencyRecords(issue);
  if (blockers.length) {
    const headingEl = document.createElement('h3');
    headingEl.textContent = 'Dependencies';
    drawer.append(headingEl);
    for (const dep of blockers) {
      const label = present(dep.targetTitle) ? `${dep.targetId} (${dep.targetTitle})` : String(dep.targetId);
      drawer.append(drawerRow(depKindLabel(dep.kind), label));
    }
  }

  // Edit controls: only what PATCH accepts besides status, which the
  // action bar above owns. `closed` is not an option.
  const editForm = document.createElement('form');
  editForm.className = 'form';
  const labelsInput = textInput('drawer-labels', Array.isArray(issue?.labels) ? issue.labels.join(', ') : '', 'Comma-separated labels');
  labelsInput.setAttribute('list', 'drawer-label-suggestions');
  editForm.append(field('Labels', labelsInput), suggestionList('drawer-label-suggestions', labelSuggestions()));
  const assigneeInput = textInput('drawer-assignee', issue?.assignee ?? issue?.owner, 'Assignee');
  assigneeInput.setAttribute('list', 'drawer-assignee-suggestions');
  editForm.append(field('Assignee', assigneeInput), suggestionList('drawer-assignee-suggestions', assigneeSuggestions()));
  const save = document.createElement('button');
  save.type = 'submit';
  save.className = 'btn btn-primary';
  save.textContent = 'Save changes';
  editForm.append(save);
  editForm.addEventListener('submit', async (event) => {
    event.preventDefault();
    const labels = labelsInput.value.split(',').map((label) => label.trim()).filter(Boolean);
    const body = patchBody(
      { labels, assignee: assigneeInput.value },
      { labels: Array.isArray(issue?.labels) ? issue.labels : undefined, assignee: issue?.assignee ?? issue?.owner },
    );
    if (!Object.keys(body).length) {
      showActionError('No changes to save.', drawer, 'note');
      return;
    }
    save.disabled = true;
    try {
      const previous = {};
      if ('labels' in body) previous.labels = Array.isArray(issue?.labels) ? [...issue.labels] : [];
      if ('assignee' in body) previous.assignee = issue?.assignee ?? issue?.owner ?? '';
      const undo = Object.keys(previous).length
        ? { apply: () => performAction({ kind: 'update', id: issue.id, body: previous }, { refresh: refreshDrawerAndBoard, errorTarget: drawer }) }
        : undefined;
      await performAction({ kind: 'update', id: issue.id, body }, { refresh: refreshDrawerAndBoard, errorTarget: drawer, undo });
    } finally {
      save.disabled = false;
    }
  });
  drawer.append(editForm);

  if (issue?.status === 'closed') {
    const reopen = document.createElement('button');
    reopen.type = 'button';
    reopen.className = 'btn';
    reopen.textContent = 'Reopen issue';
    reopen.addEventListener('click', async () => {
      reopen.disabled = true;
      try {
        await performAction(
          { kind: 'update', id: issue.id, body: { status: 'open' } },
          { refresh: refreshDrawerAndBoard, errorTarget: drawer },
        );
      } finally {
        reopen.disabled = false;
      }
    });
    drawer.append(reopen);
  } else {
    const closeSection = document.createElement('form');
    closeSection.className = 'form';
    const reasonInput = textInput('drawer-close-reason', '', 'Reason (optional)');
    closeSection.append(field('Close reason', reasonInput));
    const closeButton = document.createElement('button');
    closeButton.type = 'submit';
    closeButton.className = 'btn';
    closeButton.textContent = 'Close issue';
    closeSection.append(closeButton);
    const confirmNote = document.createElement('p');
    confirmNote.className = 'small';
    confirmNote.hidden = true;
    confirmNote.textContent = `This closes ${issue.id}. You can reopen it from the drawer.`;
    closeSection.append(confirmNote);
    let armed = false;
    closeSection.addEventListener('submit', async (event) => {
      event.preventDefault();
      // Closing is one-way without a reopen, so the first submit only
      // arms the confirmation, naming the issue and the consequence.
      if (!armed) {
        armed = true;
        closeButton.textContent = `Confirm close ${issue.id}`;
        confirmNote.hidden = false;
        closeButton.focus();
        return;
      }
      const reason = reasonInput.value.trim();
      closeButton.disabled = true;
      try {
        // Keep the drawer open on the closed issue so Reopen is right
        // there, instead of hiding the recovery behind a reopen.
        await performAction(
          { kind: 'close', id: issue.id, body: reason ? { reason } : {} },
          {
            refresh: refreshDrawerAndBoard, errorTarget: drawer,
            undo: { apply: () => performAction({ kind: 'update', id: issue.id, body: { status: 'open' } }, { refresh: refreshDrawerAndBoard, errorTarget: drawer }) },
          },
        );
      } finally {
        closeButton.disabled = false;
      }
    });
    drawer.append(closeSection);
  }
  if (wasHidden && typeof close.focus === 'function') close.focus();
}

function renderNewForm() {
  const form = document.getElementById('new-form');
  if (!form || form.childElementCount) return;
  form.replaceChildren();
  form.setAttribute('role', 'dialog');
  form.setAttribute('aria-modal', 'true');
  form.setAttribute('aria-labelledby', 'new-form-heading');
  const heading = document.createElement('h2');
  heading.id = 'new-form-heading';
  heading.textContent = 'New issue';
  const cancel = document.createElement('button');
  cancel.type = 'button';
  cancel.className = 'btn';
  cancel.textContent = 'Cancel';
  cancel.addEventListener('click', closeOverlays);
  form.append(heading, cancel);
  const body = document.createElement('form');
  body.className = 'form';
  const title = textInput('new-title', '', 'Title');
  const titleError = document.createElement('p');
  titleError.id = 'new-title-error';
  titleError.className = 'field-error';
  titleError.hidden = true;
  titleError.textContent = 'A title is required.';
  body.append(field('Title', title), titleError);
  title.setAttribute('aria-describedby', titleError.id);
  title.addEventListener('input', () => {
    titleError.hidden = true;
    title.removeAttribute('aria-invalid');
  });
  const description = document.createElement('textarea');
  description.id = 'new-description';
  body.append(field('Description', description));
  const type = document.createElement('select');
  type.id = 'new-type';
  type.append(new Option('Choose type (optional)', ''));
  for (const value of ['task', 'bug', 'feature', 'epic', 'chore', 'decision', 'spike', 'gate', 'story']) {
    type.append(new Option(typeLabel(value), value));
  }
  body.append(field('Type', type));
  const priority = document.createElement('select');
  priority.id = 'new-priority';
  priority.append(new Option('Choose priority (optional)', ''));
  for (const value of [0, 1, 2, 3, 4]) priority.append(new Option(priorityLabel(value), String(value)));
  body.append(field('Priority', priority));
  const labels = textInput('new-labels', '', 'Comma-separated labels');
  labels.setAttribute('list', 'new-label-suggestions');
  body.append(field('Labels', labels), suggestionList('new-label-suggestions', labelSuggestions()));
  const assignee = textInput('new-assignee', '', 'Assignee');
  assignee.setAttribute('list', 'new-assignee-suggestions');
  body.append(field('Assignee', assignee), suggestionList('new-assignee-suggestions', assigneeSuggestions()));
  const notes = document.createElement('textarea');
  notes.id = 'new-notes';
  body.append(field('Notes', notes));
  const submit = document.createElement('button');
  submit.type = 'submit';
  submit.className = 'btn btn-primary';
  submit.textContent = 'Create issue';
  body.append(submit);
  body.addEventListener('submit', async (event) => {
    event.preventDefault();
    const values = {
      title: title.value,
      description: description.value,
      type: type.value,
      priority: priority.value,
      labels: labels.value,
      assignee: assignee.value,
      notes: notes.value,
    };
    const payload = createBody(values);
    if (!payload.title) {
      titleError.hidden = false;
      title.setAttribute('aria-invalid', 'true');
      title.focus();
      return;
    }
    title.removeAttribute('aria-invalid');
    titleError.hidden = true;
    submit.disabled = true;
    // The refresh runs only on success, so clearing here keeps the
    // entered values on 422/401 (performAction returns before refresh).
    try {
      await performAction({ kind: 'create', body: payload }, {
        errorTarget: form,
        undoFactory: (created) => {
          const issue = Array.isArray(created) ? created[0] : created?.issues?.[0] ?? created;
          return issue?.id ? { apply: () => performAction({ kind: 'close', id: issue.id, body: {} }) } : undefined;
        },
        refresh: async () => {
          title.value = '';
          description.value = '';
          type.value = '';
          priority.value = '';
          labels.value = '';
          assignee.value = '';
          notes.value = '';
          closeOverlays();
          await load();
        },
      });
    } finally {
      submit.disabled = false;
    }
  });
  form.append(body);
}

// The top bar controls the current view: the board's search and
// filters on the board, the graph's scope and checkboxes on the
// graph, and neither on Needs You (it is built unfiltered).
export function viewControls(view) {
  if (view === 'graph') return { board: false, graph: true };
  if (view === 'needs-you' || view === 'epics' || view === 'issue') return { board: false, graph: false };
  return { board: true, graph: false };
}

const VIEW_SUBTITLES = {
  board: 'The company tracker. Guests read freely; sign in with GitHub to change anything.',
  graph: 'How issues depend on each other. Read-only: scope to an epic to read the layers.',
  'needs-you': 'Gates and flags waiting on a human decision. The board shows them; decisions happen in the factory run.',
  epics: 'Epics and everything under them. Open an epic to see its tree, grouped by status.',
  issue: 'One issue, in full.',
};

function showView(view) {
  if (view !== 'issue') {
    state.lastView = view;
    if (present(state.issueId)) {
      state.issueId = undefined;
      state.issueShowAttemptedFor = undefined;
      state.issueShowFailedFor = undefined;
      if (typeof location !== 'undefined' && parseIssueHash(location.hash)) location.hash = '';
    }
  }
  state.view = view;
  const heading = document.querySelector('.page-head h1');
  if (heading) {
    if (view === 'issue') {
      const known = present(state.issueId) ? lookupKnownIssue(state.issueId) : undefined;
      heading.textContent = known?.title ?? 'Task';
    } else {
      heading.textContent = view === 'needs-you' ? 'Needs You' : view === 'graph' ? 'Graph' : view === 'epics' ? 'Epics' : 'Board';
    }
  }
  const sub = document.getElementById('page-head-sub');
  if (sub) sub.textContent = VIEW_SUBTITLES[view] ?? VIEW_SUBTITLES.board;
  for (const name of ['board', 'graph', 'needs-you', 'epics', 'issue']) {
    const section = document.getElementById(`view-${name}`);
    if (section) section.hidden = name !== view;
  }
  const controls = viewControls(view);
  const boardControls = document.getElementById('board-controls');
  if (boardControls) boardControls.hidden = !controls.board;
  const graphControls = document.getElementById('graph-controls');
  if (graphControls) graphControls.hidden = !controls.graph;
  for (const button of document.querySelectorAll('.view-btn')) {
    if (button.dataset.view === view) button.setAttribute('aria-current', 'page');
    else button.removeAttribute('aria-current');
  }
  if (view === 'graph') {
    const graphContainer = document.getElementById('graph');
    if (graphContainer) renderGraph(graphContainer, state.issues, state.byId, document.getElementById('graph-controls'));
  }
}

function openNew() {
  if (typeof document !== 'undefined' && document.activeElement instanceof Element) {
    state.invoker = document.activeElement;
  }
  // The sheet and the drawer never stack: opening New closes the drawer.
  state.drawerId = undefined;
  const drawer = document.getElementById('drawer');
  if (drawer) drawer.hidden = true;
  renderNewForm();
  const form = document.getElementById('new-form');
  if (form) {
    form.hidden = false;
    document.getElementById('new-title')?.focus();
  }
}

function closeOverlays() {
  state.drawerId = undefined;
  for (const id of ['drawer', 'new-form', 'about-sheet']) {
    const el = document.getElementById(id);
    if (el) el.hidden = true;
  }
  if (state.invoker && typeof document !== 'undefined' && document.contains(state.invoker)) {
    state.invoker.focus();
  }
  state.invoker = undefined;
}

// Keep Tab inside an open dialog surface; Esc already closes it.
function trapTab(container, event) {
  if (event.key !== 'Tab') return;
  const focusables = [...container.querySelectorAll('button, [href], input, select, textarea, [tabindex]:not([tabindex="-1"])')]
    .filter((el) => !el.disabled && el.offsetParent !== null);
  if (!focusables.length) return;
  const first = focusables[0];
  const last = focusables[focusables.length - 1];
  if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
  else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
}

// The toggle shows the mode it will switch to: moon while light (or
// system-light), sun while dark.
function syncThemeIcon() {
  if (typeof BoardMode === 'undefined') return;
  const saved = BoardMode.saved();
  const dark = saved === 'dark' || (saved === 'system' && (globalThis.matchMedia?.('(prefers-color-scheme: dark)').matches ?? false));
  const use = document.querySelector('#theme-toggle use');
  if (use) use.setAttribute('href', dark ? '#icon-sun' : '#icon-moon');
  const button = document.getElementById('theme-toggle');
  if (button) {
    const next = saved === 'light' ? 'dark' : saved === 'dark' ? 'system' : (dark ? 'light' : 'dark');
    button.setAttribute('aria-label', `Theme: ${saved}. Switch to ${next}.`);
    button.title = `Theme: ${saved} — switch to ${next}`;
  }
}

function toggleTheme() {
  if (typeof BoardMode === 'undefined') return;
  const saved = BoardMode.saved();
  if (saved === 'light') BoardMode.choose('dark');
  else if (saved === 'dark') BoardMode.choose('system');
  else {
    const systemDark = globalThis.matchMedia?.('(prefers-color-scheme: dark)').matches ?? false;
    BoardMode.choose(systemDark ? 'light' : 'dark');
  }
  syncThemeIcon();
}

function wire() {
  let searchTimer;
  const search = document.getElementById('search');
  if (search) {
    search.addEventListener('input', () => {
      clearTimeout(searchTimer);
      searchTimer = setTimeout(() => {
        state.filters = currentFilters();
        render();
      }, SEARCH_DEBOUNCE_MS);
    });
  }
  for (const id of ['filter-status', 'filter-type', 'filter-priority', 'filter-epic']) {
    document.getElementById(id)?.addEventListener('change', () => {
      state.filters = currentFilters();
      render();
    });
  }
  const boardEl = document.getElementById('board');
  if (boardEl) {
    const dropSection = (event) => event.target?.closest?.('.column');
    boardEl.addEventListener('dragover', (event) => {
      const section = dropSection(event);
      if (section && isDroppableColumn(section.dataset.column)) {
        event.preventDefault();
        section.classList.add('drop-target');
      }
    });
    boardEl.addEventListener('dragleave', (event) => {
      const section = dropSection(event);
      // Moving between a column's children fires dragleave on the
      // column too; only clear the highlight when the pointer really
      // leaves the column.
      if (section && event.relatedTarget instanceof Node && section.contains(event.relatedTarget)) return;
      section?.classList.remove('drop-target');
    });
    const doneConfirm = document.getElementById('done-confirm');
    const hideDoneConfirm = () => { if (doneConfirm) doneConfirm.hidden = true; };
    document.getElementById('done-confirm-no')?.addEventListener('click', hideDoneConfirm);
    document.getElementById('done-confirm-yes')?.addEventListener('click', async () => {
      const pendingId = doneConfirm?.dataset.issueId;
      hideDoneConfirm();
      if (pendingId) {
        await performAction(
          { kind: 'close', id: pendingId, body: {}, target: 'done' },
          { undo: { apply: () => performAction({ kind: 'update', id: pendingId, body: { status: 'open' } }) } },
        );
      }
    });
    boardEl.addEventListener('drop', async (event) => {
      const section = dropSection(event);
      if (!section) return;
      event.preventDefault();
      section.classList.remove('drop-target');
      if (!isDroppableColumn(section.dataset.column)) {
        hideDoneConfirm();
        showActionError(section.dataset.column === 'blocked'
          ? 'Blocked is derived from open blockers and cannot be dropped on.'
          : 'That column cannot be dropped on.');
        return;
      }
      const id = event.dataTransfer?.getData('text/plain') ?? '';
      const issue = state.issues.find((entry) => String(entry.id) === id);
      if (!issue) return;
      const action = dropAction(section.dataset.column, issue);
      if (!action) {
        // Same column (or a status the drop cannot write): say so
        // instead of returning silently.
        const name = COLUMNS.find((column) => column.id === section.dataset.column)?.name ?? section.dataset.column;
        showActionError(`Already in ${name}.`, null, 'note');
        return;
      }
      if (action.kind === 'close') {
        // Done closes, the drawer Close's rule: ask first, naming it.
        if (doneConfirm) {
          doneConfirm.dataset.issueId = String(issue.id);
          document.getElementById('done-confirm-text').textContent =
            `Close ${issue.id} and move it to Done?`;
          doneConfirm.hidden = false;
          document.getElementById('done-confirm-yes')?.focus();
        }
        return;
      }
      hideDoneConfirm();
      const undo = action.kind === 'update' && present(action.body?.status) && action.body.status !== issue.status
        ? { apply: () => performAction({ kind: 'update', id: issue.id, body: { status: issue.status } }) }
        : undefined;
      await performAction({ ...action, id: issue.id, target: section.dataset.column }, { undo });
    });
  }
  document.getElementById('clear-filters')?.addEventListener('click', clearFilters);
  document.getElementById('done-toggle')?.addEventListener('click', () => {
    state.showDone = !state.showDone;
    render();
  });
  restoreSignInFlag();
  showPendingBanner();
  document.getElementById('signin')?.addEventListener('click', () => {
    const url = document.documentElement?.getAttribute('data-signin-url') ?? '';
    if (url) { window.location.assign(url); return; }
    showSignInPrompt();
  });
  document.getElementById('about-link')?.addEventListener('click', () => {
    const sheet = document.getElementById('about-sheet');
    const body = document.getElementById('about-sheet-body');
    const about = document.getElementById('about');
    if (sheet && body && about) {
      body.replaceChildren(...[...about.querySelectorAll('p')].map((node) => node.cloneNode(true)));
      sheet.hidden = false;
      document.getElementById('about-close')?.focus();
    }
  });
  document.getElementById('about-close')?.addEventListener('click', () => {
    const sheet = document.getElementById('about-sheet');
    if (sheet) sheet.hidden = true;
    document.getElementById('about-link')?.focus();
  });
  document.getElementById('refresh')?.addEventListener('click', () => { void load(); });
  document.getElementById('new-issue')?.addEventListener('click', openNew);
  document.getElementById('theme-toggle')?.addEventListener('click', toggleTheme);
  for (const button of document.querySelectorAll('.view-btn')) {
    button.addEventListener('click', () => showView(button.dataset.view));
  }
  document.addEventListener('keydown', (event) => {
    const target = event.target;
    const typing = target instanceof HTMLElement && /^(INPUT|SELECT|TEXTAREA)$/.test(target.tagName);
    if (event.key === 'Escape') {
      document.getElementById('done-confirm')?.setAttribute('hidden', '');
      closeOverlays();
      return;
    }
    if (event.key === 'Tab') {
      for (const id of ['drawer', 'new-form', 'about-sheet']) {
        const overlay = document.getElementById(id);
        if (overlay && !overlay.hidden && overlay.contains(document.activeElement)) {
          trapTab(overlay, event);
          return;
        }
      }
      return;
    }
    if (typing || event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key === '/') {
      if (document.getElementById('board-controls')?.hidden) return;
      event.preventDefault();
      document.getElementById('search')?.focus();
    } else if (event.key === 'n') {
      openNew();
    } else if (event.key === '1') {
      showView('board');
    } else if (event.key === '2') {
      showView('graph');
    } else if (event.key === '3') {
      showView('needs-you');
    } else if (event.key === '4') {
      showView('epics');
    } else if (event.key === 'r') {
      void load();
    } else if (event.key === 't') {
      toggleTheme();
    }
  });
  const needsYouContainer = document.getElementById('needs-you');
  if (needsYouContainer && needsYouContainer.childElementCount === 0) {
    needsYouContainer.append(emptyState('No issues yet'));
  }
}

// Hash routing for the dedicated task page. The drawer is untouched:
// render() rebuilds only the view panels, never the drawer.
function applyIssueHash() {
  const id = typeof location !== 'undefined' ? parseIssueHash(location.hash) : null;
  if (id) {
    state.issueId = id;
    state.issueShowAttemptedFor = undefined;
    state.issueShowFailedFor = undefined;
    showView('issue');
    render();
  } else if (present(state.issueId)) {
    state.issueId = undefined;
    showView(state.lastView ?? 'board');
    render();
  }
}

function init() {
  wire();
  if (typeof window !== 'undefined') window.addEventListener('hashchange', applyIssueHash);
  else if (typeof globalThis !== 'undefined' && typeof globalThis.addEventListener === 'function') globalThis.addEventListener('hashchange', applyIssueHash);
  const initialIssueId = typeof location !== 'undefined' ? parseIssueHash(location.hash) : null;
  if (initialIssueId) {
    state.issueId = initialIssueId;
    showView('issue');
  }
  syncThemeIcon();
  render();
  void load();
  setInterval(() => {
    // Do not yank the board out from under an open drawer or New form,
    // or while the user is focused inside the board, graph or filters.
    if (document.getElementById('drawer')?.hidden === false
      || document.getElementById('new-form')?.hidden === false) return;
    const active = document.activeElement;
    if (active instanceof Element
      && active.closest('#board, .graph-canvas, .bar, .sidebar')) return;
    void load();
  }, REFRESH_INTERVAL_MS);
}

if (typeof document !== 'undefined') {
  init();
}
