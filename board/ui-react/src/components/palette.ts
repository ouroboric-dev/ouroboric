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

/** Views first, then issues, then actions — the palette's group order. */
export function paletteEntries(issues: readonly Issue[] | null | undefined): PaletteEntry[] {
  return [...VIEW_ENTRIES, ...issuePaletteEntries(issues), ...ACTION_ENTRIES];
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
