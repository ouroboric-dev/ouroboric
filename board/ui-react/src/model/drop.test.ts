import { describe, expect, it } from "vitest";
import { dropAction, isDroppableColumn } from "./model";
import type { Issue } from "./types";

function issue(overrides: Partial<Issue> = {}): Issue {
  return { id: "ou-1", title: "First issue", status: "open", ...overrides };
}

describe("dropAction", () => {
  it("maps droppable status columns to update actions with their dropStatus", () => {
    expect(dropAction("backlog", issue())).toEqual({ kind: "update", body: { status: "deferred" } });
    expect(dropAction("pinned", issue())).toEqual({ kind: "update", body: { status: "pinned" } });
    expect(dropAction("in_progress", issue())).toEqual({ kind: "update", body: { status: "in_progress" } });
    expect(dropAction("review", issue())).toEqual({ kind: "update", body: { status: "review" } });
  });
  it("maps ready to an update writing open", () => {
    expect(dropAction("ready", issue({ status: "in_progress" }))).toEqual({ kind: "update", body: { status: "open" } });
  });
  it("maps done to a close action", () => {
    expect(dropAction("done", issue())).toEqual({ kind: "close", body: {} });
  });
  it("returns null for blocked and unknown-status columns", () => {
    expect(dropAction("blocked", issue())).toBeNull();
    expect(dropAction("status:triaged", issue())).toBeNull();
    expect(dropAction("unknown", issue())).toBeNull();
    expect(dropAction("no-such-column", issue())).toBeNull();
  });
  it("returns null when dropping onto the current column", () => {
    expect(dropAction("ready", issue({ status: "open" }))).toBeNull();
    expect(dropAction("ready", issue({ status: "ready" }))).toBeNull();
    expect(dropAction("backlog", issue({ status: "deferred" }))).toBeNull();
    expect(dropAction("pinned", issue({ status: "pinned" }))).toBeNull();
    expect(dropAction("in_progress", issue({ status: "in_progress" }))).toBeNull();
    expect(dropAction("in_progress", issue({ status: "hooked" }))).toBeNull();
    expect(dropAction("review", issue({ status: "review" }))).toBeNull();
    expect(dropAction("done", issue({ status: "closed" }))).toBeNull();
  });
  it("returns null for a missing issue", () => {
    expect(dropAction("review", null)).toBeNull();
    expect(dropAction("review", undefined)).toBeNull();
  });
});

describe("isDroppableColumn", () => {
  it("is true only for droppable columns", () => {
    expect(["backlog", "pinned", "ready", "in_progress", "review", "done"].map(isDroppableColumn)).toEqual([true, true, true, true, true, true]);
    expect(["blocked", "unknown", "status:triaged", "nope"].map(isDroppableColumn)).toEqual([false, false, false, false]);
  });
});
