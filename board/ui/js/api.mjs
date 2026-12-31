// API wrapper over fetch for the board UI. Owns the five contract
// routes in board/api-contract.md and the 401 sign-in flow's
// pending-action store. Reads are public; writes return ApiError with
// status 401 when the Access assertion is missing or invalid, so the
// caller can store the pending action and offer a manual retry.

export class ApiError extends Error {
  constructor(status, message) {
    super(message || `Request failed with status ${status}`);
    this.name = 'ApiError';
    this.status = status;
  }
}

const PENDING_ACTION_KEY = 'board-pending-action';

function defaultStorage() {
  if (typeof globalThis.sessionStorage !== 'undefined' && globalThis.sessionStorage) {
    return globalThis.sessionStorage;
  }
  // No sessionStorage (e.g. Node tests without an injected storage):
  // fall back to an in-memory store so the constructor never throws.
  const data = new Map();
  return {
    getItem: (key) => (data.has(key) ? data.get(key) : null),
    setItem: (key, value) => data.set(key, String(value)),
    removeItem: (key) => data.delete(key),
  };
}

export class BoardApi {
  constructor(fetchFn, storage) {
    // Bind the default: calling `this.fetchFn(...)` would detach the
    // global fetch from its receiver and browsers reject it with
    // "Illegal invocation".
    this.fetchFn = fetchFn ?? globalThis.fetch.bind(globalThis);
    this.storage = storage ?? defaultStorage();
  }

  async list() {
    return this.request('GET', '/api/issues');
  }

  async show(id) {
    return this.request('GET', `/api/issues/${encodeURIComponent(id)}`);
  }

  async create(body) {
    return this.request('POST', '/api/issues', body);
  }

  async update(id, body) {
    return this.request('PATCH', `/api/issues/${encodeURIComponent(id)}`, body);
  }

  async close(id, reason) {
    const body = reason === undefined ? {} : { reason };
    return this.request('POST', `/api/issues/${encodeURIComponent(id)}/close`, body);
  }

  async request(method, path, body) {
    const init = { method };
    if (body !== undefined) {
      init.headers = { 'content-type': 'application/json' };
      init.body = JSON.stringify(body);
    }
    const response = await this.fetchFn(path, init);
    const status = response.status;
    const ok = response.ok ?? (status >= 200 && status < 300);
    const parsed = await readJson(response);
    if (!ok) {
      throw new ApiError(status, parsed?.error);
    }
    if (parsed === undefined) {
      // A 2xx with a non-JSON body: the fetch followed a redirect to a
      // login page. Surface it as a 401 so the sign-in flow engages
      // instead of a parse crash.
      throw new ApiError(401, 'Sign-in required');
    }
    return parsed;
  }
}

async function readJson(response) {
  let text;
  if (typeof response.text === 'function') {
    text = await response.text();
  } else if (typeof response.json === 'function') {
    try {
      return await response.json();
    } catch {
      return undefined;
    }
  } else {
    return undefined;
  }
  try {
    return JSON.parse(text);
  } catch {
    return undefined;
  }
}

// Pending actions are a queue: a second guest write must not replace
// the first. `take` peeks at the head without removing it; `clear`
// drops the head. A legacy single-action value is read as a queue of one.
function readPendingQueue(storage) {
  const raw = storage.getItem(PENDING_ACTION_KEY);
  if (raw === null || raw === undefined) return [];
  try {
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) return parsed.filter((entry) => entry && typeof entry === 'object');
    return parsed && typeof parsed === 'object' ? [parsed] : [];
  } catch {
    return [];
  }
}

export function storePendingAction(storage, action) {
  storage.setItem(PENDING_ACTION_KEY, JSON.stringify([...readPendingQueue(storage), action]));
}

export function takePendingAction(storage) {
  return readPendingQueue(storage)[0] ?? null;
}

export function clearPendingAction(storage) {
  const queue = readPendingQueue(storage).slice(1);
  if (queue.length) storage.setItem(PENDING_ACTION_KEY, JSON.stringify(queue));
  else storage.removeItem(PENDING_ACTION_KEY);
}

export function isSignInNeeded(error) {
  return error != null && error.status === 401;
}
