// Pure model for the board UI: columns, Blocked derivation, epic
// filter/progress and client-side filtering. No DOM, no fetch.
// Consumes raw `bd list --json` arrays; only `id`, `title` and
// `status` are guaranteed, so every other field is read defensively.
// Ported from `board/ui/js/model.mjs` and the label/status helpers in
// `board/ui/js/page.js`, with the same semantics.

import type { ById, Dependency, Issue } from "./types";

export interface Column {
  id: string;
  name: string;
  droppable: boolean;
  dropStatus?: string;
}

export const COLUMNS: readonly Column[] = Object.freeze([
  Object.freeze({ id: "backlog", name: "Backlog", droppable: true, dropStatus: "deferred" }),
  Object.freeze({ id: "pinned", name: "Pinned", droppable: true, dropStatus: "pinned" }),
  Object.freeze({ id: "ready", name: "Ready", droppable: true, dropStatus: "open" }),
  Object.freeze({ id: "blocked", name: "Blocked", droppable: false }),
  Object.freeze({ id: "in_progress", name: "In progress", droppable: true, dropStatus: "in_progress" }),
  Object.freeze({ id: "review", name: "In review", droppable: true, dropStatus: "review" }),
  Object.freeze({ id: "unknown", name: "Unknown", droppable: false }),
  Object.freeze({ id: "done", name: "Done", droppable: true }),
]);

const BLOCKING_TYPES = new Set(["blocks", "conditional-blocks", "waits-for"]);

export const DISPLAY_STATUSES: Record<string, string> = Object.freeze({
  open: "Ready", ready: "Ready", in_progress: "In progress", hooked: "In progress",
  review: "In review", closed: "Done", blocked: "Blocked",
  deferred: "Backlog", pinned: "Pinned",
});

export function displayStatus(status: string | undefined | null): string {
  if (status === undefined || status === null || status === "") return "";
  return DISPLAY_STATUSES[status] ?? String(status);
}

function present(value: unknown): value is string | number {
  return value !== undefined && value !== null && value !== "";
}

function lookupById(byId: ById | undefined | null, id: string): Issue | undefined {
  if (!byId) return undefined;
  if (byId instanceof Map) return byId.get(id);
  if (typeof byId === "object") return (byId as Record<string, Issue>)[id];
  return undefined;
}

export function blockingDeps(issue: Issue | null | undefined, byId: ById | undefined | null): string[] {
  if (!issue || !Array.isArray(issue.dependencies)) return [];
  const result: string[] = [];
  for (const dep of issue.dependencies) {
    if (!dep || !dep.type || !BLOCKING_TYPES.has(dep.type)) continue;
    const targetId = dep.depends_on_id ?? dep.id;
    if (targetId === undefined || targetId === null) continue;
    const target = byId instanceof Map ? byId.get(String(targetId)) : lookupById(byId, String(targetId));
    // A target absent from byId counts as not closed.
    if (target && target.status === "closed") continue;
    result.push(String(targetId));
  }
  return result;
}

export function isBlocked(issue: Issue | null | undefined, byId: ById | undefined | null): boolean {
  if (!issue) return false;
  if (issue.status === "blocked") return true;
  if (issue.status === "open") return blockingDeps(issue, byId).length > 0;
  return false;
}

export function columnOf(issue: Issue | null | undefined, byId: ById | undefined | null): string {
  const status = issue ? issue.status : undefined;
  if (status === "deferred") return "backlog";
  if (status === "pinned") return "pinned";
  if (status === "ready" || (status === "open" && !isBlocked(issue, byId))) return "ready";
  if (status === "in_progress" || status === "hooked") return "in_progress";
  if (status === "review") return "review";
  if (status === "closed") return "done";
  if (isBlocked(issue, byId)) return "blocked";
  return `status:${status}`;
}

export function descendantsOf(epicId: string, issues: readonly Issue[] | null | undefined): Set<string> {
  const childrenByParent = new Map<string, string[]>();
  for (const issue of issues ?? []) {
    if (!issue || issue.parent === undefined || issue.parent === null) continue;
    const siblings = childrenByParent.get(String(issue.parent));
    if (siblings) siblings.push(issue.id);
    else childrenByParent.set(String(issue.parent), [issue.id]);
  }
  const result = new Set<string>();
  const visited = new Set<string>([epicId]);
  const queue = [...(childrenByParent.get(epicId) ?? [])];
  while (queue.length > 0) {
    const id = queue.shift()!;
    if (visited.has(id)) continue;
    visited.add(id);
    result.add(id);
    queue.push(...(childrenByParent.get(id) ?? []));
  }
  return result;
}

export function epicProgress(epicId: string, issues: readonly Issue[] | null | undefined): { closed: number; total: number } {
  let closed = 0;
  let total = 0;
  for (const issue of issues ?? []) {
    if (!issue || issue.parent !== epicId) continue;
    total += 1;
    if (issue.status === "closed") closed += 1;
  }
  return { closed, total };
}

export function epicDescendantProgress(epicId: string, issues: readonly Issue[] | null | undefined): { closed: number; total: number } {
  const list = (issues ?? []).filter((i): i is Issue => Boolean(i));
  const descendants = descendantsOf(epicId, list);
  let closed = 0;
  let total = 0;
  for (const issue of list) {
    if (!descendants.has(issue.id)) continue;
    total += 1;
    if (issue.status === "closed") closed += 1;
  }
  return { closed, total };
}

function byPriorityThenIdMissingLast(a: Issue, b: Issue): number {
  const aMissing = a.priority === undefined || a.priority === null;
  const bMissing = b.priority === undefined || b.priority === null;
  if (aMissing !== bMissing) return aMissing ? 1 : -1;
  if (!aMissing && !bMissing) {
    const priority = Number(a.priority) - Number(b.priority);
    if (priority !== 0) return priority;
  }
  const aId = String(a.id);
  const bId = String(b.id);
  return aId < bId ? -1 : aId > bId ? 1 : 0;
}

export function childrenOf(parentId: string, issues: readonly Issue[] | null | undefined): Issue[] {
  return (issues ?? []).filter((issue) => Boolean(issue) && issue.parent === parentId)
    .sort(byPriorityThenIdMissingLast);
}

export interface EpicTreeNode {
  issue: Issue | undefined;
  children: EpicTreeNode[];
}

export function epicTree(epicId: string, issues: readonly Issue[] | null | undefined): EpicTreeNode {
  const list = (issues ?? []).filter((i): i is Issue => Boolean(i));
  const root = list.find((issue) => issue.id === epicId);
  const visited = new Set<string>([epicId]);
  const build = (id: string): EpicTreeNode[] => {
    const children: EpicTreeNode[] = [];
    for (const child of childrenOf(id, list)) {
      if (visited.has(child.id)) continue;
      visited.add(child.id);
      children.push({ issue: child, children: build(child.id) });
    }
    return children;
  };
  return { issue: root, children: root ? build(epicId) : [] };
}

export function ancestorChain(issue: Issue | null | undefined, byId: ById | undefined | null): Issue[] {
  const chain: Issue[] = [];
  if (!issue) return chain;
  const visited = new Set<string>([issue.id]);
  let current: Issue | undefined = issue;
  while (current && current.parent !== undefined && current.parent !== null) {
    if (visited.has(String(current.parent))) break;
    const parent = lookupById(byId, String(current.parent));
    if (!parent) break;
    visited.add(parent.id);
    chain.push(parent);
    current = parent;
  }
  return chain;
}

function isEpic(issue: Issue | null | undefined): boolean {
  return (issue?.issue_type ?? issue?.type) === "epic";
}

export function isOrphan(issue: Issue | null | undefined, byId: ById | undefined | null): boolean {
  if (!issue || isEpic(issue)) return false;
  return !ancestorChain(issue, byId).some(isEpic);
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

export interface DependencyEntry {
  id: string;
  title?: string;
  kind: string | undefined;
  status?: string;
}

export function issueDependencies(
  issue: Issue | null | undefined,
  issues: readonly Issue[] | null | undefined,
): { blockers: DependencyEntry[]; dependents: DependencyEntry[] } {
  const list = (issues ?? []).filter((i): i is Issue => Boolean(i));
  const byId = new Map(list.map((item) => [item.id, item]));
  const byIdAndKind = (a: DependencyEntry, b: DependencyEntry): number => {
    if (a.id !== b.id) return a.id < b.id ? -1 : 1;
    return String(a.kind) < String(b.kind) ? -1 : String(a.kind) > String(b.kind) ? 1 : 0;
  };
  const blockers: DependencyEntry[] = [];
  const blockerSeen = new Set<string>();
  for (const dep of depRecords(issue)) {
    if (!dep.type || !BLOCKING_TYPES.has(dep.type)) continue;
    const key = `${dep.dependsOnId}\0${String(dep.type)}`;
    if (blockerSeen.has(key)) continue;
    blockerSeen.add(key);
    blockers.push({ id: dep.dependsOnId, title: byId.get(dep.dependsOnId)?.title, kind: dep.type });
  }
  blockers.sort(byIdAndKind);
  const dependents: DependencyEntry[] = [];
  const dependentSeen = new Set<string>();
  for (const other of list) {
    if (!issue || other.id === issue.id) continue;
    for (const dep of depRecords(other)) {
      if (dep.dependsOnId !== issue.id || dep.type === "parent-child") continue;
      const key = `${other.id}\0${String(dep.type)}`;
      if (dependentSeen.has(key)) continue;
      dependentSeen.add(key);
      dependents.push({ id: other.id, title: other.title, kind: dep.type, status: other.status });
    }
  }
  dependents.sort(byIdAndKind);
  return { blockers, dependents };
}

export function needsYou(issues: readonly Issue[] | null | undefined, byId: ById | undefined | null): { gates: Issue[]; flagged: Issue[] } {
  const gates: Issue[] = [];
  const flagged: Issue[] = [];
  const gateIds = new Set<string>();
  for (const issue of issues ?? []) {
    if (!issue) continue;
    if ((issue.issue_type ?? issue.type) === "gate" && issue.await_type === "human"
      && issue.status !== "closed" && !isBlocked(issue, byId)) {
      gates.push(issue);
      gateIds.add(issue.id);
    }
    const labels = Array.isArray(issue.labels) ? issue.labels : [];
    if (gateIds.has(issue.id)) continue;
    if ((labels.includes("needs-human") || labels.includes("human"))
      && issue.status !== "closed" && issue.status !== "deferred") {
      flagged.push(issue);
    }
  }
  return { gates, flagged };
}

export interface FilterOptions {
  q?: string;
  status?: string;
  type?: string;
  priority?: number | string;
  assignee?: string;
  labels?: string[];
  epic?: string;
}

export function filterIssues(issues: readonly Issue[] | null | undefined, filters: FilterOptions | undefined | null, byId?: ById): Issue[] {
  const list = issues ?? [];
  const f = filters ?? {};
  // Status matching uses effectiveStatus so a blocked issue shows
  // under "Blocked" and never under "Ready"; without an explicit map,
  // derive one from the list itself.
  const idMap: ById = byId ?? new Map(list.map((issue) => [issue.id, issue]));
  const descendants = present(f.epic) ? descendantsOf(String(f.epic), list) : null;
  return list.filter((issue) => {
    if (present(f.q)) {
      const needle = String(f.q).toLowerCase();
      const haystacks: unknown[] = [
        issue.title, issue.id, issue.assignee ?? issue.owner, issue.description, issue.notes, issue.parent,
        ...(Array.isArray(issue.labels) ? issue.labels : []),
      ];
      if (!haystacks.some((value) => typeof value === "string" && value.toLowerCase().includes(needle))) return false;
    }
    if (present(f.status) && displayStatus(effectiveStatus(issue, idMap)) !== f.status) return false;
    if (present(f.type) && (issue.issue_type ?? issue.type) !== f.type) return false;
    if (present(f.priority) && (!present(issue.priority) || String(issue.priority) !== String(f.priority))) return false;
    if (present(f.assignee) && (issue.assignee ?? issue.owner) !== f.assignee) return false;
    if (Array.isArray(f.labels) && f.labels.length > 0) {
      const labels = Array.isArray(issue.labels) ? issue.labels : [];
      if (!f.labels.every((label) => labels.includes(label))) return false;
    }
    if (descendants && issue.id !== f.epic && !descendants.has(issue.id)) return false;
    return true;
  });
}

// --- Label / status helpers ported from page.js ---

const TYPE_LABELS: Record<string, string> = {
  task: "Task", bug: "Bug", feature: "Feature", epic: "Epic",
  chore: "Chore", decision: "Decision", spike: "Spike", gate: "Gate", story: "Story",
};

export function typeLabel(type: string | undefined | null): string | undefined {
  if (!present(type)) return undefined;
  return TYPE_LABELS[String(type)] ?? String(type);
}

const PRIORITY_LABELS: Record<number, string> = { 0: "urgent", 1: "high", 2: "medium", 3: "low", 4: "lowest" };

export function priorityLabel(priority: number | string | undefined | null): string {
  if (!present(priority)) return "";
  const word = PRIORITY_LABELS[Number(priority)];
  return word ? `P${priority} · ${word}` : `P${priority}`;
}

export function effectiveStatus(issue: Issue | null | undefined, byId: ById | undefined | null): string | undefined {
  if (isBlocked(issue, byId)) return "blocked";
  return issue?.status;
}

export function mergeEmptyRails(groups: Map<string, readonly Issue[]>): Map<string, readonly Issue[]> {
  const sideKeys = ["backlog", "pinned", "unknown", ...[...groups.keys()].filter((key) => key.startsWith("status:"))];
  const empty = sideKeys.filter((key) => groups.has(key) && groups.get(key)!.length === 0);
  if (empty.length < 2) return groups;
  const merged = new Map<string, readonly Issue[]>();
  for (const [key, issues] of groups) {
    if (key === empty[0]) merged.set("other", []);
    if (empty.includes(key)) continue;
    merged.set(key, issues);
  }
  return merged;
}

function currentColumnId(issue: Issue | null | undefined): string | undefined {
  switch (issue?.status) {
    case "deferred": return "backlog";
    case "pinned": return "pinned";
    case "open": case "ready": return "ready";
    case "in_progress": case "hooked": return "in_progress";
    case "review": return "review";
    case "closed": return "done";
    case "blocked": return "blocked";
    default: return issue?.status === undefined ? undefined : `status:${issue.status}`;
  }
}

export interface DropAction {
  kind: "update" | "close";
  body: { status?: string };
}

export function dropAction(columnId: string, issue: Issue | null | undefined): DropAction | null {
  if (!issue) return null;
  if (columnId === currentColumnId(issue)) return null;
  const column = COLUMNS.find((entry) => entry.id === columnId);
  if (!column?.droppable) return null;
  if (columnId === "done") return { kind: "close", body: {} };
  if (column.dropStatus) return { kind: "update", body: { status: column.dropStatus } };
  return null;
}

export function isDroppableColumn(columnId: string): boolean {
  return COLUMNS.find((column) => column.id === columnId)?.droppable === true;
}

export function statusTone(status: string | undefined | null): string {
  if (status === "closed") return "ok";
  if (status === "blocked") return "warn";
  if (status === "in_progress" || status === "hooked" || status === "review") return "accent";
  return "muted";
}

export interface DrawerStatusOption { value: string; label: string; displayOnly: boolean }

export const DRAWER_STATUSES: readonly { value: string; label: string }[] = Object.freeze([
  Object.freeze({ value: "open", label: "Ready" }),
  Object.freeze({ value: "in_progress", label: "In progress" }),
  Object.freeze({ value: "deferred", label: "Backlog" }),
  Object.freeze({ value: "pinned", label: "Pinned" }),
  Object.freeze({ value: "review", label: "In review" }),
]);

export function drawerStatusOptions(current: string | undefined | null): DrawerStatusOption[] {
  const options: DrawerStatusOption[] = DRAWER_STATUSES.map((entry) => ({ ...entry, displayOnly: false }));
  if (present(current) && String(current) !== "ready" && !DRAWER_STATUSES.some((entry) => entry.value === String(current))) {
    return [{ value: String(current), label: displayStatus(current), displayOnly: true }, ...options];
  }
  return options;
}

function labelsEqual(a: unknown, b: unknown): boolean {
  const left = Array.isArray(a) ? a : [];
  const right = Array.isArray(b) ? b : [];
  return left.length === right.length && left.every((label, i) => label === right[i]);
}
function normalizeAssignee(value: unknown): string {
  return value === undefined || value === null ? "" : String(value);
}

export function patchBody(
  changes: { status?: string; labels?: string[]; assignee?: string } | null | undefined,
  current: { status?: string; labels?: unknown; assignee?: unknown; owner?: unknown } | null | undefined,
): Record<string, unknown> {
  const body: Record<string, unknown> = {};
  if (!changes || typeof changes !== "object") return body;
  if (present(changes.status) && changes.status !== "closed") {
    const currentStatus = current === undefined || current === null ? undefined : (current.status ?? "open");
    const same = (a: string, b: string) => (a === "ready" ? "open" : a) === (b === "ready" ? "open" : b);
    if (currentStatus === undefined || !same(changes.status, currentStatus)) body.status = changes.status;
  }
  if (changes.labels !== undefined && (current === undefined || current === null || !labelsEqual(changes.labels, current.labels))) {
    body.labels = changes.labels;
  }
  if (changes.assignee !== undefined) {
    const currentAssignee = current === undefined || current === null ? undefined : normalizeAssignee(current.assignee ?? current.owner);
    if (currentAssignee === undefined || changes.assignee !== currentAssignee) body.assignee = changes.assignee;
  }
  return body;
}

const DEP_KIND_LABELS: Record<string, string> = {
  "parent-child": "Child of",
  blocks: "Blocked by",
  "conditional-blocks": "Conditionally blocked by",
  "waits-for": "Waits for",
  related: "Related to",
  "relates-to": "Related to",
  "discovered-from": "Discovered from",
};

export function depKindLabel(kind: string | undefined | null): string {
  if (!present(kind)) return "Depends on";
  return DEP_KIND_LABELS[String(kind)] ?? String(kind);
}

/** Not-found only on 404/422 (see vanilla `issueShowFailureMessage`);
 * every other failure names its cause so Retry makes sense. */
export function issueShowFailureMessage(failure: number | undefined | null, id: string): string {
  if (failure === 404 || failure === 422) return `Issue not found: ${id}`;
  if (failure === 401) return "Sign in with GitHub to see this issue. Try again after signing in.";
  if (failure !== undefined && failure !== null && failure >= 500) return `The tracker returned an error (${failure}). Try again.`;
  if (failure !== undefined && failure !== null) return `Could not load this issue (status ${failure}). Try again.`;
  return "The tracker could not be reached. Check your connection and try again.";
}

export function drawerFields(issue: Partial<Issue> | null | undefined): { closeReason?: string } {
  const reason = issue?.close_reason;
  if (!present(reason) || reason === "Closed") return {};
  return { closeReason: String(reason) };
}
