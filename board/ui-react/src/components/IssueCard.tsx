import { useDraggable } from "@dnd-kit/core";
import { CSS } from "@dnd-kit/utilities";
import { cn } from "@/lib/utils";
import { blockingDeps, displayStatus, effectiveStatus, epicDescendantProgress, priorityLabel, statusTone, typeLabel } from "../model/model";
import type { ById, Issue } from "../model/types";

export interface IssueCardProps {
  issue: Issue;
  byId: ById;
  allIssues: readonly Issue[];
  onOpen: (id: string) => void;
}

export function IssueCard({ issue, byId, allIssues, onOpen }: IssueCardProps) {
  const { attributes, listeners, setNodeRef, transform, isDragging } = useDraggable({ id: issue.id });
  const type = issue.issue_type ?? issue.type;
  const shown = effectiveStatus(issue, byId);
  const isEpic = type === "epic";
  const progress = isEpic ? epicDescendantProgress(issue.id, allIssues) : null;
  const blockerCount = blockingDeps(issue, byId).length;
  const ariaLabel = `Open ${issue.title ?? issue.id} — ${displayStatus(shown)}${type ? `, ${typeLabel(type)}` : ""}${issue.priority !== undefined && issue.priority !== null && issue.priority !== "" ? `, ${priorityLabel(issue.priority)}` : ""}`;

  return (
    <article
      ref={setNodeRef}
      data-id={issue.id}
      aria-label={ariaLabel}
      aria-grabbed={isDragging}
      className={cn(
        "min-h-11 shrink-0 cursor-pointer rounded-md border border-border bg-bg p-3 shadow-card focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text touch-manipulation",
        isDragging && "opacity-50",
      )}
      style={{ transform: CSS.Translate.toString(transform) }}
      {...attributes}
      role="button"
      {...listeners}
      onClick={() => onOpen(issue.id)}
      onKeyDown={(event) => {
        // Chain to the KeyboardSensor first: it may start a drag and
        // marks the event as consumed via preventDefault.
        listeners?.onKeyDown?.(event);
        if (event.defaultPrevented) return;
        if (event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          onOpen(issue.id);
        }
      }}
    >
      <p className="font-medium text-text [text-wrap:pretty]">{issue.title ?? ""}</p>
      {issue.id ? <p className="font-mono text-small text-muted">{issue.id}</p> : null}
      {issue.parent ? <p className="font-mono text-small text-muted">Parent: {String(issue.parent)}</p> : null}
      <p className="mt-1 flex flex-wrap items-center gap-x-2 text-small text-muted">
        <span aria-hidden="true" className={cn("inline-block size-2 rounded-full", shown === "closed" && "bg-ok", shown === "blocked" && "bg-warn", (shown === "in_progress" || shown === "hooked" || shown === "review") && "bg-accent", !(shown === "closed" || shown === "blocked" || shown === "in_progress" || shown === "hooked" || shown === "review") && "bg-muted")} data-tone={statusTone(shown)} />
        <span>{displayStatus(shown)}</span>
        {issue.priority !== undefined && issue.priority !== null && issue.priority !== "" ? <span>{priorityLabel(issue.priority)}</span> : null}
      </p>
      {(type || (issue.assignee ?? issue.owner) || blockerCount > 0) ? (
        <p className="flex flex-wrap gap-x-2 text-small text-muted">
          {type ? <span>{typeLabel(type)}</span> : null}
          {(issue.assignee ?? issue.owner) && (issue.assignee ?? issue.owner) !== "agent" ? <span>{String(issue.assignee ?? issue.owner)}</span> : null}
          {blockerCount > 0 ? <span>Blocked by {blockerCount}</span> : null}
        </p>
      ) : null}
      {progress && progress.total > 0 ? (
        <>
          <p className="text-small text-muted">{progress.closed}/{progress.total} closed</p>
          <div aria-hidden="true" className="mt-1 h-2 overflow-hidden rounded-full bg-surface">
            <div className="h-full bg-text" style={{ width: `${Math.round((progress.closed / progress.total) * 100)}%` }} />
          </div>
        </>
      ) : null}
    </article>
  );
}
