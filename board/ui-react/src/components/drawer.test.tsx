import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi } from "vitest";
import { Drawer } from "./Drawer";
import type { Issue } from "../model/types";

const updateMutate = vi.fn();
const closeMutate = vi.fn();
vi.mock("../api/hooks", () => ({
  useUpdateIssue: () => ({ mutate: updateMutate, isPending: false }),
  useCloseIssue: () => ({ mutate: closeMutate, isPending: false }),
  useIssues: () => ({ data: [], isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, refetch: vi.fn() }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
}));

const issue: Issue = { id: "ou-1", title: "First issue", status: "open", issue_type: "task", priority: 2, labels: ["x"], assignee: "ada" };

function renderDrawer(issueData: Issue, open = true) {
  const rootRoute = createRootRoute({ component: () => <Drawer issue={issueData} open={open} onOpenChange={vi.fn()} allIssues={[issueData]} /> });
  const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
  const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
  return render(<RouterProvider router={router} />);
}

describe("Drawer", () => {
  it("shows Move no-op message", async () => {
    renderDrawer(issue);
    fireEvent.click(await screen.findByRole("button", { name: "Move" }));
    expect(await screen.findByText("No changes to save.")).toBeInTheDocument();
    expect(updateMutate).not.toHaveBeenCalled();
  });
  it("shows gate banner for needs-human labels and facts", async () => {
    renderDrawer({ ...issue, labels: ["needs-human"] });
    expect(await screen.findByText(/needs a human decision/i)).toBeInTheDocument();
    expect(await screen.findByText(/Assignee:/)).toBeInTheDocument();
  });
  it("two-step close names the issue", async () => {
    renderDrawer(issue);
    fireEvent.click(await screen.findByRole("button", { name: "Close issue" }));
    expect(await screen.findByText(/This closes ou-1/)).toBeInTheDocument();
    expect(closeMutate).not.toHaveBeenCalled();
    fireEvent.click(await screen.findByRole("button", { name: "Confirm close ou-1" }));
    expect(closeMutate).toHaveBeenCalledWith({ id: "ou-1", reason: undefined }, expect.any(Object));
  });
  it("shows Reopen for closed issues and no close form", async () => {
    renderDrawer({ ...issue, status: "closed" });
    expect(await screen.findByRole("button", { name: "Reopen issue" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Close issue" })).not.toBeInTheDocument();
  });
  it("focuses the Close button on open", async () => {
    renderDrawer(issue);
    const closeButton = await screen.findByLabelText("Close drawer");
    await waitFor(() => expect(document.activeElement).toBe(closeButton));
  });
});
