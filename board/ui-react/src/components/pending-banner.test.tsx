import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { PendingBanner } from "./PendingBanner";

const updateMutate = vi.fn();
const closeMutate = vi.fn();
const createMutate = vi.fn();
vi.mock("../api/hooks", () => ({
  useUpdateIssue: () => ({ mutate: updateMutate, isPending: false }),
  useCloseIssue: () => ({ mutate: closeMutate, isPending: false }),
  useCreateIssue: () => ({ mutate: createMutate, isPending: false }),
  useIssues: () => ({ data: [], isPending: false, isError: false, refetch: vi.fn() }),
  useIssue: () => ({ data: undefined, isPending: false, isError: false }),
}));

const KEY = "board-pending-action";
function seed(queue: unknown[]) { localStorage.setItem(KEY, JSON.stringify(queue)); }

beforeEach(() => { localStorage.clear(); vi.clearAllMocks(); });

describe("PendingBanner", () => {
  it("restores the stored head action on mount and names it", () => {
    seed([{ kind: "update", id: "ou-1", body: { status: "in_progress" } }]);
    render(<PendingBanner />);
    expect(screen.getByText(/You have a change waiting: move ou-1 to In progress\./)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retry" })).toBeInTheDocument();
  });

  it("Retry replays the head update and clears it on success", async () => {
    seed([{ kind: "update", id: "ou-1", body: { status: "in_progress" } }]);
    render(<PendingBanner />);
    fireEvent.click(screen.getByRole("button", { name: "Retry" }));
    expect(updateMutate).toHaveBeenCalledTimes(1);
    const [, callbacks] = updateMutate.mock.calls[0];
    expect(updateMutate.mock.calls[0][0]).toEqual({ id: "ou-1", body: { status: "in_progress" } });
    await act(async () => { callbacks.onSuccess(); });
    await waitFor(() => expect(localStorage.getItem(KEY)).toBeNull());
    expect(screen.queryByRole("button", { name: "Retry" })).not.toBeInTheDocument();
  });

  it("Retry replays a close through the close mutation", () => {
    seed([{ kind: "close", id: "ou-2", body: { reason: "done" } }]);
    render(<PendingBanner />);
    fireEvent.click(screen.getByRole("button", { name: "Retry" }));
    expect(closeMutate).toHaveBeenCalledWith({ id: "ou-2", reason: "done" }, expect.any(Object));
  });

  it("Discard is two-step and reveals the next queued action", () => {
    seed([
      { kind: "update", id: "ou-1", body: { status: "in_progress" } },
      { kind: "close", id: "ou-2", body: {} },
    ]);
    render(<PendingBanner />);
    fireEvent.click(screen.getByRole("button", { name: "Discard" }));
    expect(screen.getByRole("button", { name: "Confirm discard" })).toBeInTheDocument();
    expect(JSON.parse(localStorage.getItem(KEY)!)).toHaveLength(2);
    fireEvent.click(screen.getByRole("button", { name: "Confirm discard" }));
    expect(screen.getByText(/close ou-2/)).toBeInTheDocument();
    expect(JSON.parse(localStorage.getItem(KEY)!)).toHaveLength(1);
  });

  it("renders nothing when the queue is empty", () => {
    render(<PendingBanner />);
    expect(screen.queryByRole("button", { name: "Retry" })).not.toBeInTheDocument();
  });
});
