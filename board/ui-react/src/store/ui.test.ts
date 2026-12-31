import { beforeEach, describe, expect, it } from "vitest";
import {
  EMPTY_FILTERS,
  graphViewKey,
  hasActiveFilters,
  useUiStore,
} from "./ui";

beforeEach(() => {
  sessionStorage.clear();
  useUiStore.setState({
    filters: { ...EMPTY_FILTERS },
    graphPrefsByKey: {},
    epicsId: null,
    pendingCount: 0,
    pendingBannerVisible: false,
  });
});

describe("filter reducers", () => {
  it("setFilter updates one field and leaves the rest", () => {
    useUiStore.getState().setFilter("q", "ou-1");
    useUiStore.getState().setFilter("status", "open");
    expect(useUiStore.getState().filters).toEqual({
      ...EMPTY_FILTERS,
      q: "ou-1",
      status: "open",
    });
  });

  it("clearFilters resets every field to empty", () => {
    useUiStore.getState().setFilters({
      q: "x",
      status: "open",
      type: "bug",
      priority: "1",
      assignee: "founder",
      labels: ["ui"],
      epic: "ou-9s6",
    });
    expect(hasActiveFilters(useUiStore.getState().filters)).toBe(true);
    useUiStore.getState().clearFilters();
    expect(useUiStore.getState().filters).toEqual(EMPTY_FILTERS);
    expect(hasActiveFilters(useUiStore.getState().filters)).toBe(false);
  });

  it("setFilter with an empty value clears that field", () => {
    useUiStore.getState().setFilter("q", "x");
    useUiStore.getState().setFilter("q", "");
    expect(useUiStore.getState().filters.q).toBe("");
  });

  it("hasActiveFilters ignores empty labels and empty strings", () => {
    expect(hasActiveFilters({ ...EMPTY_FILTERS, labels: [] })).toBe(false);
    expect(hasActiveFilters({ ...EMPTY_FILTERS, labels: ["ui"] })).toBe(true);
  });
});

describe("graph prefs keying", () => {
  const nodes = [
    { x: 10, y: 20, width: 100, height: 40 },
    { x: 200, y: 0, width: 50, height: 60 },
  ];

  it("graphViewKey is scope|liveOnly|nodeCount|bounds, empty when no nodes", () => {
    expect(graphViewKey("", false, nodes)).toBe("|0|2|10,0,250,60");
    expect(graphViewKey("ou-1", true, nodes)).toBe("ou-1|1|2|10,0,250,60");
    expect(graphViewKey("", false, [])).toBe("|0|0|empty");
  });

  it("graphViewKey distinguishes narrow and wide viewport buckets", () => {
    expect(graphViewKey("", false, nodes, 390)).toBe("|0|2|10,0,250,60|narrow");
    expect(graphViewKey("", false, nodes, 1280)).toBe("|0|2|10,0,250,60|wide");
    expect(graphViewKey("", false, nodes, 639)).toContain("|narrow");
    expect(graphViewKey("", false, nodes, 640)).toContain("|wide");
    // No width keeps the legacy key shape.
    expect(graphViewKey("", false, nodes)).toBe("|0|2|10,0,250,60");
  });

  it("setGraphPrefs with a viewport width stores under the bucketed key", () => {
    useUiStore.getState().setGraphPrefs("ou-1", true, nodes, { spotlight: true }, 390);
    expect(useUiStore.getState().getGraphPrefs(graphViewKey("ou-1", true, nodes, 390)).spotlight).toBe(true);
    expect(useUiStore.getState().getGraphPrefs(graphViewKey("ou-1", true, nodes, 1280)).spotlight).toBe(false);
  });

  it("setGraphPrefs stores under the key and a different key keeps its own prefs", () => {
    useUiStore.getState().setGraphPrefs("ou-1", true, nodes, { spotlight: true });
    useUiStore.getState().setGraphPrefs("ou-1", false, nodes, { spotlight: false });
    const state = useUiStore.getState();
    expect(state.getGraphPrefs(graphViewKey("ou-1", true, nodes))).toEqual({
      scope: "ou-1",
      liveOnly: true,
      spotlight: true,
    });
    expect(state.getGraphPrefs(graphViewKey("ou-1", false, nodes)).spotlight).toBe(false);
    // Unknown key falls back to defaults derived from the key's scope/liveOnly.
    expect(state.getGraphPrefs(graphViewKey("ou-2", false, nodes))).toEqual({
      scope: "ou-2",
      liveOnly: false,
      spotlight: false,
    });
  });

  it("setGraphPrefs without partial preserves a previously stored spotlight", () => {
    useUiStore.getState().setGraphPrefs("ou-1", true, nodes, { spotlight: true });
    useUiStore.getState().setGraphPrefs("ou-1", true, nodes);
    expect(
      useUiStore.getState().getGraphPrefs(graphViewKey("ou-1", true, nodes)).spotlight,
    ).toBe(true);
  });

  it("setGraphPrefs round-trips scope, liveOnly, spotlight and view", () => {
    const view = { x: 12, y: -8, k: 1.5 };
    useUiStore.getState().setGraphPrefs("ou-2", true, nodes, { spotlight: true, view });
    const key = graphViewKey("ou-2", true, nodes);
    expect(useUiStore.getState().getGraphPrefs(key)).toEqual({
      scope: "ou-2",
      liveOnly: true,
      spotlight: true,
      view,
    });
    expect(JSON.parse(sessionStorage.getItem("board-graph-prefs")!)[key]).toEqual({
      scope: "ou-2",
      liveOnly: true,
      spotlight: true,
      view,
    });
    // A later write for the same key preserves spotlight and view.
    useUiStore.getState().setGraphPrefs("ou-2", true, nodes);
    expect(useUiStore.getState().getGraphPrefs(key)).toEqual({
      scope: "ou-2",
      liveOnly: true,
      spotlight: true,
      view,
    });
  });

  it("latestGraphPrefs returns the most recently written entry", () => {
    expect(useUiStore.getState().latestGraphPrefs()).toBeUndefined();
    useUiStore.getState().setGraphPrefs("ou-1", false, nodes, { spotlight: true });
    useUiStore.getState().setGraphPrefs("ou-2", true, nodes, { spotlight: false });
    expect(useUiStore.getState().latestGraphPrefs()).toEqual({
      scope: "ou-2",
      liveOnly: true,
      spotlight: false,
    });
    // Re-writing an older key makes it the most recent again.
    useUiStore.getState().setGraphPrefs("ou-1", false, nodes, { spotlight: true });
    expect(useUiStore.getState().latestGraphPrefs()?.scope).toBe("ou-1");
  });

  it("setGraphPrefs partial may carry scope and liveOnly overrides", () => {
    useUiStore.getState().setGraphPrefs("ou-1", false, nodes, {
      scope: "ou-9",
      liveOnly: true,
      spotlight: true,
    });
    expect(useUiStore.getState().getGraphPrefs(graphViewKey("ou-1", false, nodes))).toEqual({
      scope: "ou-9",
      liveOnly: true,
      spotlight: true,
    });
  });

  it("persists graph prefs to sessionStorage under board-graph-prefs", () => {
    useUiStore.getState().setGraphPrefs("ou-1", true, nodes, { spotlight: true });
    const raw = sessionStorage.getItem("board-graph-prefs");
    expect(raw).toBeTruthy();
    expect(JSON.parse(raw!)[graphViewKey("ou-1", true, nodes)]).toEqual({
      scope: "ou-1",
      liveOnly: true,
      spotlight: true,
    });
  });
});

describe("drawerId store state", () => {
  it("setDrawerId sets and clears the drawer issue id", () => {
    useUiStore.getState().setDrawerId("ou-1");
    expect(useUiStore.getState().drawerId).toBe("ou-1");
    useUiStore.getState().setDrawerId(null);
    expect(useUiStore.getState().drawerId).toBeNull();
  });
});

describe("epicsId and pending queue UI state", () => {
  it("setEpicsId sets and clears the selected epic", () => {
    useUiStore.getState().setEpicsId("ou-9s6");
    expect(useUiStore.getState().epicsId).toBe("ou-9s6");
    useUiStore.getState().setEpicsId(null);
    expect(useUiStore.getState().epicsId).toBeNull();
  });

  it("pending count and banner visibility track separately", () => {
    useUiStore.getState().setPendingCount(2);
    useUiStore.getState().setPendingBannerVisible(true);
    expect(useUiStore.getState().pendingCount).toBe(2);
    expect(useUiStore.getState().pendingBannerVisible).toBe(true);
    useUiStore.getState().clearPendingUI();
    expect(useUiStore.getState().pendingCount).toBe(0);
    expect(useUiStore.getState().pendingBannerVisible).toBe(false);
  });
});
