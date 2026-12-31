import { act, fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { Board, activeFilterCount } from "./Board";
import { EMPTY_FILTERS, useUiStore } from "../store/ui";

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

beforeEach(() => { vi.clearAllMocks(); dragEndHandler = undefined; useUiStore.setState({ filters: { ...EMPTY_FILTERS, labels: [] } }); });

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

  it("offers Undo for a non-close status drag, restoring the previous status", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    expect(await screen.findByText("First issue")).toBeInTheDocument();
    await act(async () => { dragEndHandler!({ active: { id: "ou-1" }, over: { id: "in_progress" } }); });
    expect(updateMutate).toHaveBeenCalledWith({ id: "ou-1", body: { status: "in_progress" } }, expect.any(Object));
    const callbacks = updateMutate.mock.calls[0][1];
    await act(async () => { callbacks.onSuccess(); });
    expect(await screen.findByText(/First issue moved to In progress/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Undo" }));
    expect(updateMutate).toHaveBeenLastCalledWith({ id: "ou-1", body: { status: "open" } });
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
  it("groups both filter rows at the base breakpoint, not only at sm/lg", async () => {
    renderBoard();
    await screen.findByText("First issue");
    fireEvent.click(await screen.findByRole("button", { name: /More filters/ }));
    const rowFor = (label: string) => screen.getByLabelText(label).closest("div")?.parentElement;
    for (const label of ["Search", "Status", "Assignee", "Labels"]) {
      const row = rowFor(label);
      expect(row, label).not.toBeNull();
      expect(row!.className).toContain("grid-cols-2");
      expect(row!.className).toContain("lg:grid-cols-4");
      expect(row!.className).not.toContain("sm:grid-cols-2");
    }
    expect(rowFor("Search")).not.toBe(rowFor("Assignee"));
  });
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

describe("Board layout polish (Batch 4)", () => {
  it("hides the merged empty Other column and keeps non-empty columns full width", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    await screen.findByText("First issue");
    expect(screen.queryByLabelText("Other")).not.toBeInTheDocument();
    const ready = screen.getByLabelText("Ready");
    expect(ready.className).toContain("w-64");
    expect(ready.className).toContain("shrink-0");
    expect(ready.className).toContain("snap-start");
  });

  it("does not report false counts while loading", async () => {
    queryState = { data: undefined, isPending: true, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    expect(await screen.findByText("Loading issues…")).toBeInTheDocument();
    expect(await screen.findByTestId("board-skeleton")).toBeInTheDocument();
    expect(screen.queryByText(/^\d+ issues$/)).not.toBeInTheDocument();
    expect(screen.queryByText(/Show Done \(\d+\)/)).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Show Done" })).toBeInTheDocument();
  });

  it("groups filters into two rows and shows a clean active-filter count", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    useUiStore.setState({ filters: { ...EMPTY_FILTERS, labels: [], q: "First" } });
    renderBoard();
    expect(await screen.findByText("1 filter active · 1 of 2 issues")).toBeInTheDocument();
    expect(document.querySelector("#board-q")?.closest("[data-filter-row]")?.getAttribute("data-filter-row")).toBe("1");
    expect(document.querySelector("#board-status")?.closest("[data-filter-row]")?.getAttribute("data-filter-row")).toBe("1");
    fireEvent.click(await screen.findByRole("button", { name: /More filters/ }));
    expect(document.querySelector("#board-assignee")?.closest("[data-filter-row]")?.getAttribute("data-filter-row")).toBe("2");
    expect(document.querySelector("#board-epic")?.closest("[data-filter-row]")?.getAttribute("data-filter-row")).toBe("2");
    expect(activeFilterCount(useUiStore.getState().filters)).toBe(1);
  });

  it("collapses secondary filters behind a More filters disclosure", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    expect(document.querySelector("#board-assignee")).toBeNull();
    expect(document.querySelector("#board-labels")).toBeNull();
    const toggle = await screen.findByRole("button", { name: /More filters/ });
    expect(toggle).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(toggle);
    expect(document.querySelector("#board-assignee")).not.toBeNull();
    expect(document.querySelector("#board-epic")).not.toBeNull();
  });

  it("shows an active count on More filters and the issue count with no filters", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    expect(await screen.findByText("2 issues")).toBeInTheDocument();
    useUiStore.setState({ filters: { ...EMPTY_FILTERS, labels: [], assignee: "ada" } });
    expect(await screen.findByRole("button", { name: /More filters \(1 active\)/ })).toBeInTheDocument();
  });

  it("shows the scroll affordance on first paint when the rail overflows, without a scroll event", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    const rail = await screen.findByTestId("board-rail");
    Object.defineProperty(rail, "scrollWidth", { configurable: true, value: 1000 });
    Object.defineProperty(rail, "clientWidth", { configurable: true, value: 300 });
    Object.defineProperty(rail, "scrollLeft", { configurable: true, value: 0, writable: true });
    // Change the visible set so the rail's content re-renders; no scroll fired.
    useUiStore.setState({ filters: { ...EMPTY_FILTERS, labels: [], q: "First" } });
    expect(await screen.findByTestId("board-scroll-hint")).toBeInTheDocument();
  });

  it("shows a scroll affordance on the rail until scrolled to the end", async () => {
    queryState = { data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    const rail = await screen.findByTestId("board-rail");
    Object.defineProperty(rail, "scrollWidth", { configurable: true, value: 1000 });
    Object.defineProperty(rail, "clientWidth", { configurable: true, value: 300 });
    Object.defineProperty(rail, "scrollLeft", { configurable: true, value: 0, writable: true });
    fireEvent.scroll(rail);
    expect(screen.getByTestId("board-scroll-hint")).toBeInTheDocument();
    rail.scrollLeft = 700;
    fireEvent.scroll(rail);
    expect(screen.queryByTestId("board-scroll-hint")).not.toBeInTheDocument();
  });
});

describe("Board status filter from effectiveStatus", () => {
  const blockedList: Issue[] = [
    { id: "ou-1", title: "Blocker issue", status: "open", issue_type: "task", priority: 2 },
    { id: "ou-3", title: "Blocked issue", status: "open", issue_type: "task", priority: 2, dependencies: [{ issue_id: "ou-3", depends_on_id: "ou-1", type: "blocks" }] },
    { id: "ou-4", title: "Ready issue", status: "open", issue_type: "task", priority: 2 },
  ];
  it("offers Blocked and Ready excludes blocked issues", async () => {
    queryState = { data: blockedList, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() };
    renderBoard();
    const select = await screen.findByLabelText("Status") as HTMLSelectElement;
    expect([...select.options].map((o) => o.text)).toContain("Blocked");
    fireEvent.change(select, { target: { value: "Ready" } });
    expect(screen.getByText("Blocker issue")).toBeInTheDocument();
    expect(screen.getByText("Ready issue")).toBeInTheDocument();
    expect(screen.queryByText("Blocked issue")).not.toBeInTheDocument();
    fireEvent.change(select, { target: { value: "Blocked" } });
    expect(screen.getByText("Blocked issue")).toBeInTheDocument();
    expect(screen.queryByText("Ready issue")).not.toBeInTheDocument();
  });
});
