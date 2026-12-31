import { fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { Graph } from "./Graph";
import type { Issue } from "../model/types";
import { useUiStore } from "../store/ui";

let issues: Issue[] = [];
vi.mock("../api/hooks", () => ({
  useIssues: () => ({ data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() }),
  useUpdateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCloseIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
}));

function renderGraph() {
  const rootRoute = createRootRoute({ component: () => <Graph /> });
  const route = createRoute({ getParentRoute: () => rootRoute, path: "/graph" });
  const router = createRouter({ routeTree: rootRoute.addChildren([route]) });
  return render(<RouterProvider router={router} />);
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
  useUiStore.setState({ graphPrefsByKey: {} });
});

describe("Graph scope", () => {
  it("lists All issues plus epics excluding archived-labelled ones", async () => {
    issues = fixture;
    renderGraph();
    const select = await screen.findByLabelText("Graph scope");
    expect(select).toHaveValue("epic");
    const values = [...select.querySelectorAll("option")].map((o) => o.value);
    expect(values).toEqual(["", "epic"]);
    expect(screen.getByText("epic · Root epic")).toBeInTheDocument();
  });

  it("defaults to the smallest epic and reports beads shown", async () => {
    issues = fixture;
    renderGraph();
    expect(await screen.findByText(/4 beads shown/)).toBeInTheDocument();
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
    expect(await screen.findByText(/3 beads shown · 1 hidden by filter/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Open Lonely" })).not.toBeInTheDocument();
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
    expect(unrelated.getAttribute("opacity")).toBe("0.2");
    const middle = screen.getByRole("button", { name: "Spotlight Middle" }).closest("g")!;
    expect(middle.getAttribute("opacity")).not.toBe("0.2");
  });
});
