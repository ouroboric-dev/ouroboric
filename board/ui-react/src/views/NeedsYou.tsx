import { useMemo } from "react";
import { Link } from "@tanstack/react-router";
import { useIssues } from "../api/hooks";
import { useUiStore } from "../store/ui";
import { displayStatus, effectiveStatus, needsYou, statusTone, typeLabel } from "../model/model";
import type { Issue } from "../model/types";
import { fetchErrorMessage } from "./Board";
import { Drawer } from "../components/Drawer";
import { MarkdownInline } from "../components/Markdown";
import { Button } from "../components/ui/button";
import { LoadingSkeleton } from "../components/LoadingSkeleton";

function present(value: unknown): boolean {
  return value !== undefined && value !== null && value !== "";
}

/** First non-heading line of a description, capped: a card shows the
 * gist, not the raw Markdown. */
function descriptionExcerpt(description: unknown): string | null {
  if (typeof description !== "string") return null;
  const line = description.split(/\r?\n/).map((l) => l.trim()).find((l) => l !== "" && !l.startsWith("#"));
  if (!line) return null;
  return line.length > 140 ? `${line.slice(0, 137)}…` : line;
}

function NeedsYouCard({ issue, byId, onOpen }: { issue: Issue; byId: Map<string, Issue>; onOpen: (id: string) => void }) {
  const shownStatus = effectiveStatus(issue, byId);
  const type = issue.issue_type ?? issue.type;
  const assignee = issue.assignee ?? issue.owner;
  return (
    <button
      type="button"
      className="card block min-h-11 w-full rounded-md border border-border bg-surface px-4 py-3 text-left"
      data-id={issue.id}
      aria-label={`Open ${issue.title ?? issue.id} — ${displayStatus(shownStatus)}`}
      onClick={() => onOpen(issue.id)}
    >
      <span className="block font-medium text-text">{issue.title ?? ""}</span>
      {present(issue.id) ? <span className="mt-1 block font-mono text-small text-text">{issue.id}</span> : null}
      {present(issue.parent) ? <span className="mt-1 block font-mono text-small text-text">Parent: {String(issue.parent)}</span> : null}
      <span className="mt-1 flex items-center gap-2 text-small text-text">
        <span aria-hidden="true" className="inline-block size-2.5 shrink-0 rounded-full" style={{ backgroundColor: `var(--color-${statusTone(shownStatus)})` }} />
        <span>{displayStatus(shownStatus)}</span>
        {present(type) ? <span>{typeLabel(type)}</span> : null}
        {present(assignee) && assignee !== "agent" ? <span>{String(assignee)}</span> : null}
      </span>
      {descriptionExcerpt(issue.description) ? <span className="mt-2 block text-small text-text"><MarkdownInline text={descriptionExcerpt(issue.description)!} /></span> : null}
    </button>
  );
}

function NeedsYouSection({ title, issues, byId, onOpen }: { title: string; issues: Issue[]; byId: Map<string, Issue>; onOpen: (id: string) => void }) {
  return (
    <section>
      <h2 className="flex items-baseline gap-2 font-heading text-h3 leading-heading">
        {title} <span className="text-small text-text">{issues.length}</span>
      </h2>
      <div className="mt-3 space-y-3">
        {issues.map((issue) => <NeedsYouCard key={issue.id} issue={issue} byId={byId} onOpen={onOpen} />)}
      </div>
    </section>
  );
}

export function NeedsYou() {
  const query = useIssues();
  const issues: Issue[] = query.data ?? [];
  const byId = useMemo(() => new Map(issues.map((i) => [i.id, i])), [issues]);
  const drawerId = useUiStore((s) => s.drawerId);
  const setDrawerId = useUiStore((s) => s.setDrawerId);
  const { gates, flagged } = useMemo(() => needsYou(issues, byId), [issues, byId]);

  return (
    <main className="mx-auto max-w-4xl px-4 py-6">
      <h1 className="font-heading text-h1 leading-heading">Needs You</h1>

      {query.isPending ? <LoadingSkeleton /> : null}
      {query.isError && !query.data ? (
        <div role="alert" className="mt-4 rounded-md border border-crit bg-surface p-4">
          <p>{fetchErrorMessage(query.error, false)}</p>
          <Button type="button" variant="outline" className="mt-3" onClick={() => void query.refetch()}>Retry</Button>
        </div>
      ) : null}

      {!query.isPending && gates.length === 0 && flagged.length === 0 ? (
        <div className="mt-6">
          <h2 className="font-heading text-h3 leading-heading">Nothing is waiting on you</h2>
          <p className="mt-2 text-text">
            This is where a human decision is needed: a gate that pauses a build, or an issue
            flagged for a person. Right now, nothing is. When one appears it
            shows here with the decision still to make — the decision itself
            happens in the factory run, not here.
          </p>
          <p className="mt-3"><Link to="/" className="text-accent-text underline">Browse the board</Link></p>
        </div>
      ) : null}

      {!query.isPending && (gates.length > 0 || flagged.length > 0) ? (
        <>
          <p className="mt-4 text-small text-text">
            The board shows gates and flags; the decision itself happens in the factory run —
            an automated build session that pauses for a person — not here.
          </p>
          <div className="mt-6 space-y-8">
            {gates.length ? <NeedsYouSection title="Gates" issues={gates} byId={byId} onOpen={setDrawerId} /> : null}
            {flagged.length ? <NeedsYouSection title="Flagged" issues={flagged} byId={byId} onOpen={setDrawerId} /> : null}
          </div>
        </>
      ) : null}

      <Drawer issue={drawerId ? byId.get(drawerId) : undefined} open={Boolean(drawerId)} onOpenChange={(open) => { if (!open) setDrawerId(null); }} allIssues={issues} />
    </main>
  );
}
