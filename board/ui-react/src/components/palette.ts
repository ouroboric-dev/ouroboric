import { displayStatus } from "../model/model";
import type { Issue } from "../model/types";

export type PaletteEntryKind = "view" | "issue" | "action";

export interface PaletteEntry {
  id: string;
  kind: PaletteEntryKind;
  title: string;
  subtitle?: string;
  /** Router path to navigate to for view/issue entries. */
  to?: string;
  /** Action name for action entries ("new" | "refresh"). */
  action?: "new" | "refresh";
  keywords?: string[];
}

export const VIEW_ENTRIES: PaletteEntry[] = [
  { id: "view:/epics", kind: "view", title: "Epics", to: "/epics" },
  { id: "view:/", kind: "view", title: "Board", to: "/" },
  { id: "view:/graph", kind: "view", title: "Graph", to: "/graph" },
  { id: "view:/needs-you", kind: "view", title: "Needs You", to: "/needs-you" },
];

export const ACTION_ENTRIES: PaletteEntry[] = [
  { id: "action:new", kind: "action", title: "New issue", action: "new", keywords: ["create", "add"] },
  { id: "action:refresh", kind: "action", title: "Refresh", action: "refresh", keywords: ["reload", "update"] },
];

export function issuePaletteEntries(issues: readonly Issue[] | null | undefined): PaletteEntry[] {
  return (issues ?? []).map((issue) => ({
    id: `issue:${issue.id}`,
    kind: "issue",
    title: issue.title,
    subtitle: `${issue.id} · ${displayStatus(issue.status)}`,
    to: `/issue/${issue.id}`,
    keywords: [issue.id, issue.status],
  }));
}

/** Views, then actions, then issues — actions stay reachable without
 * scrolling past every issue. */
export function paletteEntries(issues: readonly Issue[] | null | undefined): PaletteEntry[] {
  return [...VIEW_ENTRIES, ...ACTION_ENTRIES, ...issuePaletteEntries(issues)];
}

export interface PaletteGroup {
  heading: "Views" | "Actions" | "Issues";
  entries: PaletteEntry[];
}

/** Entries grouped for `Command.Group` rendering, in palette order,
 * dropping groups with no entries (e.g. Issues before data loads). */
export function groupPaletteEntries(entries: readonly PaletteEntry[]): PaletteGroup[] {
  const byKind: Record<PaletteEntryKind, PaletteEntry[]> = { view: [], action: [], issue: [] };
  for (const entry of entries) byKind[entry.kind].push(entry);
  const groups: PaletteGroup[] = [
    { heading: "Views", entries: byKind.view },
    { heading: "Actions", entries: byKind.action },
    { heading: "Issues", entries: byKind.issue },
  ];
  return groups.filter((group) => group.entries.length > 0);
}

/** Case-insensitive substring match over title, subtitle and keywords.
 * An empty (or whitespace-only) query returns every entry. */
export function filterPaletteEntries(entries: readonly PaletteEntry[], query: string): PaletteEntry[] {
  const needle = query.trim().toLowerCase();
  if (!needle) return [...entries];
  return entries.filter((entry) => {
    const haystacks = [entry.title, entry.subtitle ?? "", ...(entry.keywords ?? [])];
    return haystacks.some((value) => value.toLowerCase().includes(needle));
  });
}
