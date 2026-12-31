// The board page: fetch once, derive columns through the pure model,
// render the board, and wire the top-bar filters. Graph, Needs You,
// drawer and New form are later tasks; this module owns the board and
// the refresh behaviour they will build on.
import { COLUMNS, columnOf, epicProgress, filterIssues, isBlocked } from './model.mjs';
import { ApiError, BoardApi, clearPendingAction, isSignInNeeded, storePendingAction, takePendingAction } from './api.mjs';

export const DEFAULT_CACHE_TTL_MS = 31_000;
export const SEARCH_DEBOUNCE_MS = 200;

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

export function emptyState(text) {
  const el = document.createElement('div');
  el.className = 'empty';
  const heading = document.createElement('h2');
  heading.textContent = text;
  el.append(heading);
  return el;
}

function columnName(key) {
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
  card.addEventListener('dragstart', (event) => {
    event.dataTransfer?.setData('text/plain', String(model.id));
    if (event.dataTransfer) event.dataTransfer.effectAllowed = 'move';
  });

  const title = document.createElement('p');
  title.className = 'card-title';
  title.textContent = model.title ?? '';
  card.append(title);

  const meta = document.createElement('p');
  meta.className = 'card-meta';
  const shownStatus = effectiveStatus(issue, byId);
  const dot = document.createElement('span');
  dot.className = `dot dot-${statusTone(shownStatus)}`;
  dot.setAttribute('aria-hidden', 'true');
  meta.append(dot);
  const status = document.createElement('span');
  status.textContent = shownStatus ?? '';
  meta.append(status);
  if (present(model.type)) meta.append(textSpan(String(model.type)));
  if (present(model.priority)) meta.append(textSpan(`P${model.priority}`));
  if (present(model.assignee)) meta.append(textSpan(String(model.assignee)));
  if (model.labels?.length) meta.append(textSpan(model.labels.join(', ')));
  if (model.dependencyCount !== undefined) meta.append(textSpan(`${model.dependencyCount} dep`));
  if (model.dependentCount !== undefined) meta.append(textSpan(`${model.dependentCount} dependent`));
  if (model.epicProgress) meta.append(textSpan(`${model.epicProgress.closed}/${model.epicProgress.total} closed`));
  card.append(meta);
  return card;
}

function textSpan(text) {
  const span = document.createElement('span');
  span.textContent = text;
  return span;
}

function columnElement(key, issues, byId) {
  const section = document.createElement('section');
  section.className = 'column';
  section.dataset.column = key;
  section.dataset.droppable = isDroppableColumn(key) ? 'true' : 'false';
  const head = document.createElement('div');
  head.className = 'column-head';
  const heading = document.createElement('h2');
  heading.textContent = columnName(key);
  const count = document.createElement('span');
  count.className = 'column-count';
  count.textContent = String(issues.length);
  head.append(heading, count);
  section.append(head);
  if (issues.length === 0) {
    const empty = document.createElement('p');
    empty.className = 'column-empty';
    empty.textContent = 'No issues';
    section.append(empty);
  } else {
    for (const issue of issues) section.append(cardElement(issue, byId));
  }
  return section;
}

export function renderBoard(container, issues, byId, filters) {
  const visible = filterIssues(issues ?? [], filters);
  // Derivation uses the unfiltered byId, so filtered-out blockers and
  // children still place their issues correctly.
  const groups = groupByColumn(visible, byId);
  container.replaceChildren();
  for (const [key, columnIssues] of groups) {
    container.append(columnElement(key, columnIssues, byId));
  }
}

function showFetchError(container, error) {
  let banner = container.querySelector('.fetch-error');
  if (!banner) {
    banner = document.createElement('p');
    banner.className = 'fetch-error';
    banner.setAttribute('role', 'alert');
    container.prepend(banner);
  }
  banner.textContent = error?.status === 502
    ? 'The tracker could not be reached.'
    : 'Could not load issues.';
}

function clearFetchError(container) {
  container.querySelector('.fetch-error')?.remove();
}

const state = {
  api: new BoardApi(),
  issues: [],
  byId: new Map(),
  filters: { q: '', status: '', type: '', epic: '' },
  view: 'board',
};

function currentFilters() {
  const read = (id) => document.getElementById(id)?.value ?? '';
  return {
    q: read('search'),
    status: read('filter-status'),
    type: read('filter-type'),
    epic: read('filter-epic'),
  };
}

function populateSelect(select, values, current) {
  if (!select) return;
  const first = select.querySelector('option[value=""]');
  select.replaceChildren();
  if (first) select.append(first);
  for (const value of values) {
    if (!present(value)) continue;
    const option = document.createElement('option');
    option.value = String(value);
    option.textContent = String(value);
    select.append(option);
  }
  select.value = present(current) ? String(current) : '';
}

function populateFilters() {
  const statuses = [...new Set(state.issues.map((i) => i.status).filter(present))];
  populateSelect(document.getElementById('filter-status'), statuses, state.filters.status);
  const types = [...new Set(state.issues.map((i) => i.issue_type ?? i.type).filter(present))];
  populateSelect(document.getElementById('filter-type'), types, state.filters.type);
  const epics = state.issues.filter((i) => (i.issue_type ?? i.type) === 'epic');
  const epicSelect = document.getElementById('filter-epic');
  if (epicSelect) {
    const first = epicSelect.querySelector('option[value=""]');
    epicSelect.replaceChildren();
    if (first) epicSelect.append(first);
    for (const epic of epics) {
      const option = document.createElement('option');
      option.value = epic.id;
      option.textContent = epic.title ?? epic.id;
      epicSelect.append(option);
    }
    epicSelect.value = present(state.filters.epic) ? String(state.filters.epic) : '';
  }
}

function render() {
  populateFilters();
  const container = document.getElementById('board');
  if (container) {
    clearFetchError(container);
    renderBoard(container, state.issues, state.byId, state.filters);
  }
}

async function load() {
  try {
    const result = await state.api.list();
    const issues = Array.isArray(result) ? result : result?.issues ?? [];
    state.issues = issues;
    state.byId = new Map(issues.map((issue) => [issue.id, issue]));
    render();
    return true;
  } catch (error) {
    // Keep the previous list; only report the failure.
    const container = document.getElementById('board');
    if (container) showFetchError(container, error);
    return false;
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

function defaultPendingStorage() {
  if (typeof globalThis.sessionStorage !== 'undefined' && globalThis.sessionStorage) {
    return globalThis.sessionStorage;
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
    document.body.prepend(el);
  }
  return el;
}

function removeNotice(className) {
  if (typeof document === 'undefined') return;
  document.querySelector(`.${className}`)?.remove();
}

function showActionError(text) {
  const el = noticeElement('action-error');
  if (el) el.textContent = text;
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
    hint.textContent = 'Sign in through Cloudflare Access and return.';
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
  message.textContent = 'You have a change waiting. ';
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
}

// The shared write path for drag-and-drop, the drawer and the New form.
// On success it re-fetches (the UI renders from re-fetched data, never
// from the payload sent). On `401` it stores the action and shows the
// sign-in prompt; a Retry that meets a second `401` clears the store
// and reports that sign-in did not grant write access. On `422` the
// server message is shown and nothing changes; on `502` the tracker is
// reported unreachable.
export async function performAction(action, options = {}) {
  if (!action || typeof action.kind !== 'string') return;
  const api = options.api ?? state.api;
  const storage = pendingStorage(api, options);
  const isRetry = options.isRetry ?? false;
  const refresh = options.refresh ?? refreshAfterWrite;
  try {
    switch (action.kind) {
      case 'create':
        await api.create(action.body);
        break;
      case 'update':
        if (action.id === undefined || action.id === null) return;
        await api.update(action.id, action.body);
        break;
      case 'close':
        if (action.id === undefined || action.id === null) return;
        await api.close(action.id, action.body?.reason);
        break;
      default:
        return;
    }
  } catch (error) {
    if (isSignInNeeded(error)) {
      if (isRetry) {
        clearPendingAction(storage);
        removeNotice('pending-banner');
        showActionError('Sign-in did not grant write access.');
      } else {
        storePendingAction(storage, action);
        showSignInPrompt();
      }
      return;
    }
    if (error instanceof ApiError && error.status === 422) {
      showActionError(error.message);
      return;
    }
    if (error instanceof ApiError && error.status === 502) {
      showActionError('The tracker could not be reached.');
      return;
    }
    if (error instanceof ApiError) {
      showActionError(error.message);
      return;
    }
    throw error;
  }
  if (isRetry || JSON.stringify(takePendingAction(storage)) === JSON.stringify(action)) {
    clearPendingAction(storage);
  }
  removeNotice('signin-prompt');
  removeNotice('pending-banner');
  await refresh();
}

function showView(view) {
  state.view = view;
  for (const name of ['board', 'graph', 'needs-you']) {
    const section = document.getElementById(`view-${name}`);
    if (section) section.hidden = name !== view;
  }
  for (const button of document.querySelectorAll('.view-btn')) {
    if (button.dataset.view === view) button.setAttribute('aria-current', 'page');
    else button.removeAttribute('aria-current');
  }
}

function openNew() {
  const form = document.getElementById('new-form');
  if (form) form.hidden = false;
}

function closeOverlays() {
  for (const id of ['drawer', 'new-form']) {
    const el = document.getElementById(id);
    if (el) el.hidden = true;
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
  for (const id of ['filter-status', 'filter-type', 'filter-epic']) {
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
      section?.classList.remove('drop-target');
    });
    boardEl.addEventListener('drop', async (event) => {
      const section = dropSection(event);
      if (!section || !isDroppableColumn(section.dataset.column)) return;
      event.preventDefault();
      section.classList.remove('drop-target');
      const id = event.dataTransfer?.getData('text/plain') ?? '';
      const issue = state.issues.find((entry) => String(entry.id) === id);
      if (!issue) return;
      const action = dropAction(section.dataset.column, issue);
      if (!action) return;
      await performAction({ ...action, id: issue.id, target: section.dataset.column });
    });
  }
  showPendingBanner();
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
      closeOverlays();
      return;
    }
    if (typing || event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key === '/') {
      event.preventDefault();
      document.getElementById('search')?.focus();
    } else if (event.key === 'n') {
      openNew();
    }
  });
  for (const id of ['graph', 'needs-you']) {
    const container = document.getElementById(id);
    if (container && container.childElementCount === 0) {
      container.append(emptyState('No issues yet'));
    }
  }
}

function init() {
  wire();
  void load();
}

if (typeof document !== 'undefined') {
  init();
}
