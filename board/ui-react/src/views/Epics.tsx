import { useEffect, useMemo, useRef } from "react";
import { Link, useNavigate } from "@tanstack/react-router";
import { useVirtualizer } from "@tanstack/react-virtual";
import { useIssues } from "../api/hooks";
import {
  displayStatus, effectiveStatus, epicDescendantProgress, epicTree,
  isOrphan, priorityLabel,
} from "../model/model";
import type { ById, Issue as IssueType } from "../model/types";
import type { EpicTreeNode } from "../model/model";
import { useUiStore } from "../store/ui";
import { Drawer } from "../components/Drawer";
import { Button } from "../components/ui/button";
import { LoadingSkeleton } from "../components/LoadingSkeleton";
import { fetchErrorMessage } from "./Board";

export const EPIC_GROUP_ORDER: readonly string[] = ["Backlog", "Pinned", "Ready", "Blocked", "In progress", "In review", "Done"];

export function groupEpicNodes(
  nodes: readonly EpicTreeNode[] | null | undefined,
  byId: ById | undefined | null,
): Array<[string, EpicTreeNode[]]> {
  const buckets = new Map<string, EpicTreeNode[]>();
  const unknownOrder: string[] = [];
  for (const node of nodes ?? []) {
    if (!node?.issue) continue;
    const key = displayStatus(effectiveStatus(node.issue, byId));
    if (!buckets.has(key)) {
      buckets.set(key, []);
      if (!EPIC_GROUP_ORDER.includes(key)) unknownOrder.push(key);
    }
    buckets.get(key)!.push(node);
  }
  return [...EPIC_GROUP_ORDER.filter((key) => buckets.has(key)), ...unknownOrder]
    .map((key) => [key, buckets.get(key)!] as [string, EpicTreeNode[]]);
}

/** Index order: open epics first, then closed, each group by id. */
export function sortIndexEpics(epics: readonly IssueType[]): IssueType[] {
  const rank = (epic: IssueType) => (epic.status === "closed" ? 1 : 0);
  return [...epics].sort((a, b) => rank(a) - rank(b) || String(a.id).localeCompare(String(b.id)));
}

const VIRTUAL_THRESHOLD = 30;

type FlatRow =
  | { type: "heading"; name: string; count: number; depth: number }
  | { type: "issue"; issue: IssueType; depth: number };

function flattenNodes(nodes: readonly EpicTreeNode[], byId: ById, depth: number, out: FlatRow[] = []): FlatRow[] {
  for (const [name, group] of groupEpicNodes(nodes, byId)) {
    out.push({ type: "heading", name, count: group.length, depth });
    for (const node of group) {
      if (!node.issue) continue;
      out.push({ type: "issue", issue: node.issue, depth: depth + 1 });
      if (node.children?.length) flattenNodes(node.children, byId, depth + 1, out);
    }
  }
  return out;
}

function present(value: unknown): boolean {
  return value !== undefined && value !== null && value !== "";
}

function ProgressBar({ closed, total, done = false }: { closed: number; total: number; done?: boolean }) {
  return (
    <div className="h-1.5 w-full overflow-hidden rounded-full bg-border" aria-hidden="true">
      <div className={`h-full ${done ? "bg-muted" : "bg-text"}`} style={{ width: `${total ? Math.round((closed / total) * 100) : 0}%` }} />
    </div>
  );
}

function EpicRow({ epic, issues, byId, onOpen }: { epic: IssueType; issues: IssueType[]; byId: ById; onOpen: (id: string) => void }) {
  const progress = epicDescendantProgress(epic.id, issues);
  const status = displayStatus(effectiveStatus(epic, byId));
  return (
    <button
      type="button"
      className="block w-full min-h-11 rounded-md border border-border bg-surface px-4 py-3 text-left"
      data-id={epic.id}
      aria-label={`Open epic ${epic.title ?? epic.id} — ${progress.closed} of ${progress.total} descendants closed`}
      onClick={() => onOpen(epic.id)}
    >
      <span className="block font-medium text-text">{epic.title ?? ""}</span>
      {status ? <span className="mt-1 block text-small text-text">{status}</span> : null}
      {present(epic.id) ? <span className="mt-1 block font-mono text-small text-text">{epic.id}</span> : null}
      <span className="mt-1 block text-small text-text">{progress.closed}/{progress.total} closed</span>
      <span className="mt-2 block"><ProgressBar closed={progress.closed} total={progress.total} done={effectiveStatus(epic, byId) === "closed"} /></span>
    </button>
  );
}

function TaskRow({ issue, byId, onOpen, depth = 0 }: { issue: IssueType; byId: ById; onOpen: (id: string) => void; depth?: number }) {
  const closed = issue.status === "closed";
  const parts = [String(issue.id), displayStatus(effectiveStatus(issue, byId)), priorityLabel(issue.priority)].filter(present);
  return (
    <button
      type="button"
      className="task-row flex min-h-11 w-full flex-col items-start gap-1 rounded-md border border-border bg-surface px-4 py-2 text-left min-[640px]:flex-row min-[640px]:items-baseline min-[640px]:justify-between min-[640px]:gap-4"
      data-id={issue.id}
      aria-label={`Open ${issue.title ?? issue.id} — ${displayStatus(effectiveStatus(issue, byId))}${present(issue.priority) ? `, ${priorityLabel(issue.priority)}` : ""}`}
      onClick={() => onOpen(issue.id)}
      style={{ marginLeft: depth * 16 }}
    >
      <span className={`task-row-title min-w-0 break-words ${closed ? "text-muted" : "text-text"}`}>{issue.title ?? ""}</span>
      {parts.length ? <span className="task-row-meta text-small text-text min-[640px]:shrink-0">{parts.join(" · ")}</span> : null}
    </button>
  );
}

function VirtualRowList({ rows, byId, onOpen }: { rows: FlatRow[]; byId: ById; onOpen: (id: string) => void }) {
  const parentRef = useRef<HTMLDivElement>(null);
  const virtualizer = useVirtualizer({ count: rows.length, getScrollElement: () => parentRef.current, estimateSize: () => 56, overscan: 5 });
  return (
    <div ref={parentRef} className="h-[600px] overflow-y-auto" data-virtual="true">
      <div style={{ height: virtualizer.getTotalSize(), position: "relative" }}>
        {virtualizer.getVirtualItems().map((virtualRow) => {
          const row = rows[virtualRow.index];
          return (
            <div key={virtualRow.index} style={{ position: "absolute", top: 0, left: 0, right: 0, transform: `translateY(${virtualRow.start}px)` }} className="pb-2">
              {row.type === "heading" ? (
                <h2 className="flex items-baseline gap-2 px-1 py-1 font-heading text-h3 leading-heading" style={{ paddingLeft: row.depth * 16 + 4 }}>
                  {row.name} <span className="text-small text-text">{row.count}</span>
                </h2>
              ) : (
                <TaskRow issue={row.issue} byId={byId} onOpen={onOpen} depth={row.depth} />
              )}
            </div>
          );
        })}
      </div>
    </div>
  );
}

function RowList({ rows, byId, onOpen }: { rows: FlatRow[]; byId: ById; onOpen: (id: string) => void }) {
  if (rows.length > VIRTUAL_THRESHOLD) return <VirtualRowList rows={rows} byId={byId} onOpen={onOpen} />;
  return (
    <div className="space-y-2">
      {rows.map((row, i) => row.type === "heading" ? (
        <h2 key={`h${i}`} className="flex items-baseline gap-2 px-1 pt-3 font-heading text-h3 leading-heading" style={{ paddingLeft: row.depth * 16 + 4 }}>
          {row.name} <span className="text-small text-text">{row.count}</span>
        </h2>
      ) : (
        <TaskRow key={`r${i}`} issue={row.issue} byId={byId} onOpen={onOpen} depth={row.depth} />
      ))}
    </div>
  );
}

function VirtualEpicList({ epics, issues, byId, onOpen }: { epics: IssueType[]; issues: IssueType[]; byId: ById; onOpen: (id: string) => void }) {
  const parentRef = useRef<HTMLDivElement>(null);
  const virtualizer = useVirtualizer({ count: epics.length, getScrollElement: () => parentRef.current, estimateSize: () => 128, overscan: 5 });
  return (
    <div ref={parentRef} className="h-[600px] overflow-y-auto" data-virtual="true">
      <div style={{ height: virtualizer.getTotalSize(), position: "relative" }}>
        {virtualizer.getVirtualItems().map((virtualRow) => (
          <div key={virtualRow.index} style={{ position: "absolute", top: 0, left: 0, right: 0, transform: `translateY(${virtualRow.start}px)` }} className="pb-2">
            <EpicRow epic={epics[virtualRow.index]} issues={issues} byId={byId} onOpen={onOpen} />
          </div>
        ))}
      </div>
    </div>
  );
}

/** Deep-link entry: `/epics/$id` seeds the store from the URL, so a
 * shared link or a refresh lands on the tree, not the index. */
export function EpicsTree({ id }: { id: string }) {
  const setEpicsId = useUiStore((s) => s.setEpicsId);
  useEffect(() => { setEpicsId(id); }, [id, setEpicsId]);
  return <Epics />;
}

export function Epics() {
  const query = useIssues();
  const navigate = useNavigate();
  const epicsId = useUiStore((s) => s.epicsId);
  const setEpicsId = useUiStore((s) => s.setEpicsId);
  const drawerId = useUiStore((s) => s.drawerId);
  const setDrawerId = useUiStore((s) => s.setDrawerId);

  // The store is the source of truth (tests and the drawer read it);
  // navigation keeps the URL shareable. Where the route is not
  // registered (unit-test routers) the store update still stands.
  const openEpic = (id: string) => {
    setEpicsId(id);
    try { void navigate({ to: "/epics/$id", params: { id } }); } catch { /* store updated */ }
  };


  const issues: IssueType[] = query.data ?? [];
  const byId = useMemo(() => new Map(issues.map((i) => [i.id, i])), [issues]);
  const root = epicsId ? byId.get(epicsId) : undefined;
  const inTree = Boolean(root && (root.issue_type ?? root.type) === "epic");

  const treeRows = useMemo(() => {
    if (!inTree || !root) return [];
    return flattenNodes(epicTree(root.id, issues).children, byId, 0);
  }, [inTree, root, issues, byId]);

  const orphans = useMemo(
    () => issues.filter((issue) => issue && isOrphan(issue, byId)),
    [issues, byId],
  );
  const indexEpics = useMemo(
    () => sortIndexEpics(issues.filter((issue) => issue && (issue.issue_type ?? issue.type) === "epic")),
    [issues],
  );

  return (
    <main className="mx-auto max-w-6xl px-4 py-6">
      {query.isPending ? <LoadingSkeleton /> : null}
      {query.isError && !query.data ? (
        <div role="alert" className="mt-4 rounded-md border border-crit bg-surface p-4">
          <p>{fetchErrorMessage(query.error, false)}</p>
          <Button type="button" variant="outline" className="mt-3" onClick={() => void query.refetch()}>Retry</Button>
        </div>
      ) : null}

      {!query.isPending && !inTree ? (
        <>
          <h1 className="font-heading text-h1 leading-heading">Epics</h1>
          {indexEpics.length === 0 ? (
            <h2 className="mt-6 font-heading text-h3 leading-heading">No epics yet</h2>
          ) : indexEpics.length > VIRTUAL_THRESHOLD ? (
            <div className="mt-4"><VirtualEpicList epics={indexEpics} issues={issues} byId={byId} onOpen={openEpic} /></div>
          ) : (
            <div className="mt-4 grid gap-2 sm:grid-cols-2">
              {indexEpics.map((epic) => <EpicRow key={epic.id} epic={epic} issues={issues} byId={byId} onOpen={openEpic} />)}
            </div>
          )}
          {orphans.length ? (
            <section className="mt-6">
              <h2 className="flex items-baseline gap-2 font-heading text-h3 leading-heading">No epic <span className="text-small text-text">{orphans.length}</span></h2>
              <div className="mt-4 space-y-2">{orphans.map((issue) => <TaskRow key={issue.id} issue={issue} byId={byId} onOpen={setDrawerId} />)}</div>
            </section>
          ) : null}
        </>
      ) : null}

      {!query.isPending && inTree && root ? (
        <>
          <nav aria-label="Breadcrumb" className="flex flex-wrap items-baseline gap-2">
            <Link to="/epics" onClick={() => setEpicsId(null)} className="min-h-11 py-2 text-accent-text underline">Epics</Link>
            <span aria-hidden="true">/</span>
            <Link to="/issue/$id" params={{ id: String(root.id) }} className="min-h-11 py-2 text-accent-text underline">{String(root.id)}</Link>
          </nav>
          <h1 className="mt-4 font-heading text-h1 leading-heading">{root.title ?? String(root.id)} <span className="whitespace-nowrap text-small text-muted">{epicDescendantProgress(root.id, issues).closed} of {epicDescendantProgress(root.id, issues).total} closed</span></h1>
          {treeRows.length === 0 ? <p className="mt-4 text-muted">No issues under this epic yet.</p> : <RowList rows={treeRows} byId={byId} onOpen={setDrawerId} />}
        </>
      ) : null}

      <Drawer issue={drawerId ? byId.get(drawerId) : undefined} open={Boolean(drawerId)} onOpenChange={(open) => { if (!open) setDrawerId(null); }} allIssues={issues} />
    </main>
  );
}
