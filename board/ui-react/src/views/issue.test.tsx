import { render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { Issue } from "./Issue";
import { ApiError } from "../api/client";
import type { Issue as IssueType } from "../model/types";

vi.mock("../components/Drawer", () => ({ Drawer: () => null }));

let issueState: Record<string, unknown> = { data: undefined, isPending: false, isError: false, isFetching: false, error: null };
let listState: Record<string, unknown> = { data: [], isPending: false, isError: false, isFetching: false, error: null, refetch: vi.fn() };
vi.mock("../api/hooks", () => ({
  useIssue: () => issueState,
  useIssues: () => listState,
  useUpdateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCloseIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
}));

const epic: IssueType = { id: "ou-1", title: "Root epic", status: "open", issue_type: "epic" };
const child: IssueType = {
  id: "ou-1.1", title: "Child task", status: "in_progress", issue_type: "task", parent: "ou-1",
  priority: 1, labels: ["alpha"], assignee: "ada", created_at: "2026-01-02T00:00:00Z", updated_at: "2026-01-03T00:00:00Z",
  description: "# Spec\n\n- [ ] todo", close_reason: "Closed",
};

function renderIssue(id = "ou-1.1") {
  const rootRoute = createRootRoute({ component: () => <Issue id={id} /> });
  const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
  const issueRoute = createRoute({ getParentRoute: () => rootRoute, path: "/issue/$id" });
  const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute, issueRoute]) });
  return render(<RouterProvider router={router} />);
}

describe("Issue record page", () => {
  beforeEach(() => {
    issueState = { data: child, isPending: false, isError: false, isFetching: false, error: null };
    listState = { data: [epic, child], isPending: false, isError: false, isFetching: false, error: null, refetch: vi.fn() };
  });
  it("renders breadcrumb, one h1, facts dl with absolute dates and Labels, and omits Closed close reason", async () => {
    renderIssue();
    expect(await screen.findByRole("heading", { level: 1, name: "Child task" })).toBeInTheDocument();
    expect(screen.queryAllByRole("heading", { level: 1 })).toHaveLength(1); // one title only
    const crumb = screen.getByRole("link", { name: "Root epic" });
    expect(crumb).toHaveAttribute("href", "/issue/ou-1");
    expect(screen.getByText("Child task", { selector: "[aria-current='page']" })).toBeInTheDocument();
    const dl = document.querySelector("dl");
    expect(dl).not.toBeNull();
    expect(await screen.findByText("Jan 2, 2026")).toBeInTheDocument();
    expect(screen.getByText("alpha")).toBeInTheDocument();
    expect(screen.queryByText("Close reason")).toBeNull();
    expect(screen.getByRole("heading", { name: "Description" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Edit" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /Back/ })).toBeInTheDocument();
  });
  it("shows a real close reason", async () => {
    issueState = { ...issueState, data: { ...child, close_reason: "Done in factory run" } };
    renderIssue();
    expect(await screen.findByRole("heading", { name: "Close reason" })).toBeInTheDocument();
    expect(await screen.findByText("Done in factory run")).toBeInTheDocument();
  });
  it("shows loading first, not-found on 404/422, error otherwise", async () => {
    issueState = { data: undefined, isPending: true, isError: false, error: null };
    const first = renderIssue("nope");
    expect(await screen.findByText("Loading issue…")).toBeInTheDocument();
    first.unmount();
    issueState = { data: undefined, isPending: false, isError: true, error: new ApiError(422) };
    const second = renderIssue("nope");
    expect(await screen.findByText("Issue not found: nope")).toBeInTheDocument();
    second.unmount();
    issueState = { data: undefined, isPending: false, isError: true, error: new ApiError(500) };
    renderIssue("nope");
    expect(await screen.findByText(/The tracker returned an error \(500\)/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retry" })).toBeInTheDocument();
  });
});
