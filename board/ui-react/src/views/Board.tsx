import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { DndContext, PointerSensor, KeyboardSensor, useSensor, useSensors, type DragEndEvent, type DragOverEvent } from "@dnd-kit/core";
import { useDroppable } from "@dnd-kit/core";
import { useCloseIssue, useIssues, useUpdateIssue } from "../api/hooks";
import { ApiError, isSignInNeeded } from "../api/client";
import { COLUMNS, columnOf, displayStatus, dropAction, effectiveStatus, filterIssues, isDroppableColumn, mergeEmptyRails } from "../model/model";
import type { Issue } from "../model/types";
import { useUiStore, hasActiveFilters } from "../store/ui";
import { Drawer } from "../components/Drawer";
import { IssueCard } from "../components/IssueCard";
import { Button } from "../components/ui/button";
import { Input } from "../components/ui/input";
import { Label } from "../components/ui/label";

function sortCards(a: Issue, b: Issue): number {
  return (Number(a.priority ?? 2) - Number(b.priority ?? 2)) || String(a.id).localeCompare(String(b.id));
}

/** Number of distinct filter facets currently set (labels count as one). */
export function activeFilterCount(filters: { q: string; status: string; type: string; priority: string; assignee: string; epic: string; labels: readonly string[] }): number {
  return [filters.q, filters.status, filters.type, filters.priority, filters.assignee, filters.epic].filter(Boolean).length
    + (filters.labels.length ? 1 : 0);
}

function columnName(key: string): string {
  if (key === "other") return "Other";
  return COLUMNS.find((c) => c.id === key)?.name ?? (key.startsWith("status:") ? key.slice("status:".length) : key);
}

function DroppableColumn({ columnKey, issues, byId, allIssues, onOpen, isOver }: {
  columnKey: string; issues: Issue[]; byId: Map<string, Issue>; allIssues: Issue[]; onOpen: (id: string) => void; isOver: boolean;
}) {
  const droppable = isDroppableColumn(columnKey);
  const { setNodeRef, isOver: innerOver } = useDroppable({ id: columnKey, disabled: !droppable });
  const over = isOver || innerOver;
  return (
    <section data-column={columnKey} data-droppable={String(droppable)} aria-label={columnName(columnKey)} className="flex w-64 shrink-0 snap-start flex-col rounded-lg border border-control-border bg-surface">
      <div className="flex items-center justify-between px-3 py-2">
        <h2 className="font-heading text-h3 leading-heading">{columnName(columnKey)}</h2>
        <span className="text-small text-muted">{issues.length}</span>
      </div>
      {!droppable ? <p className="px-3 pb-2 text-small text-muted">You can't drop cards here</p> : null}
      <div ref={setNodeRef} className={`flex max-h-[60vh] flex-col gap-2 overflow-y-auto p-3 ${over && droppable ? "bg-border/40 ring-2 ring-accent" : ""}`}>
        {issues.length === 0 ? <p className="text-small text-muted">No issues</p> : issues.map((issue) => <IssueCard key={issue.id} issue={issue} byId={byId} allIssues={allIssues} onOpen={onOpen} />)}
      </div>
    </section>
  );
}

/** Status-aware fetch-error copy (vanilla `showFetchError`, extended
 * with 401/404/409). With last-loaded data the board stays up. */
export function fetchErrorMessage(error: unknown, hasData: boolean): string {
  const status = error instanceof ApiError ? error.status : isSignInNeeded(error) ? 401 : undefined;
  const tail = hasData ? " Showing the last loaded issues." : " Try again.";
  if (status === 401) return hasData ? "Sign in with GitHub to make changes. Showing the last loaded issues." : "Sign in with GitHub. Could not load issues. Check your connection and try again.";
  if (status === 404) return `Could not load issues. The tracker returned 404.${tail}`;
  if (status === 409) return `The tracker changed since you loaded it. Refresh and try again.${hasData ? " Showing the last loaded issues." : ""}`;
  if (status === 502 || status === undefined) return hasData ? "The tracker could not be reached. Showing the last loaded issues." : "Could not load issues. Check your connection and try again.";
  if (status !== undefined && status >= 500) return hasData ? "The tracker returned an error. Showing the last loaded issues." : "Could not load issues. The tracker returned an error. Try again.";
  return hasData ? "Could not load issues. Showing the last loaded issues." : "Could not load issues. Check your connection and try again.";
}

export function Board() {
  const query = useIssues();
  const filters = useUiStore((s) => s.filters);
  const setFilter = useUiStore((s) => s.setFilter);
  const clearFilters = useUiStore((s) => s.clearFilters);
  const update = useUpdateIssue();
  const close = useCloseIssue();
  const drawerId = useUiStore((s) => s.drawerId);
  const setDrawerId = useUiStore((s) => s.setDrawerId);
  const [showDone, setShowDone] = useState(false);
  const [moreFiltersOpen, setMoreFiltersOpen] = useState(false);
  const moreActiveCount = (filters.assignee ? 1 : 0) + (filters.labels.length ? 1 : 0) + (filters.epic ? 1 : 0);
  const [overId, setOverId] = useState<string | null>(null);
  const railRef = useRef<HTMLDivElement>(null);
  const [canScrollRight, setCanScrollRight] = useState(false);
  const updateScrollHint = useCallback(() => {
    const rail = railRef.current;
    if (rail) setCanScrollRight(rail.scrollLeft + rail.clientWidth < rail.scrollWidth - 1);
  }, []);
  function onRailScroll() {
    updateScrollHint();
  }
  // Drag-to-Done Undo banner. Clearing rule: only on Undo, on Dismiss, or
  // when the list shows the closed issue as non-closed after having shown
  // it closed (i.e. it was reopened). Never on a refetch itself: a write
  // invalidates the list and delivers new dataUpdatedAt / issue objects
  // while the issue is still closed, and the banner must survive that.
  const [dragUndo, setDragUndo] = useState<{ id: string; title: string; from: string; to: string } | null>(null);
  const dragSeenRef = useRef(false);
  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 4 } }), useSensor(KeyboardSensor));

  const issues = query.data ?? [];
  const byId = useMemo(() => new Map(issues.map((i) => [i.id, i])), [issues]);
  const visible = useMemo(() => filterIssues(issues, filters, byId), [issues, filters, byId]);
  const groups = useMemo(() => {
    const buckets = new Map<string, Issue[]>();
    const unknownKeys: string[] = [];
    for (const issue of visible) {
      const key = columnOf(issue, byId);
      if (!buckets.has(key)) { buckets.set(key, []); if (key.startsWith("status:") && !unknownKeys.includes(key)) unknownKeys.push(key); }
      buckets.get(key)!.push(issue);
    }
    const map = new Map<string, Issue[]>();
    for (const column of COLUMNS) {
      if (column.id === "unknown") { for (const key of unknownKeys) map.set(key, buckets.get(key) ?? []); continue; }
      map.set(column.id, buckets.get(column.id) ?? []);
    }
    return map;
  }, [visible, byId]);
  const merged = useMemo(() => mergeEmptyRails(groups), [groups]);

  // The hint must show on first paint, not only after the user has
  // already scrolled: recompute on mount, on content change and on
  // rail resize.
  useEffect(() => {
    updateScrollHint();
    const rail = railRef.current;
    if (!rail || typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(updateScrollHint);
    observer.observe(rail);
    return () => observer.disconnect();
  }, [updateScrollHint, visible.length, showDone]);

  const drawerIssue = drawerId ? byId.get(drawerId) : undefined;
  const active = hasActiveFilters(filters);

  // Re-keyed on the issue's status only: a refetch that still shows the
  // dropped-to status keeps the banner; one that shows a different status
  // after a sighting of the dropped-to status means it was moved again,
  // so drop it. The seen guard stops stale pre-refetch data (still at the
  // old status) from clearing the banner before the invalidation lands.
  useEffect(() => {
    if (!dragUndo) return;
    const current = byId.get(dragUndo.id);
    if (!current) return;
    if (effectiveStatus(current, byId) === dragUndo.to) { dragSeenRef.current = true; return; }
    if (dragSeenRef.current) setDragUndo(null);
  }, [dragUndo, byId]);

  function onDragOver(event: DragOverEvent) {
    setOverId(event.over ? String(event.over.id) : null);
  }
  function onDragEnd(event: DragEndEvent) {
    setOverId(null);
    const { active: dragged, over } = event;
    if (!over) return;
    const issue = byId.get(String(dragged.id));
    if (!issue) return;
    const action = dropAction(String(over.id), issue);
    if (!action) return;
    const from = String(issue.status ?? "");
    if (action.kind === "close") {
      dragSeenRef.current = false;
      close.mutate({ id: issue.id }, {
        onSuccess: () => setDragUndo({ id: issue.id, title: issue.title ?? issue.id, from, to: "closed" }),
      });
    }
    else if (action.body.status) {
      dragSeenRef.current = false;
      update.mutate({ id: issue.id, body: action.body }, {
        onSuccess: () => setDragUndo({ id: issue.id, title: issue.title ?? issue.id, from, to: String(action.body.status) }),
      });
    }
  }

  const types = [...new Set(issues.map((i) => i.issue_type ?? i.type).filter(Boolean))].sort();
  const assignees = [...new Set(issues.map((i) => i.assignee ?? i.owner).filter(Boolean))].sort();
  const allLabels = [...new Set(issues.flatMap((i) => (Array.isArray(i.labels) ? i.labels : [])))].sort();
  const epics = issues.filter((i) => (i.issue_type ?? i.type) === "epic").sort((a, b) => String(a.id).localeCompare(String(b.id)));
  const doneCount = groups.get("done")?.length ?? 0;

  return (
    <main className="mx-auto max-w-[1600px] px-4 py-6">
      <h1 className="font-heading text-h1 leading-heading">Board</h1>
      <p className="mt-1 text-muted">The company tracker. Guests read freely; sign in with GitHub to change anything.</p>

      {query.isError ? (
        <div role="alert" className="mt-4 flex flex-wrap items-center gap-3 rounded-md border border-crit bg-surface p-4">
          <p>{fetchErrorMessage(query.error, query.data !== undefined)}</p>
          <Button type="button" variant="outline" onClick={() => void query.refetch()}>Retry</Button>
        </div>
      ) : null}

      {dragUndo ? (
        <div role="status" className="mt-4 flex flex-wrap items-center gap-2 rounded-md border border-ok bg-surface p-3 text-small">
          <span>{dragUndo.to === "closed" ? `${dragUndo.title} closed.` : `${dragUndo.title} moved to ${displayStatus(dragUndo.to)}.`}</span>
          <Button type="button" size="sm" variant="outline" onClick={() => { const { id, from } = dragUndo; setDragUndo(null); update.mutate({ id, body: { status: from } }); }}>Undo</Button>
          <Button type="button" size="sm" variant="ghost" onClick={() => setDragUndo(null)}>Dismiss</Button>
        </div>
      ) : null}

      <div data-filter-row="1" className="mt-4 grid min-w-0 grid-cols-2 gap-3 lg:grid-cols-4">
        <div className="flex min-w-0 flex-col gap-1"><Label htmlFor="board-q">Search</Label><Input id="board-q" value={filters.q} onChange={(e) => setFilter("q", e.target.value)} placeholder="Search" /></div>
        <div className="flex min-w-0 flex-col gap-1"><Label htmlFor="board-status">Status</Label>
          <select id="board-status" value={filters.status} onChange={(e) => setFilter("status", e.target.value)} className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg">
            <option value="">All statuses</option>
            {[...new Set(issues.map((i) => displayStatus(effectiveStatus(i, byId))))].filter(Boolean).map((label) => <option key={label} value={label}>{label}</option>)}
          </select>
        </div>
        <div className="flex min-w-0 flex-col gap-1"><Label htmlFor="board-type">Type</Label>
          <select id="board-type" value={filters.type} onChange={(e) => setFilter("type", e.target.value)} className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg">
            <option value="">All types</option>{types.map((t) => <option key={t} value={t}>{t}</option>)}
          </select>
        </div>
        <div className="flex min-w-0 flex-col gap-1"><Label htmlFor="board-priority">Priority</Label>
          <select id="board-priority" value={filters.priority} onChange={(e) => setFilter("priority", e.target.value)} className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg">
            <option value="">All priorities</option>{[0, 1, 2, 3, 4].map((p) => <option key={p} value={String(p)}>P{p}</option>)}
          </select>
        </div>
      </div>
      <div className="mt-3 flex flex-wrap items-center gap-2">
        <Button type="button" variant="outline" aria-pressed={showDone} onClick={() => setShowDone((v) => !v)}>{query.isPending ? (showDone ? "Hide Done" : "Show Done") : showDone ? `Hide Done (${doneCount})` : `Show Done (${doneCount})`}</Button>
        <Button type="button" variant="ghost" aria-expanded={moreFiltersOpen} aria-controls="board-more-filters" onClick={() => setMoreFiltersOpen((v) => !v)}>
          More filters{moreActiveCount ? ` (${moreActiveCount} active)` : ""}
        </Button>
        {active ? <Button type="button" variant="ghost" onClick={clearFilters}>Clear filters</Button> : null}
      </div>
      {moreFiltersOpen ? (
        <div id="board-more-filters" data-filter-row="2" className="mt-3 grid min-w-0 grid-cols-2 gap-3 lg:grid-cols-4">
          <div className="flex min-w-0 flex-col gap-1"><Label htmlFor="board-assignee">Assignee</Label>
            <select id="board-assignee" value={filters.assignee} onChange={(e) => setFilter("assignee", e.target.value)} className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg">
              <option value="">All assignees</option>{assignees.map((a) => <option key={a} value={a}>{a}</option>)}
            </select>
          </div>
          <div className="flex min-w-0 flex-col gap-1"><Label htmlFor="board-labels">Labels</Label>
            <Input id="board-labels" className="min-w-0 max-w-full" value={filters.labels.join(", ")} onChange={(e) => setFilter("labels", e.target.value.split(",").map((l) => l.trim()).filter(Boolean))} placeholder="Comma-separated labels" list="board-label-suggestions" />
            <datalist id="board-label-suggestions">{allLabels.map((l) => <option key={l} value={l} />)}</datalist>
          </div>
          <div className="flex min-w-0 flex-col gap-1"><Label htmlFor="board-epic">Epic</Label>
            <select id="board-epic" value={filters.epic} onChange={(e) => setFilter("epic", e.target.value)} className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg">
              <option value="">All epics</option>{epics.map((e) => <option key={e.id} value={e.id}>{e.id} · {e.title ?? e.id}</option>)}
            </select>
          </div>
        </div>
      ) : null}
      {!query.isPending ? <p aria-live="polite" className="mt-2 text-small text-muted">{active ? `${activeFilterCount(filters)} filter${activeFilterCount(filters) === 1 ? "" : "s"} active · ${visible.length} of ${issues.length} issues` : `${issues.length} issues`}</p> : null}

      {query.isPending ? (
        <div className="mt-6" aria-busy="true">
          <p className="text-muted">Loading issues…</p>
          <div data-testid="board-skeleton" aria-hidden="true" className="mt-4 flex gap-3 overflow-hidden">
            {[0, 1, 2].map((column) => (
              <div key={column} className="w-64 shrink-0 animate-pulse rounded-lg border border-border bg-surface p-3">
                <div className="h-5 w-24 rounded bg-border" />
                <div className="mt-4 space-y-2">
                  <div className="h-20 rounded-md bg-border/60" />
                  <div className="h-20 rounded-md bg-border/60" />
                </div>
              </div>
            ))}
          </div>
        </div>
      ) : null}

      {!query.isPending && !(query.isError && query.data === undefined) && visible.length === 0 && issues.length > 0 && active ? (
        <div className="mt-6">
          <h2>No issues match these filters</h2>
          <Button type="button" className="mt-3" onClick={clearFilters}>Clear filters</Button>
        </div>
      ) : null}

      {!query.isPending && !(query.isError && query.data === undefined) && !(visible.length === 0 && issues.length > 0 && active) ? (
        <DndContext sensors={sensors} onDragOver={onDragOver} onDragEnd={onDragEnd}>
          {canScrollRight ? <p data-testid="board-scroll-hint" className="mt-2 text-right text-small text-muted">Scroll right →</p> : null}
          <div ref={railRef} data-testid="board-rail" onScroll={onRailScroll} className="mt-4 flex snap-x snap-mandatory scroll-smooth gap-3 overflow-x-auto pb-4">
            {[...merged.entries()].filter(([key, columnIssues]) => (key !== "done" || showDone) && !(key === "other" && columnIssues.length === 0)).map(([key, columnIssues]) => (
              <DroppableColumn key={key} columnKey={key} issues={[...columnIssues].sort(sortCards)} byId={byId} allIssues={issues} onOpen={setDrawerId} isOver={overId === key} />
            ))}
          </div>
        </DndContext>
      ) : null}

      <Drawer issue={drawerIssue} open={Boolean(drawerId)} onOpenChange={(open) => { if (!open) setDrawerId(null); }} allIssues={issues} />
    </main>
  );
}
