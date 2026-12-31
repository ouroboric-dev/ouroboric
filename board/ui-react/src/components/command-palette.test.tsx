import { render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi } from "vitest";
import { CommandPalette } from "./CommandPalette";
import type { Issue } from "../model/types";
import { useUiStore } from "../store/ui";

// cmdk observes its list; jsdom has no ResizeObserver.
const ResizeObserverStub = class { observe() {} unobserve() {} disconnect() {} };
(globalThis as Record<string, unknown>).ResizeObserver = ResizeObserverStub;
(window as unknown as Record<string, unknown>).ResizeObserver = ResizeObserverStub;

let issues: Issue[] = [];
vi.mock("../api/hooks", () => ({
  useIssues: () => ({ data: issues, isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() }),
}));

function renderPalette() {
  const rootRoute = createRootRoute({ component: () => <CommandPalette open onOpenChange={vi.fn()} /> });
  const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
  const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
  return render(<RouterProvider router={router} />);
}

describe("CommandPalette grouping", () => {
  it("groups Views, Actions and Issues, pinning actions above issues", async () => {
    issues = [
      { id: "ou-1", title: "First issue", status: "open" },
      { id: "ou-2", title: "Second issue", status: "open" },
    ];
    renderPalette();
    await screen.findByLabelText("Search issues, views, actions");
    // cmdk group headings are visual only (aria-hidden), so check the
    // rendered order by text position.
    const text = document.body.textContent ?? "";
    expect(text.indexOf("Views")).toBeLessThan(text.indexOf("Actions"));
    expect(text.indexOf("Actions")).toBeLessThan(text.indexOf("Issues"));
    expect(text.indexOf("New issue")).toBeLessThan(text.indexOf("First issue"));
  });
});

describe("CommandPalette focus", () => {
  it("focuses its input when open", async () => {
    renderPalette();
    const input = await screen.findByLabelText("Search issues, views, actions");
    expect(document.activeElement).toBe(input);
  });

  it("clears a store drawerId when it opens", async () => {
    useUiStore.setState({ drawerId: "ou-1" });
    renderPalette();
    await screen.findByLabelText("Search issues, views, actions");
    expect(useUiStore.getState().drawerId).toBeNull();
  });
});
