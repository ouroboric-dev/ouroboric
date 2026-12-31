import { describe, expect, it } from "vitest";
import {
  computeGraphFit,
  graphChildren,
  graphDisplayTitle,
  graphLayers,
  graphLayout,
  graphNeighborhood,
  graphNodeSize,
  graphScope,
  liveOnlyBeads,
} from "./graph";
import { needsYou } from "./model";
import type { Issue } from "./types";

function issue(overrides: Partial<Issue> = {}): Issue {
  return { id: "ou-1", title: "First issue", status: "open", ...overrides };
}

function fixture(): Issue[] {
  return [
    issue({ id: "epic", issue_type: "epic" }),
    issue({
      id: "child",
      parent: "epic",
      dependencies: [{ issue_id: "child", depends_on_id: "outside", type: "blocks" }],
    }),
    issue({
      id: "grandchild",
      parent: "child",
      dependencies: [{ issue_id: "grandchild", depends_on_id: "child", type: "blocks" }],
    }),
    issue({ id: "outside", status: "open" }),
    issue({ id: "unrelated", status: "open" }),
  ];
}

describe("graphScope", () => {
  it("unscoped returns all nodes and all edges", () => {
    const { nodes, edges } = graphScope(fixture());
    expect(nodes.map((n) => n.id)).toEqual(["epic", "child", "grandchild", "outside", "unrelated"]);
    expect(edges.map((e) => [e.from, e.to, e.type]).sort()).toEqual([
      ["child", "grandchild", "blocks"],
      ["outside", "child", "blocks"],
    ]);
  });

  it("unscoped handles issues without a dependencies field", () => {
    const { nodes, edges } = graphScope([issue({ id: "a" }), issue({ id: "b" })]);
    expect(nodes.length).toBe(2);
    expect(edges).toEqual([]);
  });

  it("epic-scoped includes descendants and one outside neighbour only", () => {
    const { nodes, edges } = graphScope(fixture(), "epic");
    expect(nodes.map((n) => n.id).sort()).toEqual(["child", "epic", "grandchild", "outside"]);
    expect(edges.map((e) => [e.from, e.to, e.type]).sort()).toEqual([
      ["child", "grandchild", "blocks"],
      ["outside", "child", "blocks"],
    ]);
  });

  it("epic-scoped includes an outside issue that depends on the subtree", () => {
    const issues = fixture();
    issues.find((i) => i.id === "outside")!.dependencies = [
      { issue_id: "outside", depends_on_id: "child", type: "blocks" },
    ];
    const { nodes, edges } = graphScope(issues, "epic");
    expect(nodes.some((n) => n.id === "outside")).toBe(true);
    expect(edges.some((e) => e.from === "child" && e.to === "outside" && e.type === "blocks")).toBe(true);
    expect(nodes.some((n) => n.id === "unrelated")).toBe(false);
  });

  it("epic-scoped drops edges to issues outside the visible set", () => {
    const issues = fixture();
    issues.find((i) => i.id === "child")!.dependencies!.push(
      { issue_id: "child", depends_on_id: "missing", type: "blocks" },
    );
    const { nodes, edges } = graphScope(issues, "epic");
    expect(nodes.some((n) => n.id === "missing")).toBe(false);
    expect(edges.some((e) => e.from === "missing" || e.to === "missing")).toBe(false);
  });
});

describe("graphLayers", () => {
  it("puts a prerequisite at layer 0 and its dependent at layer 1", () => {
    const layers = graphLayers(
      [issue({ id: "prereq" }), issue({ id: "dependent" })],
      [{ from: "prereq", to: "dependent", type: "blocks" }],
    );
    expect(layers.get("prereq")).toBe(0);
    expect(layers.get("dependent")).toBe(1);
  });

  it("follows the longest path and ignores non-blocking edges", () => {
    const layers = graphLayers(
      ["a", "b", "c", "d"],
      [
        { from: "a", to: "b", type: "blocks" },
        { from: "b", to: "c", type: "blocks" },
        { from: "a", to: "c", type: "related" },
        { from: "a", to: "d", type: "waits-for" },
      ],
    );
    expect(layers.get("a")).toBe(0);
    expect(layers.get("b")).toBe(1);
    expect(layers.get("c")).toBe(2);
    expect(layers.get("d")).toBe(1);
  });

  it("counts parent-child edges for layering", () => {
    const layers = graphLayers(["parent", "child"], [{ from: "parent", to: "child", type: "parent-child" }]);
    expect(layers.get("parent")).toBe(0);
    expect(layers.get("child")).toBe(1);
  });

  it("terminates on a two-node cycle, keeping integer layers", () => {
    const layers = graphLayers(
      ["a", "b"],
      [
        { from: "a", to: "b", type: "blocks" },
        { from: "b", to: "a", type: "blocks" },
      ],
    );
    expect(layers.size).toBe(2);
    expect(Number.isInteger(layers.get("a"))).toBe(true);
    expect(Number.isInteger(layers.get("b"))).toBe(true);
  });
});

describe("graphLayout", () => {
  it("scoped layers prerequisites left of dependents at 360px pitch and flags outside nodes", () => {
    const issues = [
      issue({ id: "epic", issue_type: "epic" }),
      issue({ id: "child", parent: "epic", dependencies: [{ depends_on_id: "epic", type: "parent-child" }, { depends_on_id: "outside", type: "blocks" }] }),
      issue({ id: "outside", status: "open" }),
    ];
    const layout = graphLayout(issues, { epicId: "epic" });
    const byId = new Map(layout.nodes.map((n) => [n.id, n]));
    expect(layout.considered).toBe(3);
    expect(layout.hidden).toBe(0);
    expect(byId.get("epic")!.outside).toBe(false);
    expect(byId.get("outside")!.outside).toBe(true);
    expect(byId.get("outside")!.x).toBe(0);
    expect(byId.get("child")!.x).toBe(360);
    expect(byId.get("epic")!.layer).toBe(0);
    expect(byId.get("child")!.layer).toBe(1);
    const edge = layout.edges.find((e) => e.from === "outside" && e.to === "child")!;
    expect(edge.kind).toBe("blocking");
    expect(edge.x1).toBe(byId.get("outside")!.x + byId.get("outside")!.width);
    expect(edge.x2).toBe(byId.get("child")!.x);
    expect(edge.y1).toBe(byId.get("outside")!.y + byId.get("outside")!.height / 2);
  });

  it("scoped with liveOnly hides closed and unlinked nodes", () => {
    const issues = [
      issue({ id: "epic", issue_type: "epic", status: "closed" }),
      issue({ id: "work", parent: "epic", status: "open", dependencies: [{ depends_on_id: "prereq", type: "blocks" }] }),
      issue({ id: "prereq", status: "open" }),
      issue({ id: "lonely", parent: "epic", status: "open" }),
    ];
    const layout = graphLayout(issues, { epicId: "epic", liveOnly: true });
    expect(layout.nodes.map((n) => n.id).sort()).toEqual(["epic", "prereq", "work"]);
    expect(layout.considered).toBe(4);
    expect(layout.hidden).toBe(1);
  });

  it("unscoped puts epics in 340px columns and wraps loose beads in a grid", () => {
    const issues = [
      issue({ id: "epic", issue_type: "epic" }),
      issue({ id: "child", dependencies: [{ depends_on_id: "epic", type: "parent-child" }] }),
      issue({ id: "loose1", status: "open" }),
      issue({ id: "loose2", status: "open" }),
    ];
    const first = graphLayout(issues);
    expect(graphLayout(issues)).toEqual(first);
    const byId = new Map(first.nodes.map((n) => [n.id, n]));
    expect(byId.get("epic")!.x).toBe(0);
    expect(byId.get("child")!.x).toBe(0);
    expect(byId.get("child")!.y).toBeGreaterThan(byId.get("epic")!.y + byId.get("epic")!.height);
    expect(byId.get("loose1")!.x).toBe(340);
    expect(byId.get("loose2")!.x).toBe(340);
    expect(byId.get("loose2")!.y).toBeGreaterThan(byId.get("loose1")!.y);
    const edge = first.edges.find((e) => e.from === "epic" && e.to === "child")!;
    expect(edge.kind).toBe("other");
    expect(edge.y1).toBe(byId.get("child")!.y + byId.get("child")!.height);
    expect(edge.y2).toBe(byId.get("epic")!.y);
  });

  it("falls back to unscoped when the scope id is not an epic", () => {
    expect(graphLayout([issue({ id: "a" }), issue({ id: "b" })], { epicId: "nope" }).nodes.length).toBe(2);
  });

  it("terminates on a parent-child cycle", () => {
    const issues = [
      issue({ id: "a", dependencies: [{ depends_on_id: "b", type: "parent-child" }] }),
      issue({ id: "b", dependencies: [{ depends_on_id: "a", type: "parent-child" }] }),
    ];
    expect(graphLayout(issues, { epicId: "a" }).nodes.length).toBe(2);
  });

  it("excludes archived issues from both layouts", () => {
    const issues = [
      issue({ id: "epic", issue_type: "epic" }),
      issue({ id: "arch", labels: ["archived"] }),
      issue({ id: "live", status: "open" }),
    ];
    expect(graphLayout(issues).nodes.map((n) => n.id).sort()).toEqual(["epic", "live"]);
  });
});

describe("graphDisplayTitle / graphNodeSize / graphChildren", () => {
  it("strips parentheticals", () => {
    expect(graphDisplayTitle("Fix the thing (see ou-1) now")).toBe("Fix the thing  now");
    expect(graphDisplayTitle("Plain title")).toBe("Plain title");
    expect(graphDisplayTitle(undefined)).toBe("");
  });

  it("reserves height per title line, the meta line and the outside chip", () => {
    expect(graphNodeSize({ title: "Short" }, false)).toEqual({ width: 170, height: 118 });
    expect(graphNodeSize({ title: "x".repeat(33) }, false).height).toBe(100 + 18 * 3);
    expect(graphNodeSize({ title: "Short" }, true).height).toBe(118 + 24);
  });

  it("returns parent-child children in input order", () => {
    const issues = [
      issue({ id: "c2", dependencies: [{ depends_on_id: "p", type: "parent-child" }] }),
      issue({ id: "other", dependencies: [{ depends_on_id: "p", type: "blocks" }] }),
      issue({ id: "c1", dependencies: [{ depends_on_id: "p", type: "parent-child" }] }),
    ];
    expect(graphChildren("p", issues).map((i) => i.id)).toEqual(["c2", "c1"]);
  });
});

describe("liveOnlyBeads", () => {
  it("drops closed and unlinked beads, keeps epics and linked work", () => {
    const issues = [
      issue({ id: "done", status: "closed" }),
      issue({ id: "lonely", status: "open" }),
      issue({ id: "epic", issue_type: "epic", status: "closed" }),
      issue({ id: "work", status: "open", dependencies: [{ depends_on_id: "prereq", type: "blocks" }] }),
      issue({ id: "prereq", status: "open" }),
      issue({ id: "kid", status: "open", dependencies: [{ depends_on_id: "epic", type: "parent-child" }] }),
    ];
    expect(liveOnlyBeads(issues).map((i) => i.id)).toEqual(["epic", "work", "prereq", "kid"]);
  });

  it("keeps an always-visible closed bead", () => {
    expect(liveOnlyBeads([issue({ id: "epic", issue_type: "epic", status: "closed" })], new Set(["epic"])).map((i) => i.id)).toEqual(["epic"]);
  });
});

describe("graphNeighborhood (spotlight)", () => {
  it("walks blocking and parent-child chains, including closed beads", () => {
    const issues = [
      issue({ id: "a", status: "open" }),
      issue({ id: "b", status: "open", dependencies: [{ depends_on_id: "a", type: "blocks" }] }),
      issue({ id: "c", status: "open", dependencies: [{ depends_on_id: "b", type: "parent-child" }] }),
      issue({ id: "d", status: "closed", dependencies: [{ depends_on_id: "b", type: "blocks" }] }),
      issue({ id: "e", status: "open", dependencies: [{ depends_on_id: "b", type: "blocks" }] }),
      issue({ id: "rel", status: "open", dependencies: [{ depends_on_id: "b", type: "related" }] }),
    ];
    const focus = graphNeighborhood(issues, new Set(issues.map((i) => i.id)), "b");
    expect([...focus.all].sort()).toEqual(["a", "b", "c", "d", "e"]);
    expect(focus.up).toBe(1);
    expect(focus.down).toBe(3);
    expect([...focus.edgeIds].sort()).toEqual(["b->a:blocks", "c->b:parent-child", "d->b:blocks", "e->b:blocks"]);
  });

  it("lights a closed epic and its parent-child chain", () => {
    const issues = [
      issue({ id: "epic", issue_type: "epic", status: "closed" }),
      issue({ id: "kid", status: "open", dependencies: [{ depends_on_id: "epic", type: "parent-child" }] }),
      issue({ id: "grand", status: "closed", dependencies: [{ depends_on_id: "kid", type: "parent-child" }] }),
    ];
    const focus = graphNeighborhood(issues, new Set(issues.map((i) => i.id)), "epic");
    expect([...focus.all].sort()).toEqual(["epic", "grand", "kid"]);
    expect(focus.up).toBe(0);
    expect(focus.down).toBe(2);
  });

  it("returns an empty neighbourhood for a focus outside the visible set", () => {
    const issues = [issue({ id: "a" }), issue({ id: "b" })];
    expect(graphNeighborhood(issues, new Set(["a"]), "b")).toEqual({ all: new Set(), up: 0, down: 0, edgeIds: new Set() });
  });
});

describe("computeGraphFit (P1: no zoom floor above the fit)", () => {
  const nodes = [{ x: 0, y: 0, width: 170, height: 118 }, { x: 270, y: 0, width: 170, height: 118 }];

  it("fits by min(w/bboxW, h/bboxH) with padding", () => {
    const fit = computeGraphFit(nodes, 488, 166, 24)!;
    expect(fit.k).toBeCloseTo(Math.min((488 - 48) / 440, (166 - 48) / 118));
    expect(fit.x).toBeCloseTo((488 - 440 * fit.k) / 2);
    expect(fit.y).toBeCloseTo((166 - 118 * fit.k) / 2);
  });

  it("never floors a small canvas above the fit", () => {
    // A 390px phone canvas with a wide layout: the fit zoom is well
    // below 0.25; the old vanilla floor would have clipped it.
    const wide = [...nodes, { x: 1500, y: 0, width: 170, height: 118 }];
    const fit = computeGraphFit(wide, 390, 300, 24)!;
    expect(fit.k).toBeCloseTo((390 - 48) / 1670);
    expect(fit.k).toBeLessThan(0.25);
  });

  it("centres vertically at the narrow 390x420 canvas height", () => {
    const fit = computeGraphFit(nodes, 390, 420, 24)!;
    expect(fit.y).toBeCloseTo((420 - 118 * fit.k) / 2);
    expect(fit.x).toBeCloseTo((390 - 440 * fit.k) / 2);
  });

  it("returns null for an empty layout or a degenerate canvas", () => {
    expect(computeGraphFit([], 800, 600)).toBeNull();
    expect(computeGraphFit(nodes, 0, 600)).toBeNull();
    expect(computeGraphFit(nodes, 800, 0)).toBeNull();
  });
});

describe("needsYou (Needs You selection)", () => {
  it("gates first (human await, unblocked), then flagged, excluding closed/deferred/blocked", () => {
    const byId = new Map<string, Issue>();
    const issues = [
      issue({ id: "gate-1", issue_type: "gate", await_type: "human", status: "open" }),
      issue({ id: "gate-blocked", issue_type: "gate", await_type: "human", status: "blocked" }),
      issue({ id: "gate-agent", issue_type: "gate", await_type: "agent", status: "open" }),
      issue({ id: "flag-1", status: "open", labels: ["needs-human"] }),
      issue({ id: "flag-deferred", status: "deferred", labels: ["human"] }),
      issue({ id: "flag-closed", status: "closed", labels: ["human"] }),
      issue({ id: "gate-flagged", issue_type: "gate", await_type: "human", status: "open", labels: ["human"] }),
    ];
    for (const i of issues) byId.set(i.id, i);
    const { gates, flagged } = needsYou(issues, byId);
    expect(gates.map((i) => i.id)).toEqual(["gate-1", "gate-flagged"]);
    expect(flagged.map((i) => i.id)).toEqual(["flag-1"]);
  });

  it("excludes a gate blocked by an open blocker via isBlocked", () => {
    const issues = [
      issue({ id: "blocker", status: "open" }),
      issue({ id: "gate-1", issue_type: "gate", await_type: "human", status: "open", dependencies: [{ depends_on_id: "blocker", type: "blocks" }] }),
    ];
    const byId = new Map(issues.map((i) => [i.id, i]));
    expect(needsYou(issues, byId).gates).toEqual([]);
  });
});
