import { fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { Epics, groupEpicNodes } from "./Epics";
import type { EpicTreeNode } from "../model/model";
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

function node(issue: Issue, children: EpicTreeNode[] = []): EpicTreeNode { return { issue, children }; }

describe("groupEpicNodes", () => {
  it("groups in board order then unknown words in first-seen order", async () => {
    const mk = (id: string, status: string): Issue => ({ id, title: id, status, issue_type: "task" });
    const byId = new Map<string, Issue>();
    const nodes = [node(mk("a", "closed")), node(mk("b", "weird")), node(mk("c", "deferred")), node(mk("d", "in_progress")), node(mk("e", "open")), node(mk("f", "pinned")), node(mk("g", "review")), node(mk("h", "other-status"))];
    expect(groupEpicNodes(nodes, byId).map(([name]) => name)).toEqual(["Backlog", "Pinned", "Ready", "In progress", "In review", "Done", "weird", "other-status"]);
  });
});

function renderEpics() {
  const rootRoute = createRootRoute({ component: () => <Epics /> });
  const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
  const epicsRoute = createRoute({ getParentRoute: () => rootRoute, path: "/epics" });
  const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute, epicsRoute]) });
  return render(<RouterProvider router={router} />);
}

describe("Epics index", () => {
  beforeEach(() => { useUiStore.setState({ epicsId: null }); });
  it("shows No epics yet when empty", async () => {
    issues = [];
    renderEpics();
    expect(await screen.findByText("No epics yet")).toBeInTheDocument();
  });
  it("renders no No epic section when there are no orphans", async () => {
    issues = [
      { id: "ou-1", title: "First epic", status: "open", issue_type: "epic" },
      { id: "ou-1.1", title: "Child", status: "open", issue_type: "task", parent: "ou-1" },
    ];
    renderEpics();
    expect(await screen.findByText("First epic")).toBeInTheDocument();
    expect(screen.queryByText("No epic")).not.toBeInTheDocument();
  });
  it("renders the No epic section once when there are orphans", async () => {
    issues = [
      { id: "ou-1", title: "First epic", status: "open", issue_type: "epic" },
      { id: "ou-9", title: "Loose", status: "open", issue_type: "task" },
    ];
    renderEpics();
    expect(await screen.findByText("First epic")).toBeInTheDocument();
    expect(screen.getAllByText("No epic")).toHaveLength(1);
    expect(screen.getByRole("button", { name: /Open Loose/ })).toBeInTheDocument();
  });
  it("lists epics sorted by id with descendant progress", async () => {
    issues = [
      { id: "ou-2", title: "Second epic", status: "open", issue_type: "epic" },
      { id: "ou-1", title: "First epic", status: "open", issue_type: "epic" },
      { id: "ou-1.1", title: "Done child", status: "closed", issue_type: "task", parent: "ou-1" },
      { id: "ou-1.2", title: "Open child", status: "open", issue_type: "task", parent: "ou-1" },
    ];
    renderEpics();
    const buttons = await screen.findAllByRole("button", { name: /Open epic/ });
    expect(buttons.map((b) => b.getAttribute("aria-label"))[0]).toContain("First epic");
    expect(buttons.map((b) => b.getAttribute("aria-label"))[1]).toContain("Second epic");
    expect(screen.getByText("ou-1")).toBeInTheDocument();
    expect(screen.getByText("1/2 closed")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: /Open epic First epic/ }));
    expect(useUiStore.getState().epicsId).toBe("ou-1");
  });
});

describe("Epics tree", () => {
  beforeEach(() => { useUiStore.setState({ epicsId: "ou-1" }); });
  it("breadcrumb, grouped rows, dimmed closed title only, and No epic section", async () => {
    issues = [
      { id: "ou-1", title: "Root epic", status: "open", issue_type: "epic" },
      { id: "ou-1.1", title: "Finished", status: "closed", issue_type: "task", parent: "ou-1", priority: 1 },
      { id: "ou-1.2", title: "Active", status: "in_progress", issue_type: "task", parent: "ou-1", priority: 2 },
      { id: "ou-9", title: "Loose", status: "open", issue_type: "task" },
    ];
    renderEpics();
    expect(await screen.findByText("Epics")).toBeInTheDocument();
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);
    expect(screen.getByRole("heading", { level: 1, name: /Root epic/ })).toBeInTheDocument();
    const finished = screen.getByRole("button", { name: /Open Finished/ });
    expect(finished).toHaveAttribute("data-id", "ou-1.1");
    expect(finished.querySelector(".task-row-title")?.className).toContain("text-muted");
    expect(finished.querySelector(".task-row-meta")?.className).not.toContain("text-muted");
    expect(screen.queryByText("No epic")).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Open Loose/ })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: /^Epics$/ }));
    expect(useUiStore.getState().epicsId).toBeNull();
  });
});
