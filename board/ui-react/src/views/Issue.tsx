import { useMemo } from "react";
import { Link, useNavigate } from "@tanstack/react-router";
import { ApiError } from "../api/client";
import { useIssue, useIssues } from "../api/hooks";
import {
  ancestorChain, childrenOf, depKindLabel, displayStatus, drawerFields,
  effectiveStatus, epicDescendantProgress, issueDependencies,
  issueShowFailureMessage, priorityLabel, typeLabel,
} from "../model/model";
import type { Issue as IssueType } from "../model/types";
import { useUiStore } from "../store/ui";
import { Drawer } from "../components/Drawer";
import { LoadingSkeleton } from "../components/LoadingSkeleton";
import { Markdown } from "../components/Markdown";
import { Button } from "../components/ui/button";

function present(value: unknown): boolean {
  return value !== undefined && value !== null && value !== "";
}

function formatAbsoluteDate(value: unknown): string {
  if (typeof value !== "string" && typeof value !== "number") return "";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return String(value);
  return date.toLocaleDateString(undefined, { year: "numeric", month: "short", day: "numeric" });
}

function Fact({ label, value }: { label: string; value: string }) {
  return (
    <>
      <dt className="text-muted">{label}</dt>
      <dd className="text-text">{value}</dd>
    </>
  );
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="mt-6">
      <h2 className="font-heading text-h2 leading-heading">{title}</h2>
      <div className="mt-2">{children}</div>
    </section>
  );
}

function ProgressBar({ closed, total }: { closed: number; total: number }) {
  return (
    <div className="mt-2 h-1.5 w-full max-w-xl overflow-hidden rounded-full bg-border" aria-hidden="true">
      <div className="h-full bg-text" style={{ width: `${total ? Math.round((closed / total) * 100) : 0}%` }} />
    </div>
  );
}

export function Issue({ id }: { id: string }) {
  const query = useIssue(id);
  const listQuery = useIssues();
  const navigate = useNavigate();
  const drawerId = useUiStore((s) => s.drawerId);
  const setDrawerId = useUiStore((s) => s.setDrawerId);

  const issues: IssueType[] = useMemo(() => listQuery.data ?? [], [listQuery.data]);
  const byId = useMemo(() => new Map(issues.map((i) => [i.id, i])), [issues]);
  const issue = query.data;

  function goBack() {
    // Only walk history when it came from inside the board: a deep
    // link opened from elsewhere must not send the guest away.
    const sameOrigin = typeof window !== "undefined" && typeof document !== "undefined"
      && document.referrer.startsWith(window.location.origin);
    if (typeof window !== "undefined" && window.history.length > 1 && sameOrigin) window.history.back();
    else void navigate({ to: "/" });
  }

  if (!issue) {
    if (query.isPending || listQuery.isPending) {
      return <main className="mx-auto max-w-4xl px-4 py-6"><LoadingSkeleton label="Loading issue…" /></main>;
    }
    const error = query.isError ? query.error : listQuery.isError ? listQuery.error : undefined;
    const message = error !== undefined
      ? issueShowFailureMessage(error instanceof ApiError ? error.status : undefined, id)
      : `Issue not found: ${id}`;
    return (
      <main className="mx-auto max-w-4xl px-4 py-6">
        <h1 className="font-heading text-h1 leading-heading">Task</h1>
        <p role="alert" className="mt-4">{message}</p>
        <div className="mt-4 flex gap-2">
          <Button type="button" variant="outline" onClick={() => { void query.refetch(); void listQuery.refetch(); }}>Retry</Button>
          <Button type="button" variant="outline" onClick={goBack}>Back</Button>
        </div>
      </main>
    );
  }

  const type = issue.issue_type ?? issue.type;
  const isGate = type === "gate" || (Array.isArray(issue.labels) && issue.labels.some((l) => l === "needs-human" || l === "human"));
  const ancestors = [...ancestorChain(issue, byId)].reverse();
  const { blockers, dependents } = issueDependencies(issue, issues);
  const children = childrenOf(issue.id, issues);
  const { closeReason } = drawerFields(issue);
  const facts: Array<[string, string]> = [];
  if (present(issue.id)) facts.push(["ID", String(issue.id)]);
  if (present(type)) facts.push(["Type", typeLabel(type) ?? String(type)]);
  if (present(issue.status)) facts.push(["Status", displayStatus(effectiveStatus(issue, byId))]);
  if (present(issue.priority)) facts.push(["Priority", priorityLabel(issue.priority)]);
  if (present(issue.assignee ?? issue.owner)) facts.push(["Assignee", String(issue.assignee ?? issue.owner)]);
  if (Array.isArray(issue.labels) && issue.labels.length) facts.push(["Labels", issue.labels.join(", ")]);
  if (present((issue as { created_at?: unknown }).created_at)) facts.push(["Created", formatAbsoluteDate((issue as { created_at?: unknown }).created_at)]);
  if (present((issue as { updated_at?: unknown }).updated_at)) facts.push(["Updated", formatAbsoluteDate((issue as { updated_at?: unknown }).updated_at)]);
  if (present((issue as { started_at?: unknown }).started_at)) facts.push(["Started", formatAbsoluteDate((issue as { started_at?: unknown }).started_at)]);
  if (present((issue as { closed_at?: unknown }).closed_at)) facts.push(["Closed", formatAbsoluteDate((issue as { closed_at?: unknown }).closed_at)]);

  return (
    <main className="mx-auto max-w-4xl px-4 py-6">
      {ancestors.length ? (
        <nav aria-label="Breadcrumb" className="flex flex-wrap items-baseline gap-2">
        {ancestors.map((ancestor, i) => (
          <span key={ancestor.id} className="flex items-baseline gap-2">
            {i > 0 ? <span aria-hidden="true">/</span> : null}
            <Link to="/issue/$id" params={{ id: ancestor.id }} className="min-h-11 py-2 text-accent-text underline">
              {ancestor.title ?? ancestor.id}
            </Link>
          </span>
        ))}
        <span aria-hidden="true">/</span>
        <span aria-current="page">{issue.title ?? String(issue.id)}</span>
        </nav>
      ) : null}

      <h1 className="mt-4 font-heading text-h1 leading-heading">{issue.title ?? String(issue.id)}</h1>

      <div className="mt-4 flex justify-start gap-2">
        <Button type="button" className="justify-self-start" onClick={() => setDrawerId(issue.id)}>Edit</Button>
        <Button type="button" variant="outline" onClick={goBack}>Back</Button>
      </div>

      {isGate ? (
        <p className="mt-4 rounded-md border border-warn bg-surface p-3 text-small">
          This needs a human decision in a factory run — an automated build session that pauses for a person. The board shows it; it cannot decide it. Ask the operator to decide it in the factory run; flagging it here does not pause the build.
        </p>
      ) : null}

      {facts.length ? (
        <dl className="mt-6 grid max-w-xl grid-cols-[auto_1fr] gap-x-4 gap-y-2">
          {facts.map(([label, value]) => <Fact key={label} label={label} value={value} />)}
        </dl>
      ) : null}

      {type === "epic" ? (() => {
        const progress = epicDescendantProgress(issue.id, issues);
        return (
          <div className="mt-4">
            <p>{progress.closed}/{progress.total} descendants closed</p>
            {progress.total > 0 ? <ProgressBar closed={progress.closed} total={progress.total} /> : null}
          </div>
        );
      })() : null}

      {present(issue.description) ? (
        <Section title="Description"><Markdown text={String(issue.description)} /></Section>
      ) : null}
      {present(issue.notes) ? (
        <Section title="Notes"><Markdown text={String(issue.notes)} /></Section>
      ) : null}

      {blockers.length ? (
        <Section title="Blockers">
          <ul className="space-y-1">
            {blockers.map((entry) => (
              <li key={`${entry.id}:${entry.kind}`}>
                <Link to="/issue/$id" params={{ id: entry.id }} className="text-accent-text underline">
                  {present(entry.title) ? `${entry.title} (${entry.id})` : entry.id}
                </Link>
                <span> · {depKindLabel(entry.kind)}</span>
              </li>
            ))}
          </ul>
        </Section>
      ) : null}

      {dependents.length ? (
        <Section title="Dependents">
          <ul className="space-y-1">
            {dependents.map((entry) => (
              <li key={`${entry.id}:${entry.kind}`}>
                <Link to="/issue/$id" params={{ id: entry.id }} className="text-accent-text underline">
                  {present(entry.title) ? `${entry.title} (${entry.id})` : entry.id}
                </Link>
                <span> · {present(entry.status) ? displayStatus(entry.status) : depKindLabel(entry.kind)}</span>
              </li>
            ))}
          </ul>
        </Section>
      ) : null}

      {children.length ? (
        <Section title="Children">
          <div className="space-y-2">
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
        </Section>
      ) : null}

      {present(closeReason) ? (
        <Section title="Close reason"><p className="leading-body [text-wrap:pretty]">{String(closeReason)}</p></Section>
      ) : null}

      <Drawer issue={drawerId ? (byId.get(drawerId) ?? issue) : undefined} open={Boolean(drawerId)} onOpenChange={(open) => { if (!open) setDrawerId(null); }} allIssues={issues} />
    </main>
  );
}
