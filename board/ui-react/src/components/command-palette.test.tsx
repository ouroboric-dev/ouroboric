import { render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi } from "vitest";
import { CommandPalette } from "./CommandPalette";
import { useUiStore } from "../store/ui";

// cmdk observes its list; jsdom has no ResizeObserver.
const ResizeObserverStub = class { observe() {} unobserve() {} disconnect() {} };
(globalThis as Record<string, unknown>).ResizeObserver = ResizeObserverStub;
(window as unknown as Record<string, unknown>).ResizeObserver = ResizeObserverStub;

vi.mock("../api/hooks", () => ({
  useIssues: () => ({ data: [], isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, error: null, refetch: vi.fn() }),
}));

function renderPalette() {
  const rootRoute = createRootRoute({ component: () => <CommandPalette open onOpenChange={vi.fn()} /> });
  const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
  const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
  return render(<RouterProvider router={router} />);
}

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
