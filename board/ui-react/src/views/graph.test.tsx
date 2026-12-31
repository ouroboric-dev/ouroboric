import { act, fireEvent, render, screen } from "@testing-library/react";
import { useState } from "react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { Graph } from "./Graph";
import type { Issue } from "../model/types";
import { graphViewKey, useUiStore } from "../store/ui";
import { computeGraphFit, graphLayout } from "../model/graph";

let issues: Issue[] = [];
let pending = false;
let pendingOverride: boolean | null = null;
vi.mock("../api/hooks", () => ({
  useIssues: () => {
    const isPending = pendingOverride ?? pending;
    return { data: isPending ? undefined : issues, isPending, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
  },
  useUpdateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCloseIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
}));

function renderGraph() {
  const rootRoute = createRootRoute({ component: () => <Graph /> });
  const route = createRoute({ getParentRoute: () => rootRoute, path: "/graph" });
  const router = createRouter({ routeTree: rootRoute.addChildren([route]) });
  return { ...render(<RouterProvider router={router} />), router };
}

const fixture: Issue[] = [
  { id: "epic", title: "Root epic", status: "open", issue_type: "epic" },
  { id: "child", title: "Child work", status: "open", parent: "epic", dependencies: [{ depends_on_id: "prereq", type: "blocks" }] },
  { id: "prereq", title: "Prerequisite", status: "open" },
  { id: "lonely", title: "Lonely child", status: "open", parent: "epic" },
  { id: "arch", title: "Archived epic", status: "open", issue_type: "epic", labels: ["archived"] },
];

beforeEach(() => {
  sessionStorage.clear();
  pending = false;
  pendingOverride = null;
  useUiStore.setState({ graphPrefsByKey: {} });
});

let flipPending: (() => void) | null = null;
/** Same Graph instance while the fetch flips pending → loaded, the
 * way a real query cache update re-renders it. */
function PendingHarness() {
  const [isPending, setIsPending] = useState(true);
  pendingOverride = isPending;
  flipPending = () => setIsPending(false);
  return <Graph />;
}

describe("Graph scope", () => {
  it("lists All issues plus epics excluding archived-labelled ones", async () => {
    issues = fixture;
    renderGraph();
    const select = await screen.findByLabelText("Graph scope");
    expect(select).toHaveValue("epic");
    const values = [...select.querySelectorAll("option")].map((o) => o.value);
    expect(values).toEqual(["", "epic"]);
    expect(screen.getByRole("option", { name: "epic" })).toBeInTheDocument();
  });

  it("defaults to the smallest epic and reports issues shown", async () => {
    issues = fixture;
    renderGraph();
    expect(await screen.findByText(/4 issues shown/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Open Child work" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Open Prerequisite" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Open Lonely child" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Open Archived epic" })).not.toBeInTheDocument();
  });

  it("shows the zoom readout and Center button", async () => {
    issues = fixture;
    renderGraph();
    expect(await screen.findByText("Zoom 100%")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Center" })).toBeInTheDocument();
    expect(screen.getByText("Blocked by")).toBeInTheDocument();
    expect(screen.getByText("Child of")).toBeInTheDocument();
    expect(screen.getByText("Related")).toBeInTheDocument();
  });
});

describe("Graph edge labels", () => {
  it("labels a parent-child edge kind once, not on every parent-child edge", async () => {
    issues = [
      { id: "epic", title: "Root epic", status: "open", issue_type: "epic" },
      { id: "child1", title: "Child one", status: "open", dependencies: [{ depends_on_id: "epic", type: "parent-child" }] },
      { id: "child2", title: "Child two", status: "open", dependencies: [{ depends_on_id: "epic", type: "parent-child" }] },
    ];
    const { container } = renderGraph();
    await screen.findByTestId("graph-canvas");
    expect(container.querySelectorAll(".graph-edge-label")).toHaveLength(1);
  });

  it("keeps the Scope select inside the viewport on narrow screens", async () => {
    issues = fixture;
    renderGraph();
    const select = await screen.findByLabelText("Graph scope");
    expect(select.className).toContain("min-w-0");
    expect(select.className).toContain("max-w-full");
  });
});

describe("Graph narrow first paint", () => {
  it("fits a narrow canvas instead of restoring a view saved on a wide canvas", async () => {
    const original = globalThis.ResizeObserver;
    class NarrowResizeObserver {
      constructor(private cb: ResizeObserverCallback) {}
      observe() { this.cb([{ contentRect: { width: 390, height: 420 } } as ResizeObserverEntry], this as unknown as ResizeObserver); }
      unobserve() {}
      disconnect() {}
    }
    globalThis.ResizeObserver = NarrowResizeObserver as unknown as typeof ResizeObserver;
    try {
      issues = fixture;
      const layout = graphLayout(issues, { epicId: "epic" });
      // A view saved without a viewport bucket (the shape older builds
      // wrote, and what a desktop session leaves behind).
      useUiStore.setState({
        graphPrefsByKey: {
          [graphViewKey("epic", false, layout.nodes)]: { scope: "epic", liveOnly: false, spotlight: false, view: { x: 0, y: 0, k: 1 } },
        },
      });
      renderGraph();
      await screen.findByTestId("graph-canvas");
      const expected = computeGraphFit(layout.nodes, 390, 420)!;
      expect(expected.k).not.toBe(1);
      expect(await screen.findByText(`Zoom ${Math.round(expected.k * 100)}%`)).toBeInTheDocument();
    } finally {
      globalThis.ResizeObserver = original;
    }
  });
});

describe("Graph cold-load fit", () => {
  it("fits the canvas when data arrives after mount, not only with synchronous data", async () => {
    const original = globalThis.ResizeObserver;
    class NarrowResizeObserver {
      constructor(private cb: ResizeObserverCallback) {}
      observe() { this.cb([{ contentRect: { width: 390, height: 420 } } as ResizeObserverEntry], this as unknown as ResizeObserver); }
      unobserve() {}
      disconnect() {}
    }
    globalThis.ResizeObserver = NarrowResizeObserver as unknown as typeof ResizeObserver;
    try {
      issues = fixture;
      const rootRoute = createRootRoute({ component: PendingHarness });
      const route = createRoute({ getParentRoute: () => rootRoute, path: "/graph" });
      const router = createRouter({ routeTree: rootRoute.addChildren([route]) });
      render(<RouterProvider router={router} />);
      expect(await screen.findByText("Loading issues…")).toBeInTheDocument();
      act(() => flipPending!());
      const layout = graphLayout(issues, { epicId: "epic" });
      const expected = computeGraphFit(layout.nodes, 390, 420)!;
      expect(expected.k).not.toBe(1);
      expect(await screen.findByText(`Zoom ${Math.round(expected.k * 100)}%`)).toBeInTheDocument();
    } finally {
      globalThis.ResizeObserver = original;
    }
  });
});

describe("Graph narrow viewport", () => {
  it("defaults to a readable list below 640px and shows the graph on request", async () => {
    const original = window.matchMedia;
    window.matchMedia = (() => ({ matches: true, media: "", addEventListener: () => {}, removeEventListener: () => {} })) as unknown as typeof window.matchMedia;
    try {
      issues = fixture;
      renderGraph();
      expect(await screen.findByText("Child work")).toBeInTheDocument();
      expect(screen.getByText(/List view — open an issue from the list/)).toBeInTheDocument();
      expect(screen.queryByText(/Drag to pan, scroll to zoom/)).not.toBeInTheDocument();
      expect(screen.queryByTestId("graph-canvas")).not.toBeInTheDocument();
      expect(screen.queryByLabelText("Zoom in")).not.toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Show graph" }));
      expect(await screen.findByTestId("graph-canvas")).toBeInTheDocument();
    } finally {
      window.matchMedia = original;
    }
  });
});

describe("Graph live-only filter", () => {
  it("hides closed and unlinked beads and reports hidden by filter", async () => {
    issues = [
      { id: "epic", title: "Root epic", status: "closed", issue_type: "epic" },
      { id: "work", title: "Work", status: "open", parent: "epic", dependencies: [{ depends_on_id: "prereq", type: "blocks" }] },
      { id: "prereq", title: "Prerequisite", status: "open" },
      { id: "lonely", title: "Lonely", status: "open", parent: "epic" },
    ];
    renderGraph();
    fireEvent.click(await screen.findByLabelText(/Live dependencies only/));
    expect(await screen.findByText(/3 issues shown · 1 hidden by filter/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Open Lonely" })).not.toBeInTheDocument();
  });
});

describe("Graph prefs restore and persistence", () => {
  const restoreFixture: Issue[] = [
    { id: "epic", title: "Root epic", status: "closed", issue_type: "epic" },
    { id: "work", title: "Work", status: "open", parent: "epic", dependencies: [{ depends_on_id: "prereq", type: "blocks" }] },
    { id: "prereq", title: "Prerequisite", status: "open" },
    { id: "lonely", title: "Lonely", status: "open", parent: "epic" },
  ];

  it("restores stored scope, liveOnly and spotlight on remount", async () => {
    issues = restoreFixture;
    const layout = graphLayout(issues, { epicId: "", liveOnly: true });
    useUiStore.setState({
      graphPrefsByKey: {
        [graphViewKey("", true, layout.nodes)]: { scope: "", liveOnly: true, spotlight: true },
      },
    });
    renderGraph();
    const select = await screen.findByLabelText("Graph scope");
    expect(select).toHaveValue("");
    expect(await screen.findByText(/3 issues shown · 1 hidden by filter/)).toBeInTheDocument();
    expect(screen.getByLabelText(/Live dependencies only/)).toBeChecked();
    expect(screen.getByLabelText(/Spotlight dependencies/)).toBeChecked();
  });

  it("Center with a zero-size canvas leaves the view unmoved", async () => {
    issues = fixture;
    renderGraph();
    await screen.findByTestId("graph-canvas");
    fireEvent.click(await screen.findByRole("button", { name: "Center" }));
    expect(screen.getByText("Zoom 100%")).toBeInTheDocument();
    const layout = graphLayout(issues, { epicId: "epic" });
    expect(useUiStore.getState().getGraphPrefs(graphViewKey("epic", false, layout.nodes)).view).toBeUndefined();
  });

  it("writing a new scope persists it through setGraphPrefs", async () => {
    issues = fixture;
    renderGraph();
    const select = await screen.findByLabelText("Graph scope");
    fireEvent.change(select, { target: { value: "" } });
    await screen.findByText(/4 issues shown/);
    const values = Object.values(useUiStore.getState().graphPrefsByKey);
    expect(values.some((prefs) => prefs.scope === "" && prefs.liveOnly === false)).toBe(true);
  });

  it("Center persists the fitted view into the store", async () => {
    const original = globalThis.ResizeObserver;
    class FakeResizeObserver {
      constructor(private cb: ResizeObserverCallback) {}
      observe() { this.cb([{ contentRect: { width: 800, height: 600 } } as ResizeObserverEntry], this as unknown as ResizeObserver); }
      unobserve() {}
      disconnect() {}
    }
    globalThis.ResizeObserver = FakeResizeObserver as unknown as typeof ResizeObserver;
    try {
      issues = fixture;
      renderGraph();
      await screen.findByTestId("graph-canvas");
      fireEvent.click(await screen.findByRole("button", { name: "Center" }));
      const layout = graphLayout(issues, { epicId: "epic" });
      const expected = computeGraphFit(layout.nodes, 800, 600)!;
      const stored = useUiStore.getState().getGraphPrefs(graphViewKey("epic", false, layout.nodes, 800));
      expect(stored.view).toEqual(expected);
    } finally {
      globalThis.ResizeObserver = original;
    }
  });
});

describe("Graph spotlight", () => {
  it("spotlighting a node dims non-neighbours and offers upstream/downstream counts", async () => {
    issues = [
      { id: "a", title: "Prerequisite", status: "open" },
      { id: "b", title: "Middle", status: "open", dependencies: [{ depends_on_id: "a", type: "blocks" }] },
      { id: "c", title: "Leaf", status: "open", dependencies: [{ depends_on_id: "b", type: "blocks" }] },
      { id: "z", title: "Unrelated", status: "open" },
    ];
    renderGraph();
    // Unscoped (no epics): all four beads visible.
    fireEvent.click(await screen.findByLabelText(/Spotlight dependencies/));
    fireEvent.click(await screen.findByRole("button", { name: "Spotlight Middle" }));
    expect(await screen.findByRole("button", { name: "b · 1 upstream · 1 downstream" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Open b" })).toBeInTheDocument();
    const unrelated = screen.getByRole("button", { name: "Spotlight Unrelated" }).closest("g")!;
    expect(unrelated.getAttribute("opacity")).toBe("0.45");
    const middle = screen.getByRole("button", { name: "Spotlight Middle" }).closest("g")!;
    expect(middle.getAttribute("opacity")).not.toBe("0.2");
  });
});
