import { readFileSync } from "node:fs";
import { fireEvent, render, screen } from "@testing-library/react";
import { RouterProvider, createRootRoute, createRoute, createRouter } from "@tanstack/react-router";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { Shell } from "./Shell";

vi.mock("../api/hooks", () => ({
  useIssues: () => ({ data: [], isPending: false, isError: false, isFetching: false, dataUpdatedAt: 0, refetch: vi.fn() }),
  useCreateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useUpdateIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useCloseIssue: () => ({ mutate: vi.fn(), isPending: false }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
}));

beforeEach(() => { vi.clearAllMocks(); });

function renderShell() {
  const rootRoute = createRootRoute({ component: () => <Shell><p>Child view</p></Shell> });
  const indexRoute = createRoute({ getParentRoute: () => rootRoute, path: "/" });
  const router = createRouter({ routeTree: rootRoute.addChildren([indexRoute]) });
  return render(<RouterProvider router={router} />);
}

describe("Shell New issue wiring", () => {
  it("header New button opens the New issue form", async () => {
    renderShell();
    fireEvent.click(await screen.findByRole("button", { name: /New/ }));
    expect(await screen.findByLabelText("Title")).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "New issue" })).toBeInTheDocument();
  });

  it("the n shortcut opens the New issue form", async () => {
    renderShell();
    await screen.findByRole("button", { name: /New/ });
    fireEvent.keyDown(document, { key: "n" });
    expect(await screen.findByLabelText("Title")).toBeInTheDocument();
  });

  it("shows the Ouroboric logo at the brand-minimum 36px height", async () => {
    renderShell();
    const logo = await screen.findByAltText("Ouroboric");
    expect(logo).toHaveClass("logo");
    const css = readFileSync(`${process.cwd()}/src/index.css`, "utf8");
    expect(css).toMatch(/\.logo\s*\{[^}]*height:\s*36px;/);
    // An explicit dark toggle (not just the system scheme) must show
    // the dark logo instead of hiding the light one and showing none.
    expect(css).toMatch(/:root\[data-theme="dark"\]\s*\.logo-dark\s*\{[^}]*display:\s*block;/);
  });

  it("keeps visible About and Refresh labels at narrow widths", async () => {
    renderShell();
    expect(await screen.findByText("About")).toBeVisible();
    expect(screen.getByText("Refresh")).toBeVisible();
  });

  it("collapses the keyboard map into a details element", async () => {
    renderShell();
    expect(await screen.findByText("Keyboard shortcuts")).toBeInTheDocument();
    expect(document.querySelector("details")).not.toBeNull();
  });

  it("labels the header palette control Jump to issue, not Search", async () => {
    renderShell();
    expect(await screen.findByRole("button", { name: /Jump to issue/ })).toBeInTheDocument();
    expect(screen.queryByText("Search issues")).not.toBeInTheDocument();
  });

  it("has no fake Sign in toggle", () => {
    renderShell();
    expect(screen.queryByRole("button", { name: /^Sign in$/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Signed in" })).not.toBeInTheDocument();
  });

  it("About describes the signed-in session / pending flow honestly", async () => {
    renderShell();
    fireEvent.click(await screen.findByRole("button", { name: /About/ }));
    const text = await screen.findByText(/signed-in browser session/i);
    expect(text).toBeInTheDocument();
    expect(screen.queryByText(/signing in with GitHub enables changes/i)).not.toBeInTheDocument();
  });
});
