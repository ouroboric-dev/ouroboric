// API wrapper over fetch for the board UI. Owns the five contract
// routes in board/api-contract.md and the 401 sign-in flow's
// pending-action store (localStorage queue). Reads are public; writes
// surface ApiError with status 401 so callers can store the pending
// action and offer a manual retry.

import type { Issue } from "../model/types";

export class ApiError extends Error {
  status: number;
  constructor(status: number, message?: string) {
    super(message || `Request failed with status ${status}`);
    this.name = "ApiError";
    this.status = status;
  }
}

export interface StorageLike {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
  removeItem(key: string): void;
}

export type PendingAction =
  | { kind: "create"; body: Record<string, unknown> }
  | { kind: "update"; id: string; body: Record<string, unknown> }
  | { kind: "close"; id: string; body?: Record<string, unknown> }
  | { kind: "drop"; id: string; target: string }
  | Record<string, unknown>;

export interface CreateBody {
  title: string;
  description?: string;
  type?: string;
  priority?: number | string;
  labels?: string[];
  assignee?: string;
  notes?: string;
  [key: string]: unknown;
}

export interface UpdateBody {
  status?: string;
  labels?: string[];
  assignee?: string;
  [key: string]: unknown;
}

const PENDING_ACTION_KEY = "board-pending-action";

function defaultStorage(): StorageLike {
  if (typeof globalThis.localStorage !== "undefined" && globalThis.localStorage) {
    return globalThis.localStorage;
  }
  const data = new Map<string, string>();
  return {
    getItem: (key) => (data.has(key) ? data.get(key)! : null),
    setItem: (key, value) => data.set(key, String(value)),
    removeItem: (key) => data.delete(key),
  };
}

export type FetchFn = typeof fetch;

export class BoardApi {
  private fetchFn: FetchFn;
  private storage: StorageLike;

  constructor(fetchFn?: FetchFn, storage?: StorageLike) {
    // Resolve the global fetch at call time, bound to globalThis: a
    // detached global fetch is rejected by browsers, and resolving
    // lazily keeps tests that stub `globalThis.fetch` after import
    // working.
    this.fetchFn = fetchFn ?? ((...args: Parameters<typeof fetch>) => globalThis.fetch.call(globalThis, ...args));
    this.storage = storage ?? defaultStorage();
  }

  get pendingStorage(): StorageLike {
    return this.storage;
  }

  async list(): Promise<Issue[]> {
    return this.request<Issue[]>("GET", "/api/issues");
  }

  async show(id: string): Promise<Issue> {
    const parsed = await this.request<unknown>("GET", `/api/issues/${encodeURIComponent(id)}`);
    return unwrapShow(parsed);
  }

  async create(body: CreateBody): Promise<unknown> {
    return this.request("POST", "/api/issues", body);
  }

  async update(id: string, body: UpdateBody): Promise<unknown> {
    return this.request("PATCH", `/api/issues/${encodeURIComponent(id)}`, body);
  }

  async close(id: string, reason?: string): Promise<unknown> {
    const body: Record<string, unknown> = reason === undefined ? {} : { reason };
    return this.request("POST", `/api/issues/${encodeURIComponent(id)}/close`, body);
  }

  async request<T>(method: string, path: string, body?: unknown): Promise<T> {
    const init: RequestInit = { method };
    if (body !== undefined) {
      init.headers = { "content-type": "application/json" };
      init.body = JSON.stringify(body);
    }
    const response = await this.fetchFn(path, init);
    const status = response.status;
    const ok = response.ok ?? (status >= 200 && status < 300);
    const parsed = await readJson(response);
    if (!ok) {
      const message = (parsed as { error?: unknown } | undefined)?.error;
      throw new ApiError(status, typeof message === "string" && message ? message : undefined);
    }
    if (parsed === undefined) {
      // A 2xx with a non-JSON body: a redirect followed to a login page.
      throw new ApiError(401, "Sign-in required");
    }
    return parsed as T;
  }
}

/** `bd show --json` may yield an array, `{ issues: [...] }`, or a bare object. */
export function unwrapShow(parsed: unknown): Issue {
  if (Array.isArray(parsed)) return parsed[0] as Issue;
  if (parsed && typeof parsed === "object" && Array.isArray((parsed as { issues?: unknown }).issues)) {
    return ((parsed as { issues: Issue[] }).issues[0]) as Issue;
  }
  return parsed as Issue;
}

async function readJson(response: Response): Promise<unknown> {
  if (typeof response.text === "function") {
    try {
      return JSON.parse(await response.text());
    } catch {
      return undefined;
    }
  }
  if (typeof (response as Response).json === "function") {
    try {
      return await response.json();
    } catch {
      return undefined;
    }
  }
  return undefined;
}

// Pending actions are a queue: a second guest write must not replace
// the first. `take` peeks at the head without removing it; `clear`
// drops the head. A legacy single-action value is read as a queue of one.
function readPendingQueue(storage: StorageLike): PendingAction[] {
  const raw = storage.getItem(PENDING_ACTION_KEY);
  if (raw === null || raw === undefined) return [];
  try {
    const parsed: unknown = JSON.parse(raw);
    if (Array.isArray(parsed)) return parsed.filter((entry): entry is PendingAction => Boolean(entry) && typeof entry === "object");
    return parsed && typeof parsed === "object" ? [parsed as PendingAction] : [];
  } catch {
    return [];
  }
}

export function storePendingAction(storage: StorageLike, action: PendingAction): void {
  storage.setItem(PENDING_ACTION_KEY, JSON.stringify([...readPendingQueue(storage), action]));
}

export function takePendingAction(storage: StorageLike): PendingAction | null {
  return readPendingQueue(storage)[0] ?? null;
}

export function pendingActionCount(storage: StorageLike): number {
  return readPendingQueue(storage).length;
}

export function clearPendingAction(storage: StorageLike): void {
  const queue = readPendingQueue(storage).slice(1);
  if (queue.length) storage.setItem(PENDING_ACTION_KEY, JSON.stringify(queue));
  else storage.removeItem(PENDING_ACTION_KEY);
}

export function isSignInNeeded(error: unknown): boolean {
  return error != null && typeof error === "object" && "status" in error && (error as { status?: unknown }).status === 401;
}

/** Fresh client per call: the global fetch and localStorage are
 * resolved at call time, so tests stubbing them after import work. */
export function getApi(): BoardApi {
  return new BoardApi();
}

/** Shared client instance for callers that want one. */
export const api = getApi();
