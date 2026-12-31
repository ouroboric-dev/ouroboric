import { fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi } from "vitest";
import { NeedsYou } from "./NeedsYou";
import type { Issue } from "../model/types";

let issues: Issue[] = [];
vi.mock("../api/hooks", () => ({
  useIssues: () => ({ data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() }),
  useUpdateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCloseIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
}));

function renderNeedsYou() {
  const rootRoute = createRootRoute({ component: () => <NeedsYou /> });
  const route = createRoute({ getParentRoute: () => rootRoute, path: "/needs-you" });
  const router = createRouter({ routeTree: rootRoute.addChildren([route]) });
  return render(<RouterProvider router={router} />);
}

describe("NeedsYou", () => {
  it("empty state says nothing is waiting on you and what belongs here", async () => {
    issues = [{ id: "a", title: "Ordinary", status: "open" }];
    renderNeedsYou();
    expect(await screen.findByText("Nothing is waiting on you")).toBeInTheDocument();
    expect(screen.getByText(/a gate that pauses a build, or an issue flagged for a person/)).toBeInTheDocument();
  });

  it("shows Gates before Flagged, excluding closed and deferred", async () => {
    issues = [
      { id: "flag-1", title: "Flagged task", status: "open", labels: ["needs-human"] },
      { id: "gate-1", title: "Human gate", status: "open", issue_type: "gate", await_type: "human" },
      { id: "flag-closed", title: "Closed flag", status: "closed", labels: ["human"] },
      { id: "flag-deferred", title: "Deferred flag", status: "deferred", labels: ["human"] },
    ];
    renderNeedsYou();
    expect(await screen.findByText("Gates")).toBeInTheDocument();
    const headings = screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent);
    expect(headings.indexOf("Gates 1")).toBeLessThan(headings.indexOf("Flagged 1"));
    expect(screen.getByRole("button", { name: /Open Human gate/ })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /Open Flagged task/ })).toBeInTheDocument();
    expect(screen.queryByText("Closed flag")).not.toBeInTheDocument();
    expect(screen.queryByText("Deferred flag")).not.toBeInTheDocument();
  });

  it("renders a Markdown excerpt of the description, not raw markers", async () => {
    issues = [
      { id: "flag-1", title: "Flagged task", status: "open", labels: ["needs-human"], description: "A **bold** decision.\nMore detail on the next line." },
    ];
    const { container } = renderNeedsYou();
    await screen.findByRole("button", { name: /Open Flagged task/ });
    expect(container.querySelector("strong")?.textContent).toBe("bold");
    expect(screen.queryByText(/\*\*bold\*\*/)).not.toBeInTheDocument();
  });

  it("is read-only: no respond/dismiss/approve controls, click opens the drawer", async () => {
    issues = [{ id: "gate-1", title: "Human gate", status: "open", issue_type: "gate", await_type: "human" }];
    renderNeedsYou();
    fireEvent.click(await screen.findByRole("button", { name: /Open Human gate/ }));
    expect(await screen.findByRole("dialog")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Respond|Dismiss|Approve/i })).not.toBeInTheDocument();
  });
});
