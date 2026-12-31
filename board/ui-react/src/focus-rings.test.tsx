import { readFileSync } from "node:fs";
import { fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "./components/ui/dialog";
import { Drawer } from "./components/Drawer";
import { NewIssueForm } from "./components/NewIssueForm";

vi.mock("@tanstack/react-router", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@tanstack/react-router")>();
  return { ...actual, useNavigate: () => vi.fn() };
});
import { Board } from "./views/Board";
import { Graph } from "./views/Graph";
import type { Issue } from "./model/types";

vi.mock("@dnd-kit/core", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@dnd-kit/core")>();
  return {
    ...actual,
    DndContext: ({ children }: { children: React.ReactNode }) => <>{children}</>,
    useDroppable: () => ({ setNodeRef: vi.fn(), isOver: false }),
    useDraggable: () => ({ attributes: {}, listeners: {}, setNodeRef: vi.fn(), transform: null, isDragging: false }),
  };
});

const issues: Issue[] = [
  { id: "ou-1", title: "First issue", status: "open", issue_type: "task", priority: 2 },
  { id: "ou-2", title: "Second issue", status: "closed", issue_type: "task", priority: 1 },
];

vi.mock("./api/hooks", () => ({
  useIssues: () => ({ data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() }),
  useUpdateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCloseIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
}));

beforeEach(() => { vi.clearAllMocks(); });

const SELECT_FOCUS = ["focus-visible:outline-none", "focus-visible:ring-2", "focus-visible:ring-text"];

function expectSelectFocus(select: HTMLElement) {
  for (const cls of SELECT_FOCUS) {
    expect(select.className, `select should carry ${cls}`).toContain(cls);
  }
  expect(select.className).not.toContain("ring-accent");
}

function renderWithRoute(component: () => React.ReactNode, path = "/") {
  const rootRoute = createRootRoute({ component });
  const route = createRoute({ getParentRoute: () => rootRoute, path });
  const router = createRouter({ routeTree: rootRoute.addChildren([route]) });
  return render(<RouterProvider router={router} />);
}

describe("dialog built-in Close button", () => {
  it("uses the text-floor focus ring", async () => {
    render(
      <Dialog open onOpenChange={vi.fn()}>
        <DialogContent>
          <DialogTitle>About</DialogTitle>
          <DialogDescription>Focus treatment check.</DialogDescription>
        </DialogContent>
      </Dialog>,
    );
    const close = await screen.findByRole("button", { name: "Close" });
    expect(close.className).toContain("focus-visible:ring-text");
    expect(close.className).not.toContain("ring-accent");
  });
});

describe("native select focus rings", () => {
  it("Board filter selects carry the text-floor focus-visible ring", async () => {
    renderWithRoute(() => <Board />);
    fireEvent.click(await screen.findByRole("button", { name: /More filters/ }));
    for (const label of ["Status", "Type", "Priority", "Assignee", "Epic"]) {
      expectSelectFocus(await screen.findByLabelText(label));
    }
  });

  it("Drawer move select carries the text-floor focus-visible ring", async () => {
    renderWithRoute(() => (
      <Drawer issue={issues[0]} open onOpenChange={vi.fn()} allIssues={issues} />
    ));
    expectSelectFocus(await screen.findByLabelText("Move to"));
  });

  it("NewIssueForm selects carry the text-floor focus-visible ring", async () => {
    render(<NewIssueForm open onOpenChange={vi.fn()} />);
    expectSelectFocus(await screen.findByLabelText("Type"));
    expectSelectFocus(screen.getByLabelText("Priority"));
  });

  it("Graph scope select carries the text-floor focus-visible ring", async () => {
    renderWithRoute(() => <Graph />, "/graph");
    expectSelectFocus(await screen.findByLabelText("Graph scope"));
  });
});

describe("graph node focus-visible", () => {
  it("renders focusable <g> nodes with the graph-node class", async () => {
    renderWithRoute(() => <Graph />, "/graph");
    const node = (await screen.findByRole("button", { name: "Open First issue" })).closest("g")!;
    expect(node.classList.contains("graph-node")).toBe(true);
    expect(node.getAttribute("tabindex")).toBe("0");
  });

  it("styles :focus-visible on the <g> with a stroke, not an outline", () => {
    const css = readFileSync(`${process.cwd()}/src/index.css`, "utf8");
    const match = css.match(/\.graph-node:focus-visible\s*\{([^}]*)\}/);
    expect(match, "index.css should define .graph-node:focus-visible").not.toBeNull();
    const rule = match![1];
    expect(rule).toContain("stroke: var(--color-text)");
    expect(rule).toContain("stroke-width: 2");
    expect(rule).not.toContain("outline");
  });
});
