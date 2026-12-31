import { act, fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi, beforeEach } from "vitest";
import { ApiError } from "../api/client";
import { NewIssueForm, createBody } from "./NewIssueForm";

const createMutate = vi.fn();
vi.mock("../api/hooks", () => ({
  useCreateIssue: () => ({ mutate: createMutate, isPending: false }),
}));

const navigateMock = vi.fn();
vi.mock("@tanstack/react-router", () => ({
  useNavigate: () => navigateMock,
}));

beforeEach(() => { vi.clearAllMocks(); });

function renderForm(open = true) {
  return render(<NewIssueForm open={open} onOpenChange={vi.fn()} />);
}

async function openForm() {
  renderForm();
  return screen.findByRole("dialog");
}

describe("createBody (vanilla parity)", () => {
  it("trims the title and omits empty optionals", () => {
    expect(createBody({ title: "  Fix it  ", description: "", type: "", priority: "", labels: "", assignee: "", notes: "" })).toEqual({ title: "Fix it" });
    expect(createBody({ title: "   " })).toEqual({});
    expect(createBody({})).toEqual({});
  });
  it("converts priority to Number and splits labels", () => {
    expect(createBody({ title: "T", description: "d", type: "bug", priority: "1", labels: " ui , , api ", assignee: "ada", notes: "n" }))
      .toEqual({ title: "T", description: "d", type: "bug", priority: 1, labels: ["ui", "api"], assignee: "ada", notes: "n" });
    expect(createBody({ title: "T", priority: "2" }).priority).toBe(2);
  });
});

describe("NewIssueForm", () => {
  it("gives the textareas the text-floor focus ring", async () => {
    await openForm();
    for (const label of ["Description", "Notes"]) {
      expect(screen.getByLabelText(label).className).toContain("focus-visible:ring-text");
    }
  });

  it("requires a title: error, aria-invalid and focus on empty submit", async () => {
    await openForm();
    const title = screen.getByLabelText("Title");
    fireEvent.click(screen.getByRole("button", { name: "Create issue" }));
    expect(await screen.findByText("A title is required.")).toBeInTheDocument();
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(title);
    expect(createMutate).not.toHaveBeenCalled();
  });

  it("submits the vanilla-shaped payload", async () => {
    await openForm();
    fireEvent.change(screen.getByLabelText("Title"), { target: { value: "  New thing  " } });
    fireEvent.change(screen.getByLabelText("Description"), { target: { value: "desc" } });
    fireEvent.change(screen.getByLabelText("Type"), { target: { value: "bug" } });
    fireEvent.change(screen.getByLabelText("Priority"), { target: { value: "1" } });
    fireEvent.change(screen.getByLabelText("Labels"), { target: { value: "ui, api" } });
    fireEvent.change(screen.getByLabelText("Assignee"), { target: { value: "ada" } });
    fireEvent.change(screen.getByLabelText("Notes"), { target: { value: "note" } });
    fireEvent.click(screen.getByRole("button", { name: "Create issue" }));
    expect(createMutate).toHaveBeenCalledWith(
      { title: "New thing", description: "desc", type: "bug", priority: 1, labels: ["ui", "api"], assignee: "ada", notes: "note" },
      expect.any(Object),
    );
  });

  it("closes and navigates to the new issue on success with a string id", async () => {
    const onOpenChange = vi.fn();
    render(<NewIssueForm open onOpenChange={onOpenChange} />);
    fireEvent.change(await screen.findByLabelText("Title"), { target: { value: "New thing" } });
    fireEvent.click(screen.getByRole("button", { name: "Create issue" }));
    const callbacks = createMutate.mock.calls[0][1];
    await act(async () => { callbacks.onSuccess({ id: "ou-42" }); });
    expect(navigateMock).toHaveBeenCalledWith({ to: "/issue/$id", params: { id: "ou-42" } });
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });

  it("closes without navigating when the response carries no string id", async () => {
    const onOpenChange = vi.fn();
    render(<NewIssueForm open onOpenChange={onOpenChange} />);
    fireEvent.change(await screen.findByLabelText("Title"), { target: { value: "New thing" } });
    fireEvent.click(screen.getByRole("button", { name: "Create issue" }));
    const callbacks = createMutate.mock.calls[0][1];
    await act(async () => { callbacks.onSuccess({}); });
    expect(navigateMock).not.toHaveBeenCalled();
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });

  it("keeps the form open and shows the pending message on 401", async () => {
    const onOpenChange = vi.fn();
    render(<NewIssueForm open onOpenChange={onOpenChange} />);
    fireEvent.change(await screen.findByLabelText("Title"), { target: { value: "New thing" } });
    fireEvent.click(screen.getByRole("button", { name: "Create issue" }));
    const callbacks = createMutate.mock.calls[0][1];
    await act(async () => { callbacks.onError(new ApiError(401, "sign in required")); });
    expect(await screen.findByText(/change waiting|Sign in with GitHub/i)).toBeInTheDocument();
    expect(onOpenChange).not.toHaveBeenCalled();
  });

  it("keeps the form open and shows a tracker-error alert on 500", async () => {
    const onOpenChange = vi.fn();
    render(<NewIssueForm open onOpenChange={onOpenChange} />);
    fireEvent.change(await screen.findByLabelText("Title"), { target: { value: "New thing" } });
    fireEvent.click(screen.getByRole("button", { name: "Create issue" }));
    const callbacks = createMutate.mock.calls[0][1];
    await act(async () => { callbacks.onError(new ApiError(500, "server boom")); });
    expect(await screen.findByRole("alert")).toHaveTextContent("The tracker returned an error. Try again.");
    expect(onOpenChange).not.toHaveBeenCalled();
  });

  it("keeps the form open and shows a network-error alert on a non-ApiError failure", async () => {
    const onOpenChange = vi.fn();
    render(<NewIssueForm open onOpenChange={onOpenChange} />);
    fireEvent.change(await screen.findByLabelText("Title"), { target: { value: "New thing" } });
    fireEvent.click(screen.getByRole("button", { name: "Create issue" }));
    const callbacks = createMutate.mock.calls[0][1];
    await act(async () => { callbacks.onError(new Error("Failed to fetch")); });
    expect(await screen.findByRole("alert")).toHaveTextContent("The tracker could not be reached. Try again.");
    expect(onOpenChange).not.toHaveBeenCalled();
  });

  it("renders type and priority options with labels", async () => {
    await openForm();
    const type = screen.getByLabelText("Type") as HTMLSelectElement;
    expect([...type.options].map((o) => o.text)).toContain("Bug");
    expect([...type.options].map((o) => o.text)).toContain("Gate");
    const priority = screen.getByLabelText("Priority") as HTMLSelectElement;
    expect([...priority.options].map((o) => o.text)).toContain("P1 · high");
    expect(priority.options[0].text).toMatch(/optional/i);
  });

  it("does not render when closed", () => {
    renderForm(false);
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    expect(screen.queryByLabelText("Title")).not.toBeInTheDocument();
  });
});
