import { create } from "zustand";
import type { FilterOptions } from "../model/model";

/** UI filter state, mirroring `FilterOptions` in the model layer.
 * Empty strings and an empty label list mean "no filter". */
export type UiFilters = Required<Omit<FilterOptions, "priority">> & {
  priority: string;
};

export const EMPTY_FILTERS: UiFilters = Object.freeze({
  q: "",
  status: "",
  type: "",
  priority: "",
  assignee: "",
  labels: [] as string[],
  epic: "",
}) as UiFilters;

export function hasActiveFilters(filters: UiFilters): boolean {
  return (
    filters.q !== "" ||
    filters.status !== "" ||
    filters.type !== "" ||
    filters.priority !== "" ||
    filters.assignee !== "" ||
    filters.epic !== "" ||
    filters.labels.length > 0
  );
}

export interface GraphNodeBounds {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface GraphView {
  x: number;
  y: number;
  k: number;
}

export interface GraphPrefs {
  scope: string;
  liveOnly: boolean;
  spotlight: boolean;
  /** Saved pan/zoom for this key; absent until the user moves the view. */
  view?: GraphView;
}

/** The graph view key, ported from `graphViewKey` in board/ui/js/page.js:
 * scope, live-only flag, node count and the nodes' bounding box. */
export function graphViewKey(
  scope: string,
  liveOnly: boolean,
  nodes: readonly GraphNodeBounds[] | null | undefined,
): string {
  const list = nodes ?? [];
  let minX = Infinity;
  let minY = Infinity;
  let maxX = -Infinity;
  let maxY = -Infinity;
  for (const node of list) {
    minX = Math.min(minX, node.x);
    minY = Math.min(minY, node.y);
    maxX = Math.max(maxX, node.x + node.width);
    maxY = Math.max(maxY, node.y + node.height);
  }
  const bounds = list.length ? `${minX},${minY},${maxX},${maxY}` : "empty";
  return `${scope}|${liveOnly ? 1 : 0}|${list.length}|${bounds}`;
}

export const GRAPH_PREFS_KEY = "board-graph-prefs";
export const SIGNED_IN_KEY = "board-signed-in";

function readSessionStorage(key: string): string | null {
  try {
    return globalThis.sessionStorage?.getItem(key) ?? null;
  } catch {
    return null;
  }
}

function writeSessionStorage(key: string, value: string): void {
  try {
    globalThis.sessionStorage?.setItem(key, value);
  } catch {
    /* Storage unavailable: prefs hold for this visit only. */
  }
}

function readGraphPrefs(): Record<string, GraphPrefs> {
  try {
    const raw = readSessionStorage(GRAPH_PREFS_KEY);
    if (!raw) return {};
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null) return {};
    const out: Record<string, GraphPrefs> = {};
    for (const [key, value] of Object.entries(parsed as Record<string, unknown>)) {
      if (typeof value === "object" && value !== null) {
        const prefs = value as Partial<GraphPrefs>;
        out[key] = {
          scope: typeof prefs.scope === "string" ? prefs.scope : "",
          liveOnly: prefs.liveOnly === true,
          spotlight: prefs.spotlight === true,
          ...(typeof prefs.view === "object" && prefs.view !== null
            && Number.isFinite(prefs.view.x) && Number.isFinite(prefs.view.y) && Number.isFinite(prefs.view.k)
            ? { view: { x: prefs.view.x, y: prefs.view.y, k: prefs.view.k } }
            : {}),
        };
      }
    }
    return out;
  } catch {
    return {};
  }
}

interface UiState {
  filters: UiFilters;
  setFilter: <K extends keyof UiFilters>(key: K, value: UiFilters[K]) => void;
  setFilters: (partial: Partial<UiFilters>) => void;
  clearFilters: () => void;

  graphPrefsByKey: Record<string, GraphPrefs>;
  setGraphPrefs: (
    scope: string,
    liveOnly: boolean,
    nodes: readonly GraphNodeBounds[] | null | undefined,
    partial?: Partial<Pick<GraphPrefs, "scope" | "liveOnly" | "spotlight" | "view">>,
  ) => void;
  getGraphPrefs: (key: string) => GraphPrefs;
  /** The most recently written prefs entry, for restoring a view's
   * scope / liveOnly / spotlight before its layout (and thus key) exists. */
  latestGraphPrefs: () => GraphPrefs | undefined;

  epicsId: string | null;
  setEpicsId: (id: string | null) => void;

  signedIn: boolean;
  setSignedIn: (signedIn: boolean) => void;

  pendingCount: number;
  pendingBannerVisible: boolean;
  setPendingCount: (count: number) => void;
  setPendingBannerVisible: (visible: boolean) => void;
  clearPendingUI: () => void;
}

export const useUiStore = create<UiState>((set, get) => ({
  filters: { ...EMPTY_FILTERS, labels: [] },

  setFilter: (key, value) =>
    set((state) => ({ filters: { ...state.filters, [key]: value } })),
  setFilters: (partial) =>
    set((state) => ({ filters: { ...state.filters, ...partial } })),
  clearFilters: () => set({ filters: { ...EMPTY_FILTERS, labels: [] } }),

  graphPrefsByKey: readGraphPrefs(),
  setGraphPrefs: (scope, liveOnly, nodes, partial) => {
    const key = graphViewKey(scope, liveOnly, nodes);
    const previous = get().graphPrefsByKey[key];
    // Re-insert the key so the most recently written entry is last in
    // insertion order, which latestGraphPrefs reads back.
    const graphPrefsByKey: Record<string, GraphPrefs> = {};
    for (const [existingKey, prefs] of Object.entries(get().graphPrefsByKey)) {
      if (existingKey !== key) graphPrefsByKey[existingKey] = prefs;
    }
    graphPrefsByKey[key] = {
      scope: partial?.scope ?? scope,
      liveOnly: partial?.liveOnly ?? liveOnly,
      spotlight: partial?.spotlight ?? previous?.spotlight ?? false,
      ...(partial?.view ?? previous?.view
        ? { view: partial?.view ?? previous?.view }
        : {}),
    };
    writeSessionStorage(GRAPH_PREFS_KEY, JSON.stringify(graphPrefsByKey));
    set({ graphPrefsByKey });
  },
  latestGraphPrefs: () => Object.values(get().graphPrefsByKey).at(-1),
  getGraphPrefs: (key) => {
    const stored = get().graphPrefsByKey[key];
    if (stored) return stored;
    const [scope, liveOnly] = key.split("|");
    return { scope: scope ?? "", liveOnly: liveOnly === "1", spotlight: false };
  },

  epicsId: null,
  setEpicsId: (id) => set({ epicsId: id }),

  signedIn: readSessionStorage(SIGNED_IN_KEY) === "1",
  setSignedIn: (signedIn) => {
    writeSessionStorage(SIGNED_IN_KEY, signedIn ? "1" : "");
    set({ signedIn });
  },

  pendingCount: 0,
  pendingBannerVisible: false,
  setPendingCount: (count) => set({ pendingCount: count }),
  setPendingBannerVisible: (visible) => set({ pendingBannerVisible: visible }),
  clearPendingUI: () => set({ pendingCount: 0, pendingBannerVisible: false }),
}));
