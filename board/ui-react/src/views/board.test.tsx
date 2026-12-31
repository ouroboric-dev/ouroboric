import { fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { Board } from "./Board";
import { ApiError } from "../api/client";
import type { Issue } from "../model/types";

const issues: Issue[] = [
  { id: "ou-1", title: "First issue", status: "open", issue_type: "task", priority: 2 },
  { id: "ou-2", title: "Second issue", status: "closed", issue_type: "task", priority: 1 },
];

let queryState: Record<string, unknown> = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
const updateMutate = vi.fn();
const closeMutate = vi.fn();
vi.mock("../api/hooks", () => ({
  useIssues: () => queryState,
  useUpdateIssue: () => ({ mutate: updateMutate, isPending: false }),
  useCloseIssue: () => ({ mutate: closeMutate, isPending: false }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
}));

beforeEach(() => { vi.clearAllMocks(); });

function renderBoard() {
  const rootRoute = createRootRoute({ component: () => <Board /> });
  const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
  const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
  return render(<RouterProvider router={router} />);
}

describe("Board fetch-error state", () => {
  it("keeps last-loaded data with a banner when a refetch fails (5xx)", async () => {
    queryState = { ...queryState, isError: true, error: new ApiError(500, "boom"), data: issues };
    renderBoard();
    expect(await screen.findByText(/The tracker returned an error\. Showing the last loaded issues\./)).toBeInTheDocument();
    expect(screen.getByText("First issue")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: /Show Done/ }));
    expect(screen.getByText("Second issue")).toBeInTheDocument();
  });

  it("shows the full error state only when there is no data", async () => {
    queryState = { ...queryState, isError: true, error: new ApiError(500, "boom"), data: undefined };
    renderBoard();
    expect(await screen.findByText(/Could not load issues/)).toBeInTheDocument();
    expect(screen.queryByText("First issue")).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Open First issue/ })).not.toBeInTheDocument();
  });

  it("is status-aware: 401 prompts sign-in, 409 names the conflict", async () => {
    queryState = { ...queryState, isError: true, error: new ApiError(401, "no"), data: issues };
    const first = renderBoard();
    expect(await screen.findByText(/Sign in with GitHub/)).toBeInTheDocument();
    expect(screen.getByText("First issue")).toBeInTheDocument();
    first.unmount();
    queryState = { ...queryState, isError: true, error: new ApiError(409, "conflict"), data: issues };
    renderBoard();
    expect(await screen.findByText(/changed since you loaded it/)).toBeInTheDocument();
    expect(screen.getByText("First issue")).toBeInTheDocument();
  });
});
