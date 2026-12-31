import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import {
  AlertTriangle, Circle, Clock, FileText, Info, Minus, Plus, Star,
} from "lucide-react";
import { useIssues } from "../api/hooks";
import {
  displayStatus, effectiveStatus, statusTone, typeLabel,
} from "../model/model";
import {
  computeGraphFit, graphDisplayTitle, graphLayout, graphNeighborhood, graphScope,
  type GraphEdge, type GraphNode, type GraphView,
} from "../model/graph";
import type { Issue } from "../model/types";
import { graphViewKey, useUiStore } from "../store/ui";
import { Drawer } from "../components/Drawer";
import { LoadingSkeleton } from "../components/LoadingSkeleton";
import { Button } from "../components/ui/button";
import { fetchErrorMessage } from "./Board";

const TYPE_ICONS: Record<string, typeof Circle> = {
  epic: Star, bug: AlertTriangle, feature: Plus, task: Circle,
  decision: FileText, spike: Info, chore: Minus, gate: Clock,
};

function present(value: unknown): boolean {
  return value !== undefined && value !== null && value !== "";
}

function isNonArchivedEpic(issue: Issue): boolean {
  return (issue.issue_type ?? issue.type) === "epic"
    && !(Array.isArray(issue.labels) && issue.labels.includes("archived"));
}

function byPriorityThenId(a: Issue, b: Issue): number {
  const priority = Number(a.priority ?? 2) - Number(b.priority ?? 2);
  if (priority !== 0) return priority;
  return String(a.id) < String(b.id) ? -1 : String(a.id) > String(b.id) ? 1 : 0;
}

function clampZoom(k: number): number {
  return Math.min(3, Math.max(0.25, k));
}

function zoomAt(view: GraphView, factor: number, cx: number, cy: number): GraphView {
  const k = clampZoom(view.k * factor);
  const ratio = k / view.k;
  return { k, x: cx - (cx - view.x) * ratio, y: cy - (cy - view.y) * ratio };
}

export function Graph() {
  const query = useIssues();
  const issues: Issue[] = query.data ?? [];
  const byId = useMemo(() => new Map(issues.map((i) => [i.id, i])), [issues]);

  const setGraphPrefs = useUiStore((s) => s.setGraphPrefs);
  const graphPrefsByKey = useUiStore((s) => s.graphPrefsByKey);
  const latestGraphPrefs = useUiStore((s) => s.latestGraphPrefs);
  // The store is the source of truth for scope / liveOnly / spotlight:
  // restore the most recently written prefs, falling back to the
  // smallest-epic scope with liveOnly and spotlight off only when no
  // prefs exist yet.
  const restoredPrefs = latestGraphPrefs();
  const [scopeValue, setScopeValue] = useState(restoredPrefs?.scope ?? "");
  const [scopeTouched, setScopeTouched] = useState(Boolean(restoredPrefs));
  const [liveOnly, setLiveOnly] = useState(restoredPrefs?.liveOnly ?? false);
  const [spotlight, setSpotlight] = useState(restoredPrefs?.spotlight ?? false);
  const [focusId, setFocusId] = useState<string | null>(null);
  const drawerId = useUiStore((s) => s.drawerId);
  const setDrawerId = useUiStore((s) => s.setDrawerId);
  const [view, setView] = useState<GraphView>({ x: 0, y: 0, k: 1 });
  const [canvasSize, setCanvasSize] = useState({ w: 0, h: 0 });
  // Below 640px a fitted graph is illegible (nodes shrink to a few
  // pixels), so default to a readable list of the scoped issues and
  // offer the canvas on request.
  const [isNarrow, setIsNarrow] = useState(
    () => typeof window !== "undefined" && typeof window.matchMedia === "function" && window.matchMedia("(max-width: 639px)").matches,
  );
  const [showGraph, setShowGraph] = useState(false);
  useEffect(() => {
    if (typeof window === "undefined" || typeof window.matchMedia !== "function") return;
    const mq = window.matchMedia("(max-width: 639px)");
    const onChange = () => setIsNarrow(mq.matches);
    mq.addEventListener("change", onChange);
    return () => mq.removeEventListener("change", onChange);
  }, []);

  const canvasRef = useRef<HTMLDivElement>(null);
  const svgRef = useRef<SVGSVGElement>(null);
  const viewRef = useRef(view);
  viewRef.current = view;
  const restoredKeyRef = useRef<string | null>(null);
  const userMovedKeyRef = useRef<string | null>(null);
  const pointersRef = useRef(new Map<number, { x: number; y: number }>());
  const dragRef = useRef<{ startX: number; startY: number; x: number; y: number } | null>(null);
  const draggedRef = useRef(false);

  const epics = useMemo(
    () => issues.filter(isNonArchivedEpic).sort(byPriorityThenId),
    [issues],
  );

  const smallestEpicId = useMemo(() => {
    if (!issues.length) return undefined;
    return epics
      .map((epic) => ({ id: epic.id, size: graphScope(issues, epic.id).nodes.length, priority: Number(epic.priority ?? 2) }))
      .sort((a, b) => a.size - b.size || a.priority - b.priority || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))[0]?.id;
  }, [issues, epics]);

  const effectiveScope = scopeTouched ? scopeValue || undefined : scopeValue || smallestEpicId;

  const layout = useMemo(
    () => graphLayout(issues, { epicId: effectiveScope, liveOnly }),
    [issues, effectiveScope, liveOnly],
  );

  const nodeIds = useMemo(() => new Set(layout.nodes.map((n) => n.id)), [layout.nodes]);
  const spotlightActive = spotlight && Boolean(focusId) && nodeIds.has(focusId!);
  const focus = useMemo(
    () => (spotlightActive ? graphNeighborhood(issues, nodeIds, focusId!) : null),
    [spotlightActive, issues, nodeIds, focusId],
  );
  const active = focus ? (focus.all.size ? focus.all : new Set([focusId!])) : null;

  // The viewport bucket keeps a view fitted on a wide canvas from being
  // restored on a phone (and vice versa) on first paint.
  const viewKey = useMemo(
    () => graphViewKey(effectiveScope ?? "", liveOnly, layout.nodes, canvasSize.w),
    [effectiveScope, liveOnly, layout.nodes, canvasSize.w],
  );

  const saveView = useCallback((next: GraphView, scope: string, live: boolean) => {
    setView(next);
    setGraphPrefs(scope, live, layout.nodes, { view: next }, canvasSize.w);
  }, [layout.nodes, setGraphPrefs, canvasSize.w]);

  const fit = useCallback((force = false) => {
    const w = canvasSize.w || canvasRef.current?.clientWidth || 0;
    const h = canvasSize.h || canvasRef.current?.clientHeight || 0;
    // Degenerate before the first measurement: leave the view unmoved
    // rather than computing a fit from a zero-sized canvas.
    if (!w || !h) return;
    const fitted = computeGraphFit(layout.nodes, w, h);
    if (!fitted) return;
    if (force) userMovedKeyRef.current = null;
    saveView(fitted, effectiveScope ?? "", liveOnly);
    restoredKeyRef.current = viewKey;
  }, [canvasSize, layout.nodes, viewKey, saveView, effectiveScope, liveOnly]);

  // Restore a saved view when the key matches, otherwise fit. Re-runs
  // after data loads (layout.nodes changes) and on canvas resize; a
  // user pan/zoom is never reset by the resize path. Layout effect so
  // the first paint is already fitted, not a k=1 frame awaiting the
  // measurement effect.
  useLayoutEffect(() => {
    if (!layout.nodes.length || !canvasSize.w || !canvasSize.h) return;
    const stored = graphPrefsByKey[viewKey]?.view;
    if (stored && restoredKeyRef.current !== viewKey) {
      restoredKeyRef.current = viewKey;
      setView(stored);
      return;
    }
    if (userMovedKeyRef.current !== viewKey) fit();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [viewKey, canvasSize.w, canvasSize.h, layout.nodes.length]);

  // Persist scope / liveOnly / spotlight under the key of the layout
  // they produced, so a remount restores them (the change handlers write
  // under the pre-change layout's key, which this corrects). Preserves
  // any saved view for this key.
  useEffect(() => {
    if (!layout.nodes.length) return;
    setGraphPrefs(effectiveScope ?? "", liveOnly, layout.nodes, { spotlight }, canvasSize.w);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [effectiveScope, liveOnly, spotlight, layout.nodes]);

  // The canvas only renders once data has loaded, so measure when it
  // mounts — not only on first mount, or a cold load leaves
  // canvasSize at {0, 0} and the fit never fires.
  useLayoutEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    // Measure synchronously before observing, so the first fit does not
    // depend on the first ResizeObserver callback arriving.
    setCanvasSize({ w: canvas.clientWidth, h: canvas.clientHeight });
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver((entries) => {
      const rect = entries[0]?.contentRect;
      if (rect) setCanvasSize({ w: rect.width, h: rect.height });
    });
    observer.observe(canvas);
    return () => observer.disconnect();
  }, [query.isPending]);

  const applyZoom = useCallback((factor: number, cx: number, cy: number) => {
    const next = zoomAt(viewRef.current, factor, cx, cy);
    userMovedKeyRef.current = viewKey;
    saveView(next, effectiveScope ?? "", liveOnly);
  }, [saveView, viewKey]);

  // Wheel zoom needs a non-passive listener so preventDefault works.
  useEffect(() => {
    const svg = svgRef.current;
    if (!svg) return;
    const onWheel = (event: WheelEvent) => {
      event.preventDefault();
      const rect = svg.getBoundingClientRect();
      applyZoom(event.deltaY < 0 ? 1.1 : 1 / 1.1, event.clientX - rect.left, event.clientY - rect.top);
    };
    svg.addEventListener("wheel", onWheel, { passive: false });
    return () => svg.removeEventListener("wheel", onWheel);
  }, [applyZoom, layout.nodes.length]);

  const panBy = useCallback((dx: number, dy: number) => {
    const next = { ...viewRef.current, x: viewRef.current.x + dx, y: viewRef.current.y + dy };
    userMovedKeyRef.current = viewKey;
    saveView(next, effectiveScope ?? "", liveOnly);
  }, [saveView, viewKey]);

  const onPointerDown = (event: React.PointerEvent<SVGSVGElement>) => {
    const target = event.target as Element;
    if (target !== svgRef.current && target.getAttribute?.("data-graph-background") !== "true") return;
    pointersRef.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    dragRef.current = { startX: event.clientX, startY: event.clientY, x: viewRef.current.x, y: viewRef.current.y };
    draggedRef.current = false;
    svgRef.current?.setPointerCapture?.(event.pointerId);
  };

  const onPointerMove = (event: React.PointerEvent<SVGSVGElement>) => {
    if (!pointersRef.current.has(event.pointerId)) return;
    const previous = pointersRef.current.get(event.pointerId)!;
    const other = [...pointersRef.current.entries()].find(([id]) => id !== event.pointerId)?.[1];
    pointersRef.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pointersRef.current.size === 2 && other) {
      const oldDist = Math.hypot(other.x - previous.x, other.y - previous.y);
      const newDist = Math.hypot(other.x - event.clientX, other.y - event.clientY);
      if (oldDist > 0) {
        const rect = svgRef.current?.getBoundingClientRect();
        if (rect) applyZoom(newDist / oldDist, (other.x + event.clientX) / 2 - rect.left, (other.y + event.clientY) / 2 - rect.top);
      }
      draggedRef.current = true;
      return;
    }
    if (!dragRef.current) return;
    if (Math.abs(event.clientX - dragRef.current.startX) > 3 || Math.abs(event.clientY - dragRef.current.startY) > 3) draggedRef.current = true;
    const next = { ...viewRef.current, x: dragRef.current.x + (event.clientX - dragRef.current.startX), y: dragRef.current.y + (event.clientY - dragRef.current.startY) };
    userMovedKeyRef.current = viewKey;
    saveView(next, effectiveScope ?? "", liveOnly);
  };

  const endPointer = () => {
    dragRef.current = null;
    if (pointersRef.current.size <= 1) pointersRef.current.clear();
  };

  const onSvgClick = (event: React.MouseEvent<SVGSVGElement>) => {
    if (draggedRef.current) { draggedRef.current = false; return; }
    const target = event.target as Element;
    if ((target === svgRef.current || target.getAttribute?.("data-graph-background") === "true") && spotlight && focusId) {
      setFocusId(null);
    }
  };

  const onSvgKeyDown = (event: React.KeyboardEvent<SVGSVGElement>) => {
    const step = event.shiftKey ? 96 : 24;
    const center = { cx: canvasSize.w / 2 || 400, cy: canvasSize.h / 2 || 300 };
    switch (event.key) {
      case "ArrowLeft": event.preventDefault(); panBy(step, 0); break;
      case "ArrowRight": event.preventDefault(); panBy(-step, 0); break;
      case "ArrowUp": event.preventDefault(); panBy(0, step); break;
      case "ArrowDown": event.preventDefault(); panBy(0, -step); break;
      case "+": case "=": event.preventDefault(); applyZoom(1.1, center.cx, center.cy); break;
      case "-": case "_": event.preventDefault(); applyZoom(1 / 1.1, center.cx, center.cy); break;
      case "0": event.preventDefault(); fit(true); break;
    }
  };

  const activateNode = (node: GraphNode) => {
    if (spotlight) {
      if (focusId === node.id) setDrawerId(node.id);
      else setFocusId(node.id);
    } else {
      setDrawerId(node.id);
    }
  };

  const changeSpotlight = (checked: boolean) => {
    setSpotlight(checked);
    setFocusId(null);
    if (layout.nodes.length) setGraphPrefs(effectiveScope ?? "", liveOnly, layout.nodes, { spotlight: checked });
  };

  const changeLiveOnly = (checked: boolean) => {
    setLiveOnly(checked);
    setFocusId(null);
    if (layout.nodes.length) setGraphPrefs(effectiveScope ?? "", checked, layout.nodes, { spotlight });
  };

  const changeScope = (value: string) => {
    setScopeValue(value);
    setScopeTouched(true);
    setFocusId(null);
    if (layout.nodes.length) setGraphPrefs(value, liveOnly, layout.nodes, { spotlight });
  };

  // Label a parent-child edge kind once (the legend explains the rest);
  // repeating "Child of" on every edge of a fan just clutters it.
  const firstParentChildIndex = layout.edges.findIndex((edge) => edge.type === "parent-child");

  return (
    <main className="mx-auto max-w-6xl px-4 py-6">
      <h1 className="font-heading text-h1 leading-heading">Dependency graph</h1>

      <div className="mt-4 flex flex-wrap items-center gap-x-5 gap-y-3" role="group" aria-label="Graph controls">
        <div className="flex min-w-0 items-center gap-2">
          <label className="text-small" htmlFor="graph-scope">Scope</label>
          <select
            id="graph-scope"
            aria-label="Graph scope"
            className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text"
            value={effectiveScope ?? ""}
            onChange={(event) => changeScope(event.target.value)}
          >
            <option value="">All issues</option>
            {epics.map((epic) => (
              <option key={epic.id} value={epic.id}>{epic.id}</option>
            ))}
          </select>
        </div>

        <label className="graph-check flex min-h-11 cursor-pointer items-center gap-2" title="Highlight chains">
          <input
            id="graph-spotlight"
            type="checkbox"
            checked={spotlight}
            onChange={(event) => changeSpotlight(event.target.checked)}
            className="size-5 shrink-0 accent-[var(--color-accent)]"
          />
          <span>Spotlight dependencies</span>
          <span className="hidden text-small text-muted min-[480px]:inline">Highlight chains</span>
        </label>

        <label className="graph-check flex min-h-11 cursor-pointer items-center gap-2" title="Hide closed & unlinked">
          <input
            id="graph-live"
            type="checkbox"
            checked={liveOnly}
            onChange={(event) => changeLiveOnly(event.target.checked)}
            className="size-5 shrink-0 accent-[var(--color-accent)]"
          />
          <span>Live dependencies only</span>
          <span className="hidden text-small text-muted min-[480px]:inline">Hide closed &amp; unlinked</span>
        </label>

        {!(isNarrow && !showGraph) ? (
        <span className="flex items-center gap-2">
          <Button type="button" variant="outline" aria-label="Zoom out" onClick={() => applyZoom(1 / 1.25, canvasSize.w / 2 || 400, canvasSize.h / 2 || 300)}>
            <Minus aria-hidden="true" />
          </Button>
          <Button type="button" variant="outline" aria-label="Zoom in" onClick={() => applyZoom(1.25, canvasSize.w / 2 || 400, canvasSize.h / 2 || 300)}>
            <Plus aria-hidden="true" />
          </Button>
          <Button type="button" variant="outline" id="graph-center" onClick={() => fit(true)}>Center</Button>
          <span id="graph-zoom" className="text-small text-muted" aria-label="Graph zoom" aria-live="polite">
            Zoom {Math.round(view.k * 100)}%
          </span>
        </span>
        ) : null}
      </div>

      <p className="graph-subtitle mt-3 text-small text-text">
        {isNarrow && !showGraph
          ? "List view — open an issue from the list, or use Show graph to see the dependency graph."
          : `${spotlight
          ? "Select an issue to highlight its blocked-by and parent-child chains; select it again to open it."
          : "Select an issue to open it. Drag to pan, scroll to zoom. Tab to the graph, then arrow keys pan and +/− zoom."}${liveOnly ? " Live dependencies only: closed and unlinked issues are hidden." : ""}${effectiveScope ? ` · Scope ${effectiveScope}` : ""} · ${layout.nodes.length} issues shown${layout.hidden > 0 ? ` · ${layout.hidden} hidden by filter` : ""}${!effectiveScope && layout.nodes.length > 50 ? " · Scope to an epic to read the graph." : ""}`}
      </p>

      {query.isPending ? <LoadingSkeleton /> : null}
      {query.isError && !query.data ? (
        <div role="alert" className="mt-4 rounded-md border border-crit bg-surface p-4">
          <p>{fetchErrorMessage(query.error, false)}</p>
          <Button type="button" variant="outline" className="mt-3" onClick={() => void query.refetch()}>Retry</Button>
        </div>
      ) : null}

      {!query.isPending && spotlight ? (
        <div className="mt-4 flex flex-wrap items-center gap-3">
          {spotlightActive && focus ? (
            <>
              <Button type="button" variant="outline" id="graph-spotlight-clear" onClick={() => setFocusId(null)}>
                {focusId} · {focus.up} upstream · {focus.down} downstream
              </Button>
              <Button type="button" variant="outline" onClick={() => setDrawerId(focusId)}>Open {focusId}</Button>
            </>
          ) : (
            <p className="text-small text-muted">Choose an issue to highlight its blocked-by and parent-child chains.</p>
          )}
        </div>
      ) : null}

      {!query.isPending && isNarrow && !showGraph ? (
        <div className="mt-4">
          <div className="mb-2 flex items-center justify-between gap-2">
            <p className="text-small text-muted">List view — the graph is too small to read at this width.</p>
            <Button type="button" variant="outline" onClick={() => setShowGraph(true)}>Show graph</Button>
          </div>
          <ul className="space-y-2">
            {layout.nodes.map((node) => {
              const issue = byId.get(node.id);
              return (
                <li key={node.id}>
                  <button
                    type="button"
                    className="flex min-h-11 w-full items-baseline justify-between gap-4 rounded-md border border-border bg-surface px-4 py-2 text-left"
                    aria-label={`Open ${issue?.title ?? node.id}`}
                    onClick={() => setDrawerId(node.id)}
                  >
                    <span className="min-w-0 break-words text-text">{issue?.title ?? node.id}</span>
                    <span className="shrink-0 text-small text-muted">{node.id}{issue?.status ? ` · ${displayStatus(effectiveStatus(issue, byId))}` : ""}</span>
                  </button>
                </li>
              );
            })}
          </ul>
        </div>
      ) : null}

      {!query.isPending && isNarrow && showGraph ? (
        <div className="mt-4 flex justify-end">
          <Button type="button" variant="outline" onClick={() => setShowGraph(false)}>Show list</Button>
        </div>
      ) : null}

      {!query.isPending && !(isNarrow && !showGraph) ? (
        <div ref={canvasRef} className="graph-canvas mt-4 h-[420px] min-[960px]:h-[560px] w-full overflow-hidden rounded-md border border-control-border bg-surface" data-testid="graph-canvas">
          {layout.nodes.length === 0 ? (
            <div className="flex h-full flex-col items-start justify-center gap-3 px-6">
              <h2>{liveOnly && layout.considered > 0 ? "No live dependencies" : "No issues to show"}</h2>
              {liveOnly && layout.considered > 0 ? (
                <Button type="button" variant="outline" onClick={() => changeLiveOnly(false)}>Show all issues</Button>
              ) : null}
            </div>
          ) : (
            <svg
              ref={svgRef}
              className="graph-svg block h-full w-full touch-none"
              role="group"
              aria-label="Dependency graph"
              tabIndex={0}
              onPointerDown={onPointerDown}
              onPointerMove={onPointerMove}
              onPointerUp={endPointer}
              onPointerCancel={endPointer}
              onClick={onSvgClick}
              onKeyDown={onSvgKeyDown}
            >
              <g className="graph-viewport" transform={`translate(${view.x} ${view.y}) scale(${view.k})`}>
                <rect data-graph-background="true" className="graph-background" x={-10000} y={-10000} width={20000} height={20000} fill="transparent" />
                {layout.edges.map((edge, index) => (
                  <Edge key={`${edge.from}->${edge.to}:${edge.type ?? ""}-${index}`} edge={edge} labelled={index === firstParentChildIndex} dimmed={Boolean(spotlightActive && focus && !focus.edgeIds.has(`${edge.to}->${edge.from}:${edge.type}`))} />
                ))}
                {layout.nodes.map((node) => (
                  <Node
                    key={node.id}
                    node={node}
                    byId={byId}
                    spotlight={spotlight}
                    selected={spotlightActive && node.id === focusId}
                    dimmed={Boolean(active && !active.has(node.id))}
                    onActivate={() => activateNode(node)}
                    onOpen={() => setDrawerId(node.id)}
                  />
                ))}
              </g>
            </svg>
          )}
        </div>
      ) : null}

      {!query.isPending && layout.nodes.length > 0 ? (
        <div className="graph-legend mt-3 flex flex-wrap gap-x-5 gap-y-1 text-small text-text" role="img" aria-label="Edge kinds: blocked by, parent-child, related">
          <span className="flex items-center gap-2"><span className="graph-legend-swatch graph-legend-swatch-blocking inline-block h-0 w-6 border-t-2" aria-hidden="true" />Blocked by</span>
          <span className="flex items-center gap-2"><span className="graph-legend-swatch graph-legend-swatch-parent-child inline-block h-0 w-6 border-t-2 border-dashed" aria-hidden="true" />Child of</span>
          <span className="flex items-center gap-2"><span className="graph-legend-swatch graph-legend-swatch-related inline-block h-0 w-6 border-t-2 border-dashed" aria-hidden="true" />Related</span>
        </div>
      ) : null}

      <Drawer issue={drawerId ? byId.get(drawerId) : undefined} open={Boolean(drawerId)} onOpenChange={(open) => { if (!open) setDrawerId(null); }} allIssues={issues} />
    </main>
  );
}

function Edge({ edge, labelled, dimmed }: { edge: GraphEdge; labelled: boolean; dimmed: boolean }) {
  const className = [
    "graph-edge",
    edge.kind === "blocking" ? "graph-edge-blocking" : edge.kind === "related" ? "graph-edge-related" : "graph-edge-other",
    dimmed ? "graph-edge-dim" : "",
  ].filter(Boolean).join(" ");
  const stroke = edge.kind === "blocking" ? "var(--color-warn)" : edge.kind === "related" ? "var(--color-accent)" : "var(--color-muted)";
  return (
    <>
      <line
        className={className}
        x1={edge.x1} y1={edge.y1} x2={edge.x2} y2={edge.y2}
        stroke={stroke} strokeWidth={2}
        strokeDasharray={edge.kind === "related" || edge.type === "parent-child" ? "6 4" : undefined}
        opacity={dimmed ? 0.45 : undefined}
      />
      {labelled && edge.type === "parent-child" ? (
        <text
          className="graph-edge-label"
          x={(edge.x1 + edge.x2) / 2} y={(edge.y1 + edge.y2) / 2 - 10}
          textAnchor="middle" fill="var(--color-muted)" fontSize={11}
          opacity={dimmed ? 0.45 : undefined}
        >
          Child of
        </text>
      ) : null}
    </>
  );
}

function Node({ node, byId, spotlight, selected, dimmed, onActivate, onOpen }: {
  node: GraphNode;
  byId: Map<string, Issue>;
  spotlight: boolean;
  selected: boolean;
  dimmed: boolean;
  onActivate: () => void;
  onOpen: () => void;
}) {
  const issue = node.issue;
  const type = issue.issue_type ?? issue.type;
  const Icon = TYPE_ICONS[type ?? ""] ?? Circle;
  const shownStatus = effectiveStatus(issue, byId);
  const metaParts = [displayStatus(shownStatus), typeLabel(type)].filter(present) as string[];
  return (
    <g
      className={`graph-node${selected ? " is-selected" : ""}`}
      data-id={node.id}
      tabIndex={0}
      role="button"
      aria-pressed={selected}
      aria-label={spotlight ? `Spotlight ${issue.title ?? node.id}` : `Open ${issue.title ?? node.id}`}
      opacity={dimmed ? 0.45 : undefined}
      onClick={onActivate}
      onDoubleClick={() => { if (spotlight) onOpen(); }}
      onKeyDown={(event) => {
        if (event.key === "Enter" || event.key === " ") { event.preventDefault(); onActivate(); }
      }}
    >
      <title>{node.id} — {issue.title ?? ""}</title>
      <foreignObject x={node.x} y={node.y} width={node.width} height={node.height}>
        <div className={`graph-node-card ${selected ? "graph-node-card--selected" : ""}`} style={{ width: node.width, height: node.height, boxSizing: "border-box" }}>
          <div className="flex items-center gap-2">
            <span aria-hidden="true" className="inline-block size-2.5 shrink-0 rounded-full" style={{ backgroundColor: `var(--color-${statusTone(shownStatus)})` }} />
            <span className="font-mono text-small">{node.id}</span>
            <Icon aria-hidden="true" className="size-4 shrink-0" />
          </div>
          {node.outside ? <div className="mt-1 text-small text-muted">Outside epic</div> : null}
          <p className="mt-1 font-medium leading-snug text-text">{graphDisplayTitle(issue.title)}</p>
          {metaParts.length ? <p className="mt-1 text-small text-text">{metaParts.join(" · ")}</p> : null}
        </div>
      </foreignObject>
    </g>
  );
}
