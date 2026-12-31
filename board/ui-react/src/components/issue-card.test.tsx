import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { IssueCard } from "./IssueCard";
import type { Issue } from "../model/types";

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
});
