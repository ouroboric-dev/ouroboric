import { useState, type FormEvent } from "react";
import { useNavigate } from "@tanstack/react-router";
import { useCreateIssue } from "../api/hooks";
import { ApiError, isSignInNeeded } from "../api/client";
import type { CreateBody } from "../api/client";
import { priorityLabel, typeLabel } from "../model/model";
import { Button } from "./ui/button";
import { Dialog, DialogContent, DialogTitle } from "./ui/dialog";
import { Input } from "./ui/input";
import { Label } from "./ui/label";

export interface NewIssueValues {
  title?: string;
  description?: string;
  type?: string;
  priority?: string;
  labels?: string;
  assignee?: string;
  notes?: string;
}

/** Port of vanilla `createBody` (board/ui/js/page.js): trim the title,
 * omit empty optionals, convert a numeric priority to Number, split
 * labels on commas. A non-numeric priority passes through unchanged. */
export function createBody(values: NewIssueValues): CreateBody | Record<string, never> {
  const title = typeof values?.title === "string" ? values.title.trim() : "";
  if (!title) return {};
  const body: CreateBody = { title };
  if (typeof values.description === "string" && values.description.trim()) body.description = values.description;
  if (values.type) body.type = values.type;
  if (values.priority !== undefined && values.priority !== "") {
    body.priority = /^-?\d+$/.test(String(values.priority).trim())
      ? Number(String(values.priority).trim())
      : values.priority;
  }
  if (typeof values.labels === "string" && values.labels.trim()) {
    const labels = values.labels.split(",").map((label) => label.trim()).filter(Boolean);
    if (labels.length) body.labels = labels;
  }
  if (typeof values.assignee === "string" && values.assignee.trim()) body.assignee = values.assignee;
  if (typeof values.notes === "string" && values.notes.trim()) body.notes = values.notes;
  return body;
}

const TYPES = ["task", "bug", "feature", "epic", "chore", "decision", "spike", "gate", "story"];

export interface NewIssueFormProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
}

export function NewIssueForm({ open, onOpenChange }: NewIssueFormProps) {
  const navigate = useNavigate();
  const create = useCreateIssue();
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [type, setType] = useState("");
  const [priority, setPriority] = useState("");
  const [labels, setLabels] = useState("");
  const [assignee, setAssignee] = useState("");
  const [notes, setNotes] = useState("");
  const [titleError, setTitleError] = useState(false);
  const [pendingMessage, setPendingMessage] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  function reset() {
    setTitle("");
    setDescription("");
    setType("");
    setPriority("");
    setLabels("");
    setAssignee("");
    setNotes("");
    setTitleError(false);
    setPendingMessage(null);
    setError(null);
  }

  function handleSubmit(event: FormEvent) {
    event.preventDefault();
    const payload = createBody({ title, description, type, priority, labels, assignee, notes });
    if (!("title" in payload)) {
      setTitleError(true);
      document.getElementById("new-title")?.focus();
      return;
    }
    setTitleError(false);
    setPendingMessage(null);
    setError(null);
    create.mutate(payload as CreateBody, {
      onSuccess: (result) => {
        reset();
        onOpenChange(false);
        const id = (result as { id?: unknown } | null)?.id;
        if (typeof id === "string" && id) void navigate({ to: "/issue/$id", params: { id } });
      },
      onError: (err) => {
        if (isSignInNeeded(err)) {
          setPendingMessage("Sign in with GitHub to make changes. Your change is saved and will retry after sign-in.");
        } else if (err instanceof ApiError && err.status === 422) {
          setError(err.message || "The tracker rejected this issue.");
        } else if (err instanceof ApiError && err.status >= 500) {
          setError("The tracker returned an error. Try again.");
        } else if (err instanceof ApiError) {
          setError(err.message || "The tracker rejected this issue.");
        } else {
          setError("The tracker could not be reached. Try again.");
        }
      },
    });
  }

  if (!open) return null;

  return (
    <Dialog open={open} onOpenChange={(next) => { if (!next) reset(); onOpenChange(next); }}>
      <DialogContent aria-label="New issue">
        <DialogTitle>New issue</DialogTitle>
        <form onSubmit={handleSubmit} className="space-y-3">
          <div className="flex flex-col gap-1">
            <Label htmlFor="new-title">Title</Label>
            <Input
              id="new-title"
              value={title}
              onChange={(e) => { setTitle(e.target.value); setTitleError(false); }}
              aria-invalid={titleError || undefined}
              aria-describedby={titleError ? "new-title-error" : undefined}
            />
            {titleError ? <p id="new-title-error" className="text-small text-crit">A title is required.</p> : null}
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="new-description">Description</Label>
            <textarea
              id="new-description"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              className="min-h-24 rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg"
            />
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="new-type">Type</Label>
            <select
              id="new-type"
              value={type}
              onChange={(e) => setType(e.target.value)}
              className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg"
            >
              <option value="">Choose type (optional)</option>
              {TYPES.map((t) => <option key={t} value={t}>{typeLabel(t)}</option>)}
            </select>
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="new-priority">Priority</Label>
            <select
              id="new-priority"
              value={priority}
              onChange={(e) => setPriority(e.target.value)}
              className="min-h-11 min-w-0 max-w-full rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg"
            >
              <option value="">Choose priority (optional)</option>
              {[0, 1, 2, 3, 4].map((p) => <option key={p} value={String(p)}>{priorityLabel(p)}</option>)}
            </select>
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="new-labels">Labels</Label>
            <Input id="new-labels" value={labels} onChange={(e) => setLabels(e.target.value)} placeholder="Comma-separated labels" />
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="new-assignee">Assignee</Label>
            <Input id="new-assignee" value={assignee} onChange={(e) => setAssignee(e.target.value)} placeholder="Assignee" />
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="new-notes">Notes</Label>
            <textarea
              id="new-notes"
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              className="min-h-24 rounded-md border border-control-border bg-surface px-3 py-2 text-base text-text focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text focus-visible:ring-offset-2 focus-visible:ring-offset-bg"
            />
          </div>
          {pendingMessage ? <p role="status" className="rounded-md border border-warn bg-surface p-3 text-small">{pendingMessage}</p> : null}
          {error ? <p role="alert" className="rounded-md border border-crit bg-surface p-3 text-small">{error}</p> : null}
          <div className="flex gap-2">
            <Button type="submit" disabled={create.isPending}>Create issue</Button>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>Cancel</Button>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
}
