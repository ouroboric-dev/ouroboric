import { useCallback, useEffect, useState } from "react";
import { useCreateIssue, useCloseIssue, useUpdateIssue } from "../api/hooks";
import { clearPendingAction, getApi, isSignInNeeded, pendingActionCount, takePendingAction, type PendingAction, type StorageLike } from "../api/client";
import { displayStatus } from "../model/model";
import { Button } from "./ui/button";

export function describePending(action: PendingAction): string {
  if (!action || typeof action !== "object") return "a change";
  const who = "id" in action && typeof action.id === "string" && action.id ? action.id : "an issue";
  switch (action.kind) {
    case "create": {
      const body = (action as { body?: Record<string, unknown> }).body;
      return `create “${typeof body?.title === "string" && body.title ? body.title : "an issue"}”`;
    }
    case "close": return `close ${who}`;
    case "update": {
      const body = (action as { body?: Record<string, unknown> }).body;
      return typeof body?.status === "string" && body.status ? `move ${who} to ${displayStatus(body.status)}` : `update ${who}`;
    }
    default: return "a change";
  }
}

function readHead(): PendingAction | null {
  try { return takePendingAction(getApi().pendingStorage); } catch { return null; }
}
function readCount(): number {
  try { return pendingActionCount(getApi().pendingStorage); } catch { return 0; }
}
function dropHead(storage: StorageLike): void { clearPendingAction(storage); }

/** Page-level banner for a queued (401) change, restored from the
 * stored queue on mount and re-read after any mutation error (the
 * write hooks dispatch `board:pending-changed` when they enqueue). */
export function PendingBanner() {
  const update = useUpdateIssue();
  const close = useCloseIssue();
  const create = useCreateIssue();
  const [pending, setPending] = useState<PendingAction | null>(() => readHead());
  const [discardArmed, setDiscardArmed] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const refresh = useCallback(() => {
    setPending(readHead());
    setDiscardArmed(false);
    setError(null);
  }, []);

  useEffect(() => {
    refresh();
    const onChanged = () => refresh();
    globalThis.addEventListener?.("board:pending-changed", onChanged);
    globalThis.addEventListener?.("focus", onChanged);
    return () => {
      globalThis.removeEventListener?.("board:pending-changed", onChanged);
      globalThis.removeEventListener?.("focus", onChanged);
    };
  }, [refresh]);

  if (!pending) {
    return error ? <div role="alert" className="mt-4 rounded-md border border-crit bg-surface p-4 text-small"><p>{error}</p></div> : null;
  }

  function retryPending() {
    const storage = getApi().pendingStorage;
    const callbacks = {
      onSuccess: () => { dropHead(storage); refresh(); },
      onError: (err: unknown) => {
        // A retry that still needs sign-in drops the head (the change
        // was already offered once); other errors keep it queued.
        if (isSignInNeeded(err)) { dropHead(storage); setDiscardArmed(false); setPending(null); setError("Sign-in did not grant write access."); }
      },
    };
    if (pending!.kind === "update" && typeof pending!.id === "string") {
      update.mutate({ id: pending!.id, body: pending!.body as never }, callbacks);
    } else if (pending!.kind === "close" && typeof pending!.id === "string") {
      const body = (pending!.body ?? {}) as Record<string, unknown>;
      close.mutate({ id: pending!.id, reason: typeof body.reason === "string" ? body.reason : undefined }, callbacks);
    } else if (pending!.kind === "create") {
      create.mutate(pending!.body as never, callbacks);
    }
  }

  function discardPending() {
    if (!discardArmed) { setDiscardArmed(true); return; }
    dropHead(getApi().pendingStorage);
    refresh();
  }

  const queued = readCount();
  return (
    <div role="alert" className="mx-4 mt-4 flex flex-wrap items-center gap-3 rounded-md border border-warn bg-surface p-4 text-small">
      <p>You have a change waiting: {describePending(pending)}.{queued > 1 ? " More are queued behind it." : ""} Sign in, then retry.</p>
      {error ? <p role="alert">{error}</p> : null}
      <Button type="button" size="sm" onClick={retryPending}>Retry</Button>
      <Button type="button" size="sm" variant="outline" onClick={discardPending}>{discardArmed ? "Confirm discard" : "Discard"}</Button>
    </div>
  );
}
