import { act, fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { Board } from "./Board";

let dragEndHandler: ((event: { active: { id: string }; over: { id: string } | null }) => void) | undefined;
vi.mock("@dnd-kit/core", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@dnd-kit/core")>();
  return {
    ...actual,
    DndContext: ({ children, onDragEnd }: { children: React.ReactNode; onDragEnd?: typeof dragEndHandler }) => {
      dragEndHandler = onDragEnd;
      return <>{children}</>;
    },
    useDroppable: () => ({ setNodeRef: vi.fn(), isOver: false }),
    useDraggable: () => ({ attributes: {}, listeners: {}, setNodeRef: vi.fn(), transform: null, isDragging: false }),
  };
});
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

beforeEach(() => { vi.clearAllMocks(); dragEndHandler = undefined; });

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

  it("keeps the drag-to-Done Undo banner across a list refetch", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    const rootRoute = createRootRoute({ component: () => <Board /> });
    const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
    const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
    const view = render(<RouterProvider router={router} />);
    expect(await screen.findByText("First issue")).toBeInTheDocument();

    // Successful close drop: drag ou-1 onto Done, then the mutation succeeds.
    expect(dragEndHandler).toBeDefined();
    await act(async () => { dragEndHandler!({ active: { id: "ou-1" }, over: { id: "done" } }); });
    expect(closeMutate).toHaveBeenCalledWith({ id: "ou-1" }, expect.any(Object));
    const callbacks = closeMutate.mock.calls[0][1];
    await act(async () => { callbacks.onSuccess(); });
    expect(await screen.findByText(/First issue closed/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Undo" })).toBeInTheDocument();

    // List refetch (the invalidation a successful close triggers): a new
    // dataUpdatedAt, new issue objects, issue now closed. The banner must
    // survive, not be cleared by the refetch itself.
    queryState = {
      data: [{ ...issues[0], status: "closed" }, issues[1]],
      isPending: false, isError: false, isFetching: true, dataUpdatedAt: 1000, error: null, refetch: vi.fn(),
    };
    view.rerender(<RouterProvider router={router} />);
    expect(screen.getByRole("button", { name: "Undo" })).toBeInTheDocument();
    expect(screen.getByText(/First issue closed/)).toBeInTheDocument();

    // ... and once the refetch settles, with yet another dataUpdatedAt.
    queryState = { ...queryState, isFetching: false, dataUpdatedAt: 2000 };
    view.rerender(<RouterProvider router={router} />);
    expect(screen.getByRole("button", { name: "Undo" })).toBeInTheDocument();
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

describe("Board narrow-viewport overflow guards", () => {
  it("every filter select can shrink and never exceeds its grid track", async () => {
    const { container } = renderBoard();
    await screen.findByText("First issue");
    const selects = container.querySelectorAll("select");
    expect(selects.length).toBeGreaterThan(0);
    for (const select of selects) {
      expect(select.className).toContain("min-w-0");
      expect(select.className).toContain("max-w-full");
    }
  });
});
