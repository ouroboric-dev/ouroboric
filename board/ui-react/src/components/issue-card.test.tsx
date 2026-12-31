import { fireEvent, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { IssueCard } from "./IssueCard";
import type { Issue } from "../model/types";

let sensorOnKeyDown: ((event: KeyboardEvent) => void) | undefined;
vi.mock("@dnd-kit/core", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@dnd-kit/core")>();
  return {
    ...actual,
    useDraggable: () => ({
      attributes: { tabIndex: 0 }, listeners: sensorOnKeyDown ? { onKeyDown: sensorOnKeyDown } : {},
      setNodeRef: vi.fn(), transform: null, isDragging: false,
    }),
  };
});
beforeEach(() => { sensorOnKeyDown = undefined; });

it("does not shrink below its content height in a max-height column", () => {
  const { container } = render(<IssueCard issue={epic} byId={new Map()} allIssues={all} onOpen={vi.fn()} />);
  expect(container.querySelector("article")?.className).toContain("shrink-0");
});

it("announces itself as a button", () => {
  const { container } = render(<IssueCard issue={epic} byId={new Map()} allIssues={all} onOpen={vi.fn()} />);
  expect(container.querySelector("article")?.getAttribute("role")).toBe("button");
});

it("uses the text-floor focus ring, not accent", () => {
  const { container } = render(<IssueCard issue={epic} byId={new Map()} allIssues={all} onOpen={vi.fn()} />);
  expect(container.querySelector("article")?.className).toContain("focus-visible:ring-text");
  expect(container.querySelector("article")?.className).not.toContain("ring-accent");
});

const epic: Issue = { id: "ou-1", title: "Big epic", status: "open", issue_type: "epic", priority: 1, parent: null };
const all: Issue[] = [
  epic,
  { id: "ou-2", title: "Child done", status: "closed", parent: "ou-1" },
  { id: "ou-3", title: "Grandchild open", status: "open", parent: "ou-2" },
];

describe("IssueCard", () => {
  it("shows title, mono id, parent, status dot + display status, priority and type", () => {
    render(<IssueCard issue={{ ...epic, parent: "ou-0" }} byId={new Map()} allIssues={[]} onOpen={vi.fn()} />);
    expect(screen.getByText("Big epic")).toBeInTheDocument();
    expect(screen.getByText("ou-1")).toHaveClass("font-mono");
    expect(screen.getByText("Parent: ou-0")).toBeInTheDocument();
    expect(screen.getByText("Ready")).toBeInTheDocument();
    expect(screen.getByText("P1 · high")).toBeInTheDocument();
    expect(screen.getByText("Epic")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /Open Big epic/ }).querySelector("[aria-hidden='true']")).not.toBeNull();
  });
  it("shows descendant progress for epics", () => {
    render(<IssueCard issue={epic} byId={new Map()} allIssues={all} onOpen={vi.fn()} />);
    expect(screen.getByText("1/2 closed")).toBeInTheDocument();
  });
  it("opens on Enter and Space", () => {
    const onOpen = vi.fn();
    render(<IssueCard issue={epic} byId={new Map()} allIssues={all} onOpen={onOpen} />);
    const card = screen.getByRole("button", { name: /Open Big epic/ });
    fireEvent.keyDown(card, { key: "Enter" });
    fireEvent.keyDown(card, { key: " " });
    expect(onOpen).toHaveBeenCalledTimes(2);
    expect(onOpen).toHaveBeenCalledWith("ou-1");
  });
  it("chains keydown to the sensor and does not open when the sensor consumed the event", () => {
    const onOpen = vi.fn();
    const sensor = vi.fn((event: KeyboardEvent) => { event.preventDefault(); });
    sensorOnKeyDown = sensor;
    render(<IssueCard issue={epic} byId={new Map()} allIssues={all} onOpen={onOpen} />);
    const card = screen.getByRole("button", { name: /Open Big epic/ });
    fireEvent.keyDown(card, { key: "Enter" });
    expect(sensor).toHaveBeenCalledTimes(1);
    expect(onOpen).not.toHaveBeenCalled();
  });
  it("opens when the sensor does not consume Enter", () => {
    const onOpen = vi.fn();
    sensorOnKeyDown = vi.fn();
    render(<IssueCard issue={epic} byId={new Map()} allIssues={all} onOpen={onOpen} />);
    fireEvent.keyDown(screen.getByRole("button", { name: /Open Big epic/ }), { key: "Enter" });
    expect(onOpen).toHaveBeenCalledWith("ou-1");
  });
});
