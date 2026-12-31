import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link } from "@tanstack/react-router";
import { X } from "lucide-react";
import { useCloseIssue, useUpdateIssue } from "../api/hooks";
import { ApiError, clearPendingAction, getApi, isSignInNeeded, takePendingAction } from "../api/client";
import type { UpdateBody } from "../api/client";
import {
  childrenOf, depKindLabel, drawerFields, drawerStatusOptions, displayStatus,
  effectiveStatus, issueDependencies, patchBody, priorityLabel, typeLabel,
} from "../model/model";
import type { Issue } from "../model/types";
import { useUiStore } from "../store/ui";
import { Markdown } from "./Markdown";
import { Button } from "./ui/button";
import { Dialog, DialogContent, DialogTitle } from "./ui/dialog";
import { Input } from "./ui/input";
import { Label } from "./ui/label";

type PendingRetry =
  | { kind: "update"; id: string; body: UpdateBody }
  | { kind: "close"; id: string; reason?: string };

function errorMessage(error: unknown): string {
  if (isSignInNeeded(error)) return "Sign in with GitHub to make changes. Your change is saved and will retry after sign-in.";
  if (error instanceof ApiError) {
    if (error.status === 422) return error.message;
    if (error.status === 403) return "You do not have permission to change this.";
    if (error.status === 404) return "Issue not found.";
    if (error.status === 409) return "The tracker changed since you loaded it. Refresh and try again.";
    if (error.status >= 500) return "The tracker returned an error. Try again.";
  }
  return "The tracker could not be reached. Try again.";
}

function formatDate(value: unknown): string {
  if (typeof value !== "string" && typeof value !== "number") return "";
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? String(value) : date.toLocaleDateString();
}

function Fact({ label, value }: { label: string; value: string }) {
  return (
    <p className="text-small">
      <span className="text-muted">{label}: </span>
      <span>{value}</span>
    </p>
  );
}

export interface DrawerProps {
  issue: Issue | null | undefined;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  allIssues?: readonly Issue[];
}

export function Drawer({ issue, open, onOpenChange, allIssues = [] }: DrawerProps) {
  const update = useUpdateIssue();
  const close = useCloseIssue();
  const setDrawerId = useUiStore((s) => s.setDrawerId);
  const titleRef = useRef<HTMLHeadingElement>(null);
  const [moveValue, setMoveValue] = useState("open");
  const [labels, setLabels] = useState("");
  const [assignee, setAssignee] = useState("");
  const [closeReason, setCloseReason] = useState("");
  const [closeArmed, setCloseArmed] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [note, setNote] = useState<string | null>(null);
  const [undo, setUndo] = useState<{ message: string; apply: () => void } | null>(null);
  const [pending, setPending] = useState<PendingRetry | null>(null);
  const [discardArmed, setDiscardArmed] = useState(false);
  const isRetryRef = useRef(false);

  const id = issue?.id;
  // Re-keyed on id/open only: a write invalidating the list delivers a
  // new issue object for the same id, and that refetch must not wipe
  // undo/pending/note/error. Form state refreshes when the id changes
  // or the drawer reopens.
  useEffect(() => {
    if (!open || !issue) return;
    setMoveValue(present(issue.status) && !["ready", "hooked"].includes(String(issue.status)) ? String(issue.status) : issue.status === "hooked" ? "in_progress" : "open");
    setLabels(Array.isArray(issue.labels) ? issue.labels.join(", ") : "");
    setAssignee(String(issue.assignee ?? issue.owner ?? ""));
    setCloseReason("");
    setCloseArmed(false);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, id]);

  // Restore a stored pending action for this issue on open (e.g. one
  // queued by a board drag or an earlier drawer write), not only one
  // produced by this drawer's own mutation errors.
  useEffect(() => {
    if (!open || !id) return;
    let stored: ReturnType<typeof takePendingAction> = null;
    try { stored = takePendingAction(getApi().pendingStorage); } catch { /* storage unavailable */ }
    if (stored && "id" in stored && stored.id === id && (stored.kind === "update" || stored.kind === "close")) {
      const body = (stored.body ?? {}) as Record<string, unknown>;
      setPending(stored.kind === "update"
        ? { kind: "update", id, body: body as UpdateBody }
        : { kind: "close", id, reason: typeof body.reason === "string" ? body.reason : undefined });
      setError("Sign in with GitHub to make changes. Your change is saved and will retry after sign-in.");
      setDiscardArmed(false);
    } else {
      setPending((current) => (current && current.id !== id ? null : current));
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, id]);

  // Initial focus on the title, not the destructive Close button.
  useEffect(() => {
    if (open) titleRef.current?.focus();
  }, [open]);

  function handleMutationError(err: unknown, action: PendingRetry) {
    if (isSignInNeeded(err)) {
      if (isRetryRef.current) {
        clearPendingAction(getApi().pendingStorage);
        setPending(null);
        setError("Sign-in did not grant write access.");
      } else {
        setPending(action);
        setError(errorMessage(err));
      }
    } else {
      setError(errorMessage(err));
    }
  }
  function handleSuccess(message: string, undoApply?: () => void) {
    isRetryRef.current = false;
    setError(null);
    setNote(null);
    setPending(null);
    if (undoApply) setUndo({ message, apply: undoApply });
    else { setUndo(null); }
  }
  function doUpdate(body: UpdateBody, message = "Saved.", undoApply?: () => void) {
    if (!issue) return;
    setError(null);
    update.mutate({ id: issue.id, body }, {
      onSuccess: () => { if (isRetryRef.current) clearPendingAction(getApi().pendingStorage); handleSuccess(message, undoApply); },
      onError: (err) => handleMutationError(err, { kind: "update", id: issue.id, body }),
    });
  }
  function doClose(reason?: string) {
    if (!issue) return;
    setError(null);
    close.mutate({ id: issue.id, reason }, {
      onSuccess: () => { if (isRetryRef.current) clearPendingAction(getApi().pendingStorage); handleSuccess("Issue closed.", () => doUpdate({ status: "open" }, "Issue reopened.")); },
      onError: (err) => handleMutationError(err, { kind: "close", id: issue.id, reason }),
    });
  }

  const byId = new Map(allIssues.map((i) => [i.id, i]));
  const current = issue;
  if (!current) return null;
  const type = current.issue_type ?? current.type;
  const isGate = type === "gate" || (Array.isArray(current.labels) && current.labels.some((l) => l === "needs-human" || l === "human"));
  const { closeReason: reason } = drawerFields(current);
  const assignees = [...new Set(allIssues.map((i) => i.assignee ?? i.owner).filter((v): v is string => typeof v === "string" && Boolean(v)))].sort();
  const allLabels = [...new Set(allIssues.flatMap((i) => (Array.isArray(i.labels) ? i.labels : [])))].sort();

  function onMove(event: FormEvent) {
    event.preventDefault();
    if (!current) return;
    const body = patchBody({ status: moveValue }, { status: current.status });
    if (!Object.keys(body).length) { setNote("No changes to save."); setError(null); return; }
    const previous: UpdateBody = {};
    if ("status" in body) previous.status = current.status;
    doUpdate(body, "Saved.", () => doUpdate(previous));
  }
  function onSave(event: FormEvent) {
    event.preventDefault();
    if (!current) return;
    const parsed = labels.split(",").map((l) => l.trim()).filter(Boolean);
    const body = patchBody({ labels: parsed, assignee }, { labels: Array.isArray(current.labels) ? current.labels : undefined, assignee: current.assignee ?? current.owner });
    if (!Object.keys(body).length) { setNote("No changes to save."); setError(null); return; }
    const previous: UpdateBody = {};
    if ("labels" in body) previous.labels = Array.isArray(current.labels) ? [...current.labels] : [];
    if ("assignee" in body) previous.assignee = current.assignee ?? current.owner ?? "";
    doUpdate(body, "Saved.", () => doUpdate(previous));
  }
  function onClose(event: FormEvent) {
    event.preventDefault();
    if (!closeArmed) { setCloseArmed(true); return; }
    doClose(closeReason.trim() ? closeReason.trim() : undefined);
  }
  function retryPending() {
    if (!pending) return;
    isRetryRef.current = true;
    if (pending.kind === "update") doUpdate(pending.body);
    else doClose(pending.reason);
  }
  function discardPending() {
    if (!discardArmed) { setDiscardArmed(true); return; }
    clearPendingAction(getApi().pendingStorage);
    setPending(null); setDiscardArmed(false); setError(null);
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent
        showCloseButton={false}
        aria-label={current.title ?? current.id}
        onOpenAutoFocus={(event) => { event.preventDefault(); titleRef.current?.focus(); }}
        className="right-0 top-0 left-auto h-full max-h-full w-full max-w-md translate-x-0 translate-y-0 rounded-none overflow-y-auto p-6"
      >
        <div className="flex items-start justify-between gap-4">
          <DialogTitle ref={titleRef} tabIndex={-1} className="font-heading text-h2 leading-heading outline-none">{current.title ?? ""}</DialogTitle>
          <Button type="button" variant="ghost" size="icon" className="shrink-0" aria-label="Close drawer" onClick={() => onOpenChange(false)}>
            <X aria-hidden="true" />
          </Button>
        </div>

        {error ? <p role="alert" className="rounded-md border border-crit bg-surface p-3 text-small">{error}</p> : null}
        {note ? <p role="status" className="rounded-md border border-ok bg-surface p-3 text-small">{note}</p> : null}
        {pending ? (
          <div role="alert" className="rounded-md border border-warn bg-surface p-3 text-small">
            <p>You have a change waiting. Sign in, then retry.</p>
            <div className="mt-2 flex gap-2">
              <Button type="button" size="sm" onClick={retryPending}>Retry</Button>
              <Button type="button" size="sm" variant="outline" onClick={discardPending}>{discardArmed ? "Confirm discard" : "Discard"}</Button>
            </div>
          </div>
        ) : null}
        {undo ? (
          <div role="status" className="flex items-center gap-2 rounded-md border border-ok bg-surface p-3 text-small">
            <span>{undo.message}</span>
            <Button type="button" size="sm" variant="outline" onClick={() => { const apply = undo.apply; setUndo(null); apply(); }}>Undo</Button>
            <Button type="button" size="sm" variant="ghost" onClick={() => setUndo(null)}>Dismiss</Button>
          </div>
        ) : null}

        <form onSubmit={onMove} className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-40 flex-col gap-1">
            <Label htmlFor="drawer-status">Move to</Label>
            <select id="drawer-status" value={moveValue} onChange={(e) => setMoveValue(e.target.value)} className="min-h-11 rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg">
              {drawerStatusOptions(current.status).map((opt) => (
                <option key={opt.value} value={opt.value} disabled={opt.displayOnly}>{opt.label}</option>
              ))}
            </select>
          </div>
          <Button type="submit" disabled={update.isPending}>Move</Button>
          <Button type="button" variant="outline" asChild>
            <Link to="/issue/$id" params={{ id: current.id }} onClick={() => onOpenChange(false)}>Open full task</Link>
          </Button>
          <p className="w-full text-small text-muted">Blocked is derived from open blockers — it cannot be chosen.</p>
        </form>

        {isGate ? (
          <p className="rounded-md border border-warn bg-surface p-3 text-small">
            This needs a human decision in a factory run — an automated build session that pauses for a person. The board shows it; it cannot decide it. Ask the operator to decide it in the factory run; flagging it here does not pause the build.
          </p>
        ) : null}

        <div className="space-y-1">
          {present(current.id) ? <Fact label="ID" value={String(current.id)} /> : null}
          {type ? <Fact label="Type" value={typeLabel(type) ?? type} /> : null}
          {present(current.status) ? <Fact label="Status" value={displayStatus(effectiveStatus(current, byId))} /> : null}
          {present(current.priority) ? <Fact label="Priority" value={priorityLabel(current.priority)} /> : null}
          {(current.assignee ?? current.owner) ? <Fact label="Assignee" value={String(current.assignee ?? current.owner)} /> : null}
          {(current as { created_by?: unknown }).created_by ? <Fact label="Created by" value={String((current as { created_by?: unknown }).created_by)} /> : null}
          {present(current.description) ? (
            <section className="space-y-1">
              <h2 className="font-heading text-h3 leading-heading">Description</h2>
              <Markdown text={String(current.description)} />
            </section>
          ) : null}
          {present(current.notes) ? (
            <section className="space-y-1">
              <h2 className="font-heading text-h3 leading-heading">Notes</h2>
              <Markdown text={String(current.notes)} />
            </section>
          ) : null}
          {Array.isArray(current.labels) && current.labels.length ? <Fact label="Labels" value={current.labels.join(", ")} /> : null}
          {present((current as { created_at?: unknown }).created_at) ? <Fact label="Created" value={formatDate((current as { created_at?: unknown }).created_at)} /> : null}
          {present((current as { updated_at?: unknown }).updated_at) ? <Fact label="Updated" value={formatDate((current as { updated_at?: unknown }).updated_at)} /> : null}
          {present((current as { started_at?: unknown }).started_at) ? <Fact label="Started" value={formatDate((current as { started_at?: unknown }).started_at)} /> : null}
          {present((current as { closed_at?: unknown }).closed_at) ? <Fact label="Closed" value={formatDate((current as { closed_at?: unknown }).closed_at)} /> : null}
          {reason ? <Fact label="Close reason" value={reason} /> : null}
        </div>

        {(() => {
          const { blockers, dependents } = issueDependencies(current, allIssues);
          const children = childrenOf(current.id, allIssues);
          return (
            <>
              {blockers.length ? (
                <section className="mt-4">
                  <h2 className="font-heading text-h3 leading-heading">Blockers</h2>
                  <ul className="mt-2 space-y-1">
                    {blockers.map((entry) => (
                      <li key={`${entry.id}:${entry.kind}`}>
                        <Link to="/issue/$id" params={{ id: entry.id }} className="text-accent-text underline">
                          {present(entry.title) ? `${entry.title} (${entry.id})` : entry.id}
                        </Link>
                        <span> · {depKindLabel(entry.kind)}</span>
                      </li>
                    ))}
                  </ul>
                </section>
              ) : null}
              {dependents.length ? (
                <section className="mt-4">
                  <h2 className="font-heading text-h3 leading-heading">Dependents</h2>
                  <ul className="mt-2 space-y-1">
                    {dependents.map((entry) => (
                      <li key={`${entry.id}:${entry.kind}`}>
                        <Link to="/issue/$id" params={{ id: entry.id }} className="text-accent-text underline">
                          {present(entry.title) ? `${entry.title} (${entry.id})` : entry.id}
                        </Link>
                        <span> · {present(entry.status) ? displayStatus(entry.status) : depKindLabel(entry.kind)}</span>
                      </li>
                    ))}
                  </ul>
                </section>
              ) : null}
              {children.length ? (
                <section className="mt-4">
                  <h2 className="font-heading text-h3 leading-heading">Children</h2>
                  <div className="mt-2 space-y-2">
                    {children.map((child) => (
                      <button
                        key={child.id} type="button" data-id={child.id}
                        className="flex min-h-11 w-full items-baseline justify-between gap-4 rounded-md border border-border bg-surface px-4 py-2 text-left"
                        aria-label={`Open ${child.title ?? child.id} — ${displayStatus(effectiveStatus(child, byId))}`}
                        onClick={() => setDrawerId(child.id)}
                      >
                        <span className={child.status === "closed" ? "text-muted" : "text-text"}>{child.title ?? ""}</span>
                        <span className="shrink-0 text-small text-text">{[child.id, displayStatus(effectiveStatus(child, byId)), priorityLabel(child.priority)].filter(present).join(" · ")}</span>
                      </button>
                    ))}
                  </div>
                </section>
              ) : null}
            </>
          );
        })()}

        <form onSubmit={onSave} className="space-y-3">
          <div className="flex flex-col gap-1">
            <Label htmlFor="drawer-labels">Labels</Label>
            <Input id="drawer-labels" value={labels} onChange={(e) => setLabels(e.target.value)} placeholder="Comma-separated labels" list="drawer-label-suggestions" />
            <datalist id="drawer-label-suggestions">{allLabels.map((l) => <option key={l} value={l} />)}</datalist>
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="drawer-assignee">Assignee</Label>
            <Input id="drawer-assignee" value={assignee} onChange={(e) => setAssignee(e.target.value)} placeholder="Assignee" list="drawer-assignee-suggestions" />
            <datalist id="drawer-assignee-suggestions">{assignees.map((a) => <option key={a} value={a} />)}</datalist>
          </div>
          <Button type="submit" disabled={update.isPending}>Save changes</Button>
        </form>

        {current.status === "closed" ? (
          <Button type="button" variant="outline" onClick={() => doUpdate({ status: "open" }, "Issue reopened.")}>Reopen issue</Button>
        ) : (
          <form onSubmit={onClose} className="space-y-3">
            <div className="flex flex-col gap-1">
              <Label htmlFor="drawer-close-reason">Close reason</Label>
              <Input id="drawer-close-reason" value={closeReason} onChange={(e) => setCloseReason(e.target.value)} placeholder="Reason (optional)" />
            </div>
            {closeArmed ? <p className="text-small">This closes {current.id}. You can reopen it from the drawer.</p> : null}
            <Button type="submit" variant="outline" disabled={close.isPending}>{closeArmed ? `Confirm close ${current.id}` : "Close issue"}</Button>
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}

function present(value: unknown): boolean {
  return value !== undefined && value !== null && value !== "";
}
