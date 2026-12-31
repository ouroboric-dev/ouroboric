// Typed shapes for raw `bd list --json` records. Only `id`, `title`
// and `status` are guaranteed; every other field is read defensively
// through the helpers in `./model`, never assumed present.

export interface Dependency {
  issue_id?: string;
  depends_on_id?: string;
  /** Show-record shape: the prerequisite's id. */
  id?: string;
  type?: string;
  dependency_type?: string;
  title?: string;
  [key: string]: unknown;
}

export interface Issue {
  id: string;
  title: string;
  status: string;
  parent?: string | null;
  priority?: number | string | null;
  issue_type?: string;
  type?: string;
  assignee?: string;
  owner?: string;
  labels?: string[];
  description?: string;
  notes?: string;
  dependencies?: Dependency[];
  close_reason?: string;
  await_type?: string;
  dependency_count?: number | string;
  dependent_count?: number | string;
  [key: string]: unknown;
}

export type ById = Map<string, Issue> | Record<string, Issue>;

export type IssueInput = Issue & {
  id?: string;
  title?: string;
  status?: string;
};
