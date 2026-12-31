import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { useState } from "react";
import { Drawer } from "./Drawer";
import type { Issue } from "../model/types";

beforeEach(() => { localStorage.clear(); vi.clearAllMocks(); });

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
  it("anchors to the right edge instead of centering", async () => {
    renderDrawer(issue);
    const dialog = await screen.findByRole("dialog");
    expect(dialog.className).toContain("right-0");
    expect(dialog.className).toContain("left-auto");
    expect(dialog.className).not.toContain("left-1/2");
  });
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
  it("renders description and notes as Markdown sections, not raw text", async () => {
    renderDrawer({ ...issue, description: "# Heading\n\n- first item\n- second item", notes: "plain *note* text" });
    expect(await screen.findByRole("heading", { name: "Heading" })).toBeInTheDocument();
    expect(screen.getByText("first item")).toBeInTheDocument();
    expect(screen.queryByText(/^\s*# Heading\s*$/)).not.toBeInTheDocument();
    expect(screen.getByText("Description")).toBeInTheDocument();
    expect(screen.getByText("Notes")).toBeInTheDocument();
    expect(screen.getByText(/plain/)).toBeInTheDocument();
    expect(screen.getByText("note").tagName).toBe("EM");
  });
  it("omits Markdown sections when description and notes are absent", async () => {
    renderDrawer(issue);
    await screen.findByRole("button", { name: "Move" });
    expect(screen.queryByText("Description")).not.toBeInTheDocument();
    expect(screen.queryByText("Notes")).not.toBeInTheDocument();
  });
  it("shows Reopen for closed issues and no close form", async () => {
    renderDrawer({ ...issue, status: "closed" });
    expect(await screen.findByRole("button", { name: "Reopen issue" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Close issue" })).not.toBeInTheDocument();
  });
  it("shows Blockers, Dependents and Children like the issue page", async () => {
    const blocker: Issue = { id: "ou-0", title: "Blocker", status: "open", issue_type: "task" };
    const dependent: Issue = { id: "ou-2", title: "Dependent", status: "open", issue_type: "task", dependencies: [{ depends_on_id: "ou-1", type: "blocks" }] };
    const child: Issue = { id: "ou-1.1", title: "Child task", status: "open", issue_type: "task", parent: "ou-1" };
    const rootRoute = createRootRoute({
      component: () => <Drawer issue={{ ...issue, dependencies: [{ depends_on_id: "ou-0", type: "blocks" }] }} open onOpenChange={vi.fn()} allIssues={[issue, blocker, dependent, child]} />,
    });
    const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
    const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
    render(<RouterProvider router={router} />);
    expect(await screen.findByRole("heading", { name: "Blockers" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Blocker \(ou-0\)/ })).toBeInTheDocument();
    expect(await screen.findByRole("heading", { name: "Dependents" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Dependent \(ou-2\)/ })).toBeInTheDocument();
    expect(await screen.findByRole("heading", { name: "Children" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /Open Child task/ })).toBeInTheDocument();
  });

  it("has a single Close control, the 44px custom one", async () => {
    renderDrawer(issue);
    const closeDrawer = await screen.findByLabelText("Close drawer");
    expect(closeDrawer).toBeInTheDocument();
    expect(closeDrawer.className.split(/\s+/)).toContain("shrink-0");
    expect(screen.queryByRole("button", { name: "Close" })).not.toBeInTheDocument();
  });

  it("focuses the title on open, not the destructive Close button", async () => {
    renderDrawer(issue);
    const title = await screen.findByRole("heading", { name: "First issue" });
    await waitFor(() => expect(document.activeElement).toBe(title));
    expect(document.activeElement).not.toBe(await screen.findByLabelText("Close drawer"));
  });
  it("keeps the undo banner when the same issue refetches as a new object", async () => {
    let setCurrent: (issue: Issue) => void = () => undefined;
    function Harness() {
      const [current, setter] = useState<Issue>(issue);
      setCurrent = setter;
      return <Drawer issue={current} open onOpenChange={vi.fn()} allIssues={[current]} />;
    }
    const rootRoute = createRootRoute({ component: Harness });
    const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
    const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
    render(<RouterProvider router={router} />);
    const select = await screen.findByLabelText("Move to");
    fireEvent.change(select, { target: { value: "in_progress" } });
    fireEvent.click(screen.getByRole("button", { name: "Move" }));
    expect(updateMutate).toHaveBeenCalledTimes(1);
    const callbacks = updateMutate.mock.calls[0][1];
    await act(async () => { callbacks.onSuccess(); });
    expect(await screen.findByText("Saved.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Undo" })).toBeInTheDocument();
    // Refetch: a brand-new issue object for the same id (as a write
    // invalidation produces). The undo banner must survive.
    await act(async () => { setCurrent({ ...issue, status: "in_progress" }); });
    expect(screen.getByRole("button", { name: "Undo" })).toBeInTheDocument();
    expect(screen.getByText("Saved.")).toBeInTheDocument();
  });
  it("calls onOpenChange(false) from its Close button so views clear the store drawerId", async () => {
    const onOpenChange = vi.fn();
    const rootRoute = createRootRoute({ component: () => <Drawer issue={issue} open onOpenChange={onOpenChange} allIssues={[issue]} /> });
    const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
    const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
    render(<RouterProvider router={router} />);
    fireEvent.click(await screen.findByLabelText("Close drawer"));
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });
  it("restores a stored pending action for this issue on open", async () => {
    localStorage.setItem("board-pending-action", JSON.stringify([{ kind: "update", id: "ou-1", body: { status: "in_progress" } }]));
    renderDrawer(issue);
    expect(await screen.findByText(/You have a change waiting/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retry" })).toBeInTheDocument();
  });
});
