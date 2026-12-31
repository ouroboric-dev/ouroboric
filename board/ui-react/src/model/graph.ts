// Graph helpers ported from `board/ui/js/model.mjs`: scope, layering,
// live-only filtering, spotlight neighbourhood and deterministic layout.
// No DOM, no fetch. Semantics match the vanilla build except where the
// React plan's P1 fix (fit, in `computeGraphFit`) or the Task 6 spec
// (scoped pitch always 270) says otherwise.

import { descendantsOf } from "./model";
import type { Dependency, Issue } from "./types";

const BLOCKING_TYPES = new Set(["blocks", "conditional-blocks", "waits-for"]);
const LAYERING_TYPES = new Set([...BLOCKING_TYPES, "parent-child"]);

function present(value: unknown): value is string | number {
  return value !== undefined && value !== null && value !== "";
}

function isEpic(issue: Issue | null | undefined): boolean {
  return (issue?.issue_type ?? issue?.type) === "epic";
}

interface DepRecord { dependsOnId: string; type: string | undefined }

function depRecords(issue: Issue | null | undefined): DepRecord[] {
  if (!issue || !Array.isArray(issue.dependencies)) return [];
  const records: DepRecord[] = [];
  for (const dep of issue.dependencies as Dependency[]) {
    if (!dep || typeof dep !== "object") continue;
    const dependsOnId = dep.depends_on_id ?? dep.id;
    if (dependsOnId === undefined || dependsOnId === null || dependsOnId === "") continue;
    records.push({ dependsOnId: String(dependsOnId), type: dep.type ?? dep.dependency_type });
  }
  return records;
}

export interface DependencyEdge { from: string; to: string; type: string | undefined }

function dependencyEdges(issue: Issue | null | undefined): DependencyEdge[] {
  if (!issue || !Array.isArray(issue.dependencies)) return [];
  const edges: DependencyEdge[] = [];
  const seen = new Set<string>();
  for (const dep of issue.dependencies as Dependency[]) {
    if (!dep || typeof dep !== "object") continue;
    const type = dep.type ?? dep.dependency_type;
    const prerequisite = dep.depends_on_id ?? dep.id;
    const dependent = issue.id ?? dep.issue_id;
    if (prerequisite === undefined || prerequisite === null || prerequisite === "") continue;
    if (dependent === undefined || dependent === null || dependent === "") continue;
    const key = `${String(prerequisite)}\0${String(dependent)}\0${String(type)}`;
    if (seen.has(key)) continue;
    seen.add(key);
    edges.push({ from: String(prerequisite), to: String(dependent), type });
  }
  return edges;
}

export function graphDisplayTitle(title: string | undefined | null): string {
  return String(title ?? "").replace(/\([^)]*\)/g, "");
}

export function graphNodeSize(
  issue: Partial<Issue> | null | undefined,
  outside = false,
): { width: number; height: number } {
  const lines = Math.max(1, Math.ceil(graphDisplayTitle(issue?.title).length / 16));
  return { width: 170, height: 100 + 18 * lines + (outside ? 24 : 0) };
}

export function graphChildren(parentId: string, issues: readonly Issue[] | null | undefined): Issue[] {
  return (issues ?? []).filter((issue) => Boolean(issue) && depRecords(issue).some((dep) => dep.dependsOnId === parentId && dep.type === "parent-child"));
}

export function liveOnlyBeads(issues: readonly Issue[] | null | undefined, alwaysVisible: Iterable<string> = new Set<string>()): Issue[] {
  const list = (issues ?? []).filter((i): i is Issue => Boolean(i));
  const always = alwaysVisible instanceof Set ? alwaysVisible : new Set(alwaysVisible);
  const live = list.filter((issue) => issue.status !== "closed" || always.has(issue.id) || isEpic(issue));
  const liveIds = new Set(live.map((issue) => issue.id));
  const linkedByNonParentChild = (issue: Issue, other: Issue) =>
    depRecords(other).some((dep) => dep.type !== "parent-child" && dep.dependsOnId === issue.id && liveIds.has(other.id));
  return live.filter((issue) => {
    if (always.has(issue.id) || isEpic(issue)) return true;
    if (depRecords(issue).some((dep) => dep.type !== "parent-child" && liveIds.has(dep.dependsOnId))) return true;
    if (depRecords(issue).some((dep) => dep.type === "parent-child" && liveIds.has(dep.dependsOnId))) return true;
    if (live.some((other) => other.id !== issue.id && linkedByNonParentChild(issue, other))) return true;
    return false;
  });
}

export interface GraphNeighborhood {
  all: Set<string>;
  up: number;
  down: number;
  edgeIds: Set<string>;
}

export function graphNeighborhood(
  issues: readonly Issue[] | null | undefined,
  visibleIds: Iterable<string>,
  focusId: string,
): GraphNeighborhood {
  const list = (issues ?? []).filter((i): i is Issue => Boolean(i));
  const visible = visibleIds instanceof Set ? visibleIds : new Set(visibleIds);
  const byId = new Map(list.map((issue) => [issue.id, issue]));
  const focus = byId.get(focusId);
  const all = new Set<string>();
  const edgeIds = new Set<string>();
  const upSet = new Set<string>();
  const downSet = new Set<string>();
  if (!focus || !visible.has(focusId)) return { all, up: 0, down: 0, edgeIds };
  const chainTypes = new Set([...BLOCKING_TYPES, "parent-child"]);
  const eligible = (issue: Issue | undefined): boolean => Boolean(issue) && visible.has(issue!.id);
  all.add(focusId);
  const upstreamQueue: string[] = [focusId];
  const upstreamSeen = new Set<string>([focusId]);
  for (let head = 0; head < upstreamQueue.length; head += 1) {
    const current = byId.get(upstreamQueue[head]);
    for (const dep of depRecords(current)) {
      if (!chainTypes.has(dep.type ?? "")) continue;
      const target = byId.get(dep.dependsOnId);
      if (!eligible(target) || upstreamSeen.has(dep.dependsOnId)) continue;
      upstreamSeen.add(dep.dependsOnId);
      upSet.add(dep.dependsOnId);
      all.add(dep.dependsOnId);
      edgeIds.add(`${current!.id}->${dep.dependsOnId}:${dep.type}`);
      upstreamQueue.push(dep.dependsOnId);
    }
  }
  const downstreamQueue: string[] = [focusId];
  const downstreamSeen = new Set<string>([focusId]);
  for (let head = 0; head < downstreamQueue.length; head += 1) {
    const currentId = downstreamQueue[head];
    for (const issue of list) {
      if (!eligible(issue) || downstreamSeen.has(issue.id)) continue;
      for (const dep of depRecords(issue)) {
        if (!chainTypes.has(dep.type ?? "") || dep.dependsOnId !== currentId) continue;
        downstreamSeen.add(issue.id);
        downSet.add(issue.id);
        all.add(issue.id);
        edgeIds.add(`${issue.id}->${dep.dependsOnId}:${dep.type}`);
        downstreamQueue.push(issue.id);
        break;
      }
    }
  }
  return { all, up: upSet.size, down: downSet.size, edgeIds };
}

export interface GraphScopeResult {
  nodes: Issue[];
  edges: DependencyEdge[];
  insideIds: Set<string>;
  outsideIds: Set<string>;
}

export function graphScope(issues: readonly Issue[] | null | undefined, epicId?: string | null): GraphScopeResult {
  const list = (issues ?? []).filter((i): i is Issue => Boolean(i));
  if (!present(epicId)) {
    return {
      nodes: [...list],
      edges: list.flatMap(dependencyEdges),
      insideIds: new Set(list.map((issue) => issue.id)),
      outsideIds: new Set<string>(),
    };
  }
  const subtree = new Set<string>([String(epicId), ...descendantsOf(String(epicId), list)]);
  const byId = new Map(list.map((issue) => [issue.id, issue]));
  const visible = new Set<string>(subtree);
  for (const issue of list) {
    if (visible.has(issue.id)) continue;
    if (dependencyEdges(issue).some((edge) => subtree.has(edge.from) || subtree.has(edge.to))) visible.add(issue.id);
  }
  for (const id of [...subtree]) {
    for (const edge of dependencyEdges(byId.get(id))) {
      if (byId.has(edge.from) && !subtree.has(edge.from)) visible.add(edge.from);
      if (byId.has(edge.to) && !subtree.has(edge.to)) visible.add(edge.to);
    }
  }
  const nodes = list.filter((issue) => visible.has(issue.id));
  const edges = nodes.flatMap(dependencyEdges).filter((edge) => visible.has(edge.from) && visible.has(edge.to));
  return { nodes, edges, insideIds: new Set(subtree), outsideIds: new Set([...visible].filter((id) => !subtree.has(id))) };
}

export function graphLayers(
  nodes: readonly (string | { id?: string })[] | null | undefined,
  edges: readonly DependencyEdge[] | null | undefined,
): Map<string, number> {
  const ids: string[] = [];
  const seen = new Set<string>();
  for (const node of nodes ?? []) {
    const id = typeof node === "string" ? node : node?.id;
    if (id === undefined || id === null || seen.has(id)) continue;
    seen.add(id);
    ids.push(id);
  }
  const indegree = new Map(ids.map((id) => [id, 0]));
  const dependents = new Map(ids.map((id) => [id, [] as string[]]));
  for (const edge of edges ?? []) {
    if (!edge || !seen.has(edge.from) || !seen.has(edge.to)) continue;
    if (edge.type !== undefined && edge.type !== null && !LAYERING_TYPES.has(edge.type)) continue;
    indegree.set(edge.to, indegree.get(edge.to)! + 1);
    dependents.get(edge.from)!.push(edge.to);
  }
  const layers = new Map(ids.map((id) => [id, 0]));
  const queue = ids.filter((id) => indegree.get(id) === 0);
  for (let head = 0; head < queue.length; head += 1) {
    const current = queue[head];
    for (const next of dependents.get(current)!) {
      if (layers.get(next)! < layers.get(current)! + 1) layers.set(next, layers.get(current)! + 1);
      indegree.set(next, indegree.get(next)! - 1);
      if (indegree.get(next) === 0) queue.push(next);
    }
  }
  return layers;
}

export type EdgeKind = "blocking" | "related" | "other";

export function edgeKind(type: string | undefined | null): EdgeKind {
  if (type && BLOCKING_TYPES.has(type)) return "blocking";
  if (type === "related" || type === "relates-to") return "related";
  return "other";
}

function byPriorityThenId(a: Issue, b: Issue): number {
  const priority = (Number(a.priority ?? 2) - Number(b.priority ?? 2));
  if (priority !== 0) return priority;
  const aId = String(a.id);
  const bId = String(b.id);
  return aId < bId ? -1 : aId > bId ? 1 : 0;
}

function dedupeEdges(edges: readonly DependencyEdge[]): DependencyEdge[] {
  const seen = new Set<string>();
  const result: DependencyEdge[] = [];
  for (const edge of edges ?? []) {
    if (!edge) continue;
    const key = `${edge.from}\0${edge.to}\0${String(edge.type)}`;
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(edge);
  }
  return result;
}

export interface GraphNode {
  issue: Issue;
  id: string;
  x: number;
  y: number;
  width: number;
  height: number;
  outside: boolean;
  layer?: number;
}

export interface GraphEdge {
  from: string;
  to: string;
  type: string | undefined;
  kind: EdgeKind;
  x1: number;
  y1: number;
  x2: number;
  y2: number;
}

export interface GraphLayout {
  nodes: GraphNode[];
  edges: GraphEdge[];
  considered: number;
  hidden: number;
}

export const SCOPED_PITCH = 360;
export const UNSCOPED_PITCH = 340;

export function graphLayout(
  issues: readonly Issue[] | null | undefined,
  options: { epicId?: string | null; liveOnly?: boolean } = {},
): GraphLayout {
  const nonArchived = (issues ?? []).filter((issue) => Boolean(issue) && !(Array.isArray(issue.labels) && issue.labels.includes("archived")));
  if (present(options.epicId) && nonArchived.some((issue) => issue.id === options.epicId)) {
    const scope = graphScope(nonArchived, String(options.epicId));
    const considered = scope.nodes.length;
    const visible = options.liveOnly ? liveOnlyBeads(scope.nodes, new Set([String(options.epicId)])) : scope.nodes;
    const visibleIds = new Set(visible.map((issue) => issue.id));
    const layers = graphLayers(visible, scope.edges.filter((edge) => visibleIds.has(edge.from) && visibleIds.has(edge.to)));
    const byLayer = new Map<number, Issue[]>();
    for (const issue of visible) {
      const layer = layers.get(issue.id) ?? 0;
      const group = byLayer.get(layer);
      if (group) group.push(issue); else byLayer.set(layer, [issue]);
    }
    const nodes: GraphNode[] = [];
    const byId = new Map<string, GraphNode>();
    for (const layer of [...byLayer.keys()].sort((a, b) => a - b)) {
      let y = 0;
      for (const issue of [...byLayer.get(layer)!].sort(byPriorityThenId)) {
        const outside = scope.outsideIds.has(issue.id);
        const size = graphNodeSize(issue, outside);
        const node: GraphNode = { issue, id: issue.id, layer, x: layer * SCOPED_PITCH, y, width: size.width, height: size.height, outside };
        byId.set(issue.id, node);
        nodes.push(node);
        y += size.height + 12;
      }
    }
    const edges: GraphEdge[] = [];
    for (const edge of dedupeEdges(scope.edges)) {
      if (!visibleIds.has(edge.from) || !visibleIds.has(edge.to)) continue;
      const from = byId.get(edge.from)!;
      const to = byId.get(edge.to)!;
      edges.push({
        from: edge.from, to: edge.to, type: edge.type, kind: edgeKind(edge.type),
        x1: from.x + from.width, y1: from.y + from.height / 2,
        x2: to.x, y2: to.y + to.height / 2,
      });
    }
    return { nodes, edges, considered, hidden: considered - visible.length };
  }
  const considered = nonArchived.length;
  const visible = options.liveOnly ? liveOnlyBeads(nonArchived) : nonArchived;
  const placed = new Set<string>();
  const nodes: GraphNode[] = [];
  const byId = new Map<string, GraphNode>();
  const place = (issue: Issue, x: number, y: number, outside = false): GraphNode => {
    const size = graphNodeSize(issue, outside);
    const node: GraphNode = { issue, id: issue.id, x, y, width: size.width, height: size.height, outside };
    byId.set(issue.id, node);
    nodes.push(node);
    placed.add(issue.id);
    return node;
  };
  const epics = visible.filter(isEpic).sort(byPriorityThenId);
  epics.forEach((epic, column) => {
    const x = column * UNSCOPED_PITCH;
    const epicNode = place(epic, x, 0);
    let y = epicNode.y + epicNode.height + 20;
    for (const child of graphChildren(epic.id, visible)) {
      if (placed.has(child.id)) continue;
      const childNode = place(child, x, y);
      y = childNode.y + childNode.height + 20;
    }
  });
  const loose = visible.filter((issue) => !isEpic(issue) && !placed.has(issue.id));
  const rows = Math.max(6, Math.ceil(Math.sqrt(loose.length * 2)));
  const columnY = new Map<number, number>();
  loose.forEach((issue, index) => {
    const column = Math.floor(index / rows);
    const x = (epics.length + column) * UNSCOPED_PITCH;
    const y = columnY.get(column) ?? 0;
    const node = place(issue, x, y);
    columnY.set(column, node.y + node.height + 20);
  });
  const visibleIds = new Set(visible.map((issue) => issue.id));
  const edges: GraphEdge[] = [];
  for (const edge of dedupeEdges(visible.flatMap(dependencyEdges))) {
    if (!visibleIds.has(edge.from) || !visibleIds.has(edge.to)) continue;
    const from = byId.get(edge.from)!;
    const to = byId.get(edge.to)!;
    edges.push({
      from: edge.from, to: edge.to, type: edge.type, kind: edgeKind(edge.type),
      x1: to.x + to.width / 2, y1: to.y + to.height,
      x2: from.x + from.width / 2, y2: from.y,
    });
  }
  return { nodes, edges, considered, hidden: considered - visible.length };
}

export interface GraphView { x: number; y: number; k: number }

/** P1 fix: fit zoom is min(w/bboxW, h/bboxH) with padding — never
 * floored (or otherwise clamped) above the fit that would fit. */
export function computeGraphFit(
  nodes: readonly { x: number; y: number; width: number; height: number }[],
  width: number,
  height: number,
  padding = 24,
): GraphView | null {
  if (!(width > 0 && height > 0) || !nodes?.length) return null;
  let minX = Infinity; let minY = Infinity; let maxX = -Infinity; let maxY = -Infinity;
  for (const node of nodes) {
    minX = Math.min(minX, node.x);
    minY = Math.min(minY, node.y);
    maxX = Math.max(maxX, node.x + node.width);
    maxY = Math.max(maxY, node.y + node.height);
  }
  const bboxW = maxX - minX;
  const bboxH = maxY - minY;
  if (!(bboxW > 0 && bboxH > 0)) return null;
  const k = Math.min((width - 2 * padding) / bboxW, (height - 2 * padding) / bboxH);
  if (!(k > 0)) return null;
  return { k, x: (width - bboxW * k) / 2 - minX * k, y: (height - bboxH * k) / 2 - minY * k };
}
