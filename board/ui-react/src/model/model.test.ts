import { describe, expect, it } from "vitest";
import {
  COLUMNS,
  ancestorChain,
  blockingDeps,
  childrenOf,
  columnOf,
  descendantsOf,
  displayStatus,
  drawerFields,
  dropAction,
  effectiveStatus,
  epicDescendantProgress,
  epicProgress,
  epicTree,
  filterIssues,
  isBlocked,
  isOrphan,
  issueDependencies,
  mergeEmptyRails,
  priorityLabel,
  typeLabel,
} from "./model";
import type { Issue } from "./types";

function issue(overrides: Partial<Issue> = {}): Issue {
  return { id: "ou-1", title: "First issue", status: "open", ...overrides };
}
function byIdOf(issues: Issue[]): Map<string, Issue> {
  return new Map(issues.map((i) => [i.id, i]));
}

describe("COLUMNS", () => {
  it("are in board order with drop actions", () => {
    expect(COLUMNS.map((c) => c.id)).toEqual([
      "backlog", "pinned", "ready", "blocked", "in_progress", "review", "unknown", "done",
    ]);
    const byId = new Map(COLUMNS.map((c) => [c.id, c]));
    expect(byId.get("backlog")!.dropStatus).toBe("deferred");
    expect(byId.get("pinned")!.dropStatus).toBe("pinned");
    expect(byId.get("ready")!.dropStatus).toBe("open");
    expect(byId.get("in_progress")!.dropStatus).toBe("in_progress");
    expect(byId.get("review")!.dropStatus).toBe("review");
    expect(byId.get("blocked")!.droppable).toBe(false);
    expect("dropStatus" in byId.get("done")!).toBe(false);
    expect(byId.get("done")!.droppable).toBe(true);
    for (const id of ["backlog", "pinned", "ready", "in_progress", "review"]) {
      expect(byId.get(id)!.droppable).toBe(true);
    }
  });
});

describe("columnOf / isBlocked / blockingDeps", () => {
  it("maps each known status to its column", () => {
    const cases: Array<[string, string]> = [
      ["deferred", "backlog"], ["pinned", "pinned"], ["ready", "ready"], ["open", "ready"],
      ["in_progress", "in_progress"], ["hooked", "in_progress"], ["review", "review"],
      ["blocked", "blocked"], ["closed", "done"],
    ];
    for (const [status, expected] of cases) expect(columnOf(issue({ status }), new Map())).toBe(expected);
  });
  it("open issue with open blocker lands in blocked", () => {
    const blocker = issue({ id: "ou-2", status: "open" });
    const blockedIssue = issue({ id: "ou-1", status: "open", dependencies: [{ issue_id: "ou-1", depends_on_id: "ou-2", type: "blocks" }] });
    const byId = byIdOf([blocker, blockedIssue]);
    expect(blockingDeps(blockedIssue, byId)).toEqual(["ou-2"]);
    expect(isBlocked(blockedIssue, byId)).toBe(true);
    expect(columnOf(blockedIssue, byId)).toBe("blocked");
    expect(columnOf(blocker, byId)).toBe("ready");
  });
  it("blocking types block; parent-child never does", () => {
    for (const type of ["blocks", "conditional-blocks", "waits-for"]) {
      const target = issue({ id: "ou-2", status: "open" });
      const child = issue({ id: "ou-1", dependencies: [{ issue_id: "ou-1", depends_on_id: "ou-2", type }] });
      expect(blockingDeps(child, byIdOf([target, child]))).toEqual(["ou-2"]);
    }
    const parent = issue({ id: "ou-2", status: "open" });
    const child = issue({ id: "ou-1", dependencies: [{ issue_id: "ou-1", depends_on_id: "ou-2", type: "parent-child" }] });
    expect(blockingDeps(child, byIdOf([parent, child]))).toEqual([]);
    expect(isBlocked(child, byIdOf([parent, child]))).toBe(false);
    expect(columnOf(child, byIdOf([parent, child]))).toBe("ready");
  });
  it("closed blocker never blocks; absent blocker counts as not closed", () => {
    const target = issue({ id: "ou-2", status: "closed" });
    const child = issue({ id: "ou-1", dependencies: [{ issue_id: "ou-1", depends_on_id: "ou-2", type: "blocks" }] });
    expect(blockingDeps(child, byIdOf([target, child]))).toEqual([]);
    expect(columnOf(child, byIdOf([target, child]))).toBe("ready");
    const missing = issue({ id: "ou-1", dependencies: [{ issue_id: "ou-1", depends_on_id: "ou-missing", type: "blocks" }] });
    expect(blockingDeps(missing, new Map())).toEqual(["ou-missing"]);
    expect(isBlocked(missing, new Map())).toBe(true);
    expect(columnOf(missing, new Map())).toBe("blocked");
  });
  it("no dependencies field: blocked only by status; closed with blockers is Done; deferred/pinned never Blocked; unknown status", () => {
    expect(isBlocked(issue({ status: "open" }), new Map())).toBe(false);
    expect(isBlocked(issue({ status: "blocked" }), new Map())).toBe(true);
    expect(blockingDeps(issue({ status: "open" }), new Map())).toEqual([]);
    const target = issue({ id: "ou-2", status: "open" });
    const closed = issue({ id: "ou-1", status: "closed", dependencies: [{ issue_id: "ou-1", depends_on_id: "ou-2", type: "blocks" }] });
    expect(columnOf(closed, byIdOf([target, closed]))).toBe("done");
    for (const status of ["deferred", "pinned"]) {
      const i = issue({ id: "ou-1", status, dependencies: [{ issue_id: "ou-1", depends_on_id: "ou-2", type: "blocks" }] });
      expect(columnOf(i, byIdOf([target, i]))).not.toBe("blocked");
    }
    expect(columnOf(issue({ status: "triaged" }), new Map())).toBe("status:triaged");
    expect(isBlocked(issue({ status: "triaged" }), new Map())).toBe(false);
    expect(columnOf(null, new Map())).toBe("status:undefined");
    expect(isBlocked(null, new Map())).toBe(false);
  });
});

describe("epics", () => {
  it("descendantsOf walks two levels and survives cycles", () => {
    const issues = [issue({ id: "epic" }), issue({ id: "child-1", parent: "epic" }), issue({ id: "child-2", parent: "epic" }), issue({ id: "grandchild", parent: "child-1" }), issue({ id: "unrelated", parent: "other" })];
    expect([...descendantsOf("epic", issues)].sort()).toEqual(["child-1", "child-2", "grandchild"]);
    const cyclic = [issue({ id: "a", parent: "c" }), issue({ id: "b", parent: "a" }), issue({ id: "c", parent: "b" })];
    expect([...descendantsOf("a", cyclic)].sort()).toEqual(["b", "c"]);
    expect([...descendantsOf("missing", issues)]).toEqual([]);
  });
  it("epicProgress counts direct children only; descendant progress counts grandchildren", () => {
    const issues = [issue({ id: "epic" }), issue({ id: "child-1", parent: "epic", status: "closed" }), issue({ id: "child-2", parent: "epic", status: "open" }), issue({ id: "grandchild", parent: "child-1", status: "closed" }), issue({ id: "great-grandchild", parent: "grandchild", status: "open" }), issue({ id: "other", parent: "elsewhere", status: "closed" })];
    expect(epicProgress("epic", issues)).toEqual({ closed: 1, total: 2 });
    expect(epicProgress("missing", issues)).toEqual({ closed: 0, total: 0 });
    expect(epicDescendantProgress("epic", issues)).toEqual({ closed: 2, total: 4 });
    expect(epicDescendantProgress("missing", issues)).toEqual({ closed: 0, total: 0 });
  });
  it("childrenOf sorts priority then id, missing priority last", () => {
    const issues = [issue({ id: "epic" }), issue({ id: "child-p2", parent: "epic", priority: 2 }), issue({ id: "child-no-priority", parent: "epic" }), issue({ id: "child-p0", parent: "epic", priority: 0 }), issue({ id: "child-p2-b", parent: "epic", priority: 2 }), issue({ id: "child-p2-a", parent: "epic", priority: 2 }), issue({ id: "grandchild", parent: "child-p0", priority: 0 }), issue({ id: "unrelated", parent: "other", priority: 0 })];
    expect(childrenOf("epic", issues).map((i) => i.id)).toEqual(["child-p0", "child-p2", "child-p2-a", "child-p2-b", "child-no-priority"]);
    expect(childrenOf("missing", issues)).toEqual([]);
  });
  it("epicTree nests and terminates on cycles; missing root has no children", () => {
    const issues = [issue({ id: "epic" }), issue({ id: "child-1", parent: "epic" }), issue({ id: "grandchild", parent: "child-1" }), issue({ id: "child-2", parent: "epic" })];
    const tree = epicTree("epic", issues);
    expect(tree.issue?.id).toBe("epic");
    expect(tree.children.map((c) => c.issue!.id)).toEqual(["child-1", "child-2"]);
    expect(tree.children[0].children.map((c) => c.issue!.id)).toEqual(["grandchild"]);
    expect(tree.children[0].children[0].children).toEqual([]);
    const cyclic = [issue({ id: "a", parent: "c" }), issue({ id: "b", parent: "a" }), issue({ id: "c", parent: "b" })];
    const ct = epicTree("a", cyclic);
    expect(ct.children.map((c) => c.issue!.id)).toEqual(["b"]);
    expect(ct.children[0].children.map((c) => c.issue!.id)).toEqual(["c"]);
    expect(ct.children[0].children[0].children).toEqual([]);
    expect(epicTree("missing", issues)).toEqual({ issue: undefined, children: [] });
  });
  it("ancestorChain walks to root, stops at missing parent or cycle; accepts record byId", () => {
    const issues = [issue({ id: "epic", issue_type: "epic" }), issue({ id: "child", parent: "epic" }), issue({ id: "grandchild", parent: "child" }), issue({ id: "orphan-child", parent: "missing" }), issue({ id: "parentless" })];
    const byId = byIdOf(issues);
    expect(ancestorChain(byId.get("grandchild")!, byId).map((i) => i.id)).toEqual(["child", "epic"]);
    expect(ancestorChain(byId.get("orphan-child")!, byId)).toEqual([]);
    expect(ancestorChain(byId.get("parentless")!, byId)).toEqual([]);
    const cyclic = [issue({ id: "a", parent: "c" }), issue({ id: "b", parent: "a" }), issue({ id: "c", parent: "b" })];
    const cb = byIdOf(cyclic);
    expect(ancestorChain(cb.get("a")!, cb).map((i) => i.id)).toEqual(["c", "b"]);
    const record: Record<string, Issue> = Object.fromEntries(issues.map((i) => [i.id, i]));
    expect(ancestorChain(record["grandchild"], record).map((i) => i.id)).toEqual(["child", "epic"]);
  });
  it("isOrphan only for non-epics with no epic ancestor", () => {
    const issues = [issue({ id: "epic", issue_type: "epic" }), issue({ id: "child", parent: "epic" }), issue({ id: "plain-parent" }), issue({ id: "under-plain", parent: "plain-parent" }), issue({ id: "parentless" }), issue({ id: "missing-parent", parent: "missing" })];
    const byId = byIdOf(issues);
    expect(isOrphan(byId.get("child")!, byId)).toBe(false);
    expect(isOrphan(byId.get("epic")!, byId)).toBe(false);
    expect(isOrphan(byId.get("under-plain")!, byId)).toBe(true);
    expect(isOrphan(byId.get("parentless")!, byId)).toBe(true);
    expect(isOrphan(byId.get("missing-parent")!, byId)).toBe(true);
  });
});

describe("issueDependencies", () => {
  it("separates blockers from dependents, excludes parent-child dependents, includes closed blockers", () => {
    const target = issue({ id: "ou-1", title: "Target task", dependencies: [
      { issue_id: "ou-1", depends_on_id: "ou-blocker", type: "blocks" },
      { issue_id: "ou-1", depends_on_id: "ou-closed", type: "waits-for" },
      { issue_id: "ou-1", depends_on_id: "ou-parent", type: "parent-child" },
      { issue_id: "ou-1", depends_on_id: "ou-related", type: "related" },
    ]});
    const issues = [target, issue({ id: "ou-blocker", title: "Open blocker" }), issue({ id: "ou-closed", title: "Closed blocker", status: "closed" }), issue({ id: "ou-parent", title: "Parent" }), issue({ id: "ou-related", title: "Related" }),
      issue({ id: "ou-2", title: "Dependent task", status: "in_progress", dependencies: [{ issue_id: "ou-2", depends_on_id: "ou-1", type: "blocks" }] }),
      issue({ id: "ou-3", title: "Child task", dependencies: [{ issue_id: "ou-3", depends_on_id: "ou-1", type: "parent-child" }] })];
    const { blockers, dependents } = issueDependencies(target, issues);
    expect(blockers).toEqual([{ id: "ou-blocker", title: "Open blocker", kind: "blocks" }, { id: "ou-closed", title: "Closed blocker", kind: "waits-for" }]);
    expect(dependents).toEqual([{ id: "ou-2", title: "Dependent task", kind: "blocks", status: "in_progress" }]);
  });
  it("accepts the show shape (id / dependency_type)", () => {
    const target = issue({ id: "ou-1", dependencies: [{ id: "ou-b", dependency_type: "blocks" }] });
    const { blockers } = issueDependencies(target, [target, issue({ id: "ou-b", title: "B" })]);
    expect(blockers).toEqual([{ id: "ou-b", title: "B", kind: "blocks" }]);
  });
});

const fixture = () => [
  issue({ id: "a", title: "Fix login bug", issue_type: "bug", priority: 1, assignee: "founder", labels: ["ui", "hot"], description: "Session expires early", notes: "Repro: refresh token" }),
  issue({ id: "b", title: "Fix logout", status: "ready", issue_type: "bug", priority: 2, assignee: "founder", labels: ["ui"] }),
  issue({ id: "c", title: "Add export", status: "in_progress", issue_type: "task", priority: 1, assignee: "other", labels: ["ui", "hot"], parent: "epic" }),
  issue({ id: "d", title: "Epic child work", issue_type: "task", priority: 3, assignee: "founder", labels: [], parent: "epic" }),
  issue({ id: "e", title: "Nested work", status: "closed", issue_type: "task", priority: 3, labels: ["ui"], parent: "c" }),
  issue({ id: "epic", title: "Epic itself", issue_type: "epic", priority: 1, labels: [] }),
];

describe("filterIssues", () => {
  it("no filters matches everything", () => {
    expect(filterIssues(fixture(), {})).toHaveLength(6);
    expect(filterIssues(fixture(), undefined)).toHaveLength(6);
  });
  it("q matches title/id/assignee/labels/description/notes/parent case-insensitively, not issue_type", () => {
    expect(filterIssues(fixture(), { q: "FIX" }).map((i) => i.id)).toEqual(["a", "b"]);
    expect(filterIssues(fixture(), { q: "EPIC" }).map((i) => i.id).sort()).toEqual(["c", "d", "epic"]);
    expect(filterIssues(fixture(), { q: "founder" }).map((i) => i.id)).toEqual(["a", "b", "d"]);
    expect(filterIssues(fixture(), { q: "hot" }).map((i) => i.id)).toEqual(["a", "c"]);
    expect(filterIssues(fixture(), { q: "task" }).map((i) => i.id)).toEqual([]);
    expect(filterIssues(fixture(), { q: "session expires" }).map((i) => i.id)).toEqual(["a"]);
    expect(filterIssues(fixture(), { q: "refresh token" }).map((i) => i.id)).toEqual(["a"]);
  });
  it("status/type/priority/assignee/labels compose; Ready covers open+ready", () => {
    expect(filterIssues(fixture(), { status: "Ready" }).map((i) => i.id)).toEqual(["a", "b", "d", "epic"]);
    expect(filterIssues(fixture(), { status: "In progress" }).map((i) => i.id)).toEqual(["c"]);
    expect(filterIssues(fixture(), { type: "bug" }).map((i) => i.id)).toEqual(["a", "b"]);
    expect(filterIssues(fixture(), { priority: 1 }).map((i) => i.id)).toEqual(["a", "c", "epic"]);
    expect(filterIssues(fixture(), { assignee: "founder" }).map((i) => i.id)).toEqual(["a", "b", "d"]);
    expect(filterIssues(fixture(), { labels: ["ui", "hot"] }).map((i) => i.id)).toEqual(["a", "c"]);
  });
  it("epic keeps epic and descendants; composes with q", () => {
    expect(filterIssues(fixture(), { epic: "epic" }).map((i) => i.id).sort()).toEqual(["c", "d", "e", "epic"]);
    expect(filterIssues(fixture(), { q: "work", epic: "epic" }).map((i) => i.id)).toEqual(["d", "e"]);
  });
});

describe("labels / status helpers", () => {
  it("displayStatus speaks one vocabulary", () => {
    expect(displayStatus("open")).toBe("Ready"); expect(displayStatus("ready")).toBe("Ready");
    expect(displayStatus("in_progress")).toBe("In progress"); expect(displayStatus("hooked")).toBe("In progress");
    expect(displayStatus("review")).toBe("In review"); expect(displayStatus("closed")).toBe("Done");
    expect(displayStatus("blocked")).toBe("Blocked"); expect(displayStatus("deferred")).toBe("Backlog");
    expect(displayStatus("pinned")).toBe("Pinned"); expect(displayStatus("triaged")).toBe("triaged");
    expect(displayStatus(undefined)).toBe(""); expect(displayStatus("")).toBe("");
  });
  it("typeLabel capitalises known types, passes others, undefined for absent", () => {
    expect(typeLabel("epic")).toBe("Epic"); expect(typeLabel("task")).toBe("Task");
    expect(typeLabel("story")).toBe("Story"); expect(typeLabel("weird-kind")).toBe("weird-kind");
    expect(typeLabel(undefined)).toBeUndefined(); expect(typeLabel("")).toBeUndefined();
  });
  it("priorityLabel spells priorities out", () => {
    expect(priorityLabel(0)).toBe("P0 · urgent"); expect(priorityLabel(2)).toBe("P2 · medium");
    expect(priorityLabel(4)).toBe("P4 · lowest"); expect(priorityLabel(9)).toBe("P9");
    expect(priorityLabel(undefined)).toBe(""); expect(priorityLabel("1")).toBe("P1 · high");
  });
  it("effectiveStatus derives blocked", () => {
    const blocker = issue({ id: "blocker" });
    const blocked = issue({ id: "waiting", dependencies: [{ issue_id: "waiting", depends_on_id: "blocker", type: "blocks" }] });
    const byId = byIdOf([blocker, blocked]);
    expect(effectiveStatus(blocked, byId)).toBe("blocked");
    expect(effectiveStatus(issue({ status: "blocked" }), byId)).toBe("blocked");
    expect(effectiveStatus(blocker, byId)).toBe("open");
    expect(effectiveStatus(issue({ status: "closed" }), byId)).toBe("closed");
  });
  it("filterIssues status matches effectiveStatus: Blocked offered, Ready excludes blocked", () => {
    const blocker = issue({ id: "blocker" });
    const blocked = issue({ id: "waiting", dependencies: [{ issue_id: "waiting", depends_on_id: "blocker", type: "blocks" }] });
    const ready = issue({ id: "ready-one" });
    const list = [blocker, blocked, ready];
    expect(filterIssues(list, { status: "Blocked" }, byIdOf(list)).map((i) => i.id)).toEqual(["waiting"]);
    expect(filterIssues(list, { status: "Ready" }, byIdOf(list)).map((i) => i.id)).toEqual(["blocker", "ready-one"]);
    // Without an explicit byId the map is derived from the list itself.
    expect(filterIssues(list, { status: "Blocked" }).map((i) => i.id)).toEqual(["waiting"]);
    expect(filterIssues(list, { status: "Ready" }).map((i) => i.id)).toEqual(["blocker", "ready-one"]);
  });
  it("drawerFields drops the Closed placeholder, keeps real reasons only", () => {
    expect(drawerFields({ close_reason: "Closed" })).toEqual({});
    expect(drawerFields({ close_reason: "Done and verified" })).toEqual({ closeReason: "Done and verified" });
    expect(drawerFields({})).toEqual({});
    expect(drawerFields({ close_reason: "" })).toEqual({});
    expect(drawerFields(null)).toEqual({});
    expect(drawerFields(undefined)).toEqual({});
  });
  it("mergeEmptyRails merges 2+ empty side rails into one Other", () => {
    const groups = new Map<string, Issue[]>([["backlog", []], ["pinned", []], ["ready", [{ id: "r" } as Issue]], ["blocked", []], ["in_progress", [{ id: "w" } as Issue]], ["review", []], ["unknown", []], ["done", [{ id: "d" } as Issue]]]);
    expect([...mergeEmptyRails(groups).keys()]).toEqual(["other", "ready", "blocked", "in_progress", "review", "done"]);
  });
  it("mergeEmptyRails keeps a single empty rail and non-empty rails", () => {
    const groups = new Map<string, Issue[]>([["backlog", [{ id: "b" } as Issue]], ["pinned", []], ["ready", [{ id: "r" } as Issue]], ["blocked", []], ["in_progress", []], ["review", []], ["unknown", [{ id: "u" } as Issue]], ["done", []]]);
    expect([...mergeEmptyRails(groups).keys()]).toEqual(["backlog", "pinned", "ready", "blocked", "in_progress", "review", "unknown", "done"]);
  });
});

describe("dropAction (status mapping helpers)", () => {
  it("maps droppable status columns and ready→open, done→close", () => {
    expect(dropAction("backlog", issue())).toEqual({ kind: "update", body: { status: "deferred" } });
    expect(dropAction("pinned", issue())).toEqual({ kind: "update", body: { status: "pinned" } });
    expect(dropAction("in_progress", issue())).toEqual({ kind: "update", body: { status: "in_progress" } });
    expect(dropAction("review", issue())).toEqual({ kind: "update", body: { status: "review" } });
    expect(dropAction("ready", issue({ status: "in_progress" }))).toEqual({ kind: "update", body: { status: "open" } });
    expect(dropAction("done", issue())).toEqual({ kind: "close", body: {} });
  });
  it("returns null for non-droppable, unknown, current column, and missing issue", () => {
    expect(dropAction("blocked", issue())).toBeNull();
    expect(dropAction("status:triaged", issue())).toBeNull();
    expect(dropAction("unknown", issue())).toBeNull();
    expect(dropAction("no-such-column", issue())).toBeNull();
    expect(dropAction("ready", issue({ status: "open" }))).toBeNull();
    expect(dropAction("ready", issue({ status: "ready" }))).toBeNull();
    expect(dropAction("backlog", issue({ status: "deferred" }))).toBeNull();
    expect(dropAction("in_progress", issue({ status: "hooked" }))).toBeNull();
    expect(dropAction("done", issue({ status: "closed" }))).toBeNull();
    expect(dropAction("review", null)).toBeNull();
    expect(dropAction("review", undefined)).toBeNull();
  });
});
