import { useEffect, useRef, useState } from "react";
import { Command } from "cmdk";
import { useNavigate } from "@tanstack/react-router";
import { useIssues } from "../api/hooks";
import { filterPaletteEntries, groupPaletteEntries, paletteEntries, type PaletteEntry } from "./palette";
import { useUiStore } from "../store/ui";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogTitle,
} from "./ui/dialog";

export function isTypingTarget(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  const tag = target.tagName;
  return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || target.isContentEditable;
}

interface CommandPaletteProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onNewIssue?: () => void;
  onRefresh?: () => void;
}

/** cmdk palette over issues (title / id / status), view jumps and the
 * New / Refresh actions. Opened by Ctrl/⌘+K and `/`. */
export function CommandPalette({ open, onOpenChange, onNewIssue, onRefresh }: CommandPaletteProps) {
  const navigate = useNavigate();
  const issuesQuery = useIssues();
  const [query, setQuery] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);
  const openRef = useRef(open);
  openRef.current = open;

  const setDrawerId = useUiStore((s) => s.setDrawerId);

  useEffect(() => {
    if (open) {
      // Clear any drawer opened in the previous view: drawer state lives
      // in the store, so this unmounts it instead of leaking it here.
      setDrawerId(null);
      setQuery("");
      inputRef.current?.focus();
    }
    // Only on open: re-running on unrelated state changes would steal
    // focus from the user mid-typing.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  useEffect(() => {
    function onKeyDown(event: KeyboardEvent) {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        onOpenChange(!openRef.current);
      }
      if (event.key === "/" && !isTypingTarget(event.target)) {
        event.preventDefault();
        onOpenChange(true);
      }
    }
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, [onOpenChange]);

  const groups = groupPaletteEntries(filterPaletteEntries(paletteEntries(issuesQuery.data), query));

  function select(entry: PaletteEntry) {
    onOpenChange(false);
    if (entry.action === "new") {
      onNewIssue?.();
      return;
    }
    if (entry.action === "refresh") {
      if (onRefresh) void onRefresh();
      else void issuesQuery.refetch();
      return;
    }
    if (entry.to) void navigate({ to: entry.to });
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="top-[15%] -translate-y-0 p-0" aria-describedby="command-palette-description">
        <DialogTitle className="sr-only">Command palette</DialogTitle>
        <DialogDescription id="command-palette-description" className="sr-only">
          Search issues by title or ID, jump between views, or start a new issue.
        </DialogDescription>
        <Command shouldFilter={false} loop>
          <div className="flex items-center border-b border-border px-3">
            <Command.Input
              ref={inputRef}
              value={query}
              onValueChange={setQuery}
              placeholder="Search issues, views, actions…"
              aria-label="Search issues, views, actions"
              className="h-12 flex-1 bg-transparent text-base outline-none placeholder:text-muted"
            />
          </div>
          <Command.List className="max-h-80 overflow-y-auto p-2">
            <Command.Empty>No results found.</Command.Empty>
            {groups.map((group) => (
              <Command.Group key={group.heading} heading={group.heading} className="[&_[cmdk-group-heading]]:px-3 [&_[cmdk-group-heading]]:pb-1 [&_[cmdk-group-heading]]:pt-2 [&_[cmdk-group-heading]]:text-small [&_[cmdk-group-heading]]:text-muted">
                {group.entries.map((entry) => (
                  <Command.Item
                    key={entry.id}
                    value={entry.id}
                    onSelect={() => select(entry)}
                    className="flex cursor-pointer flex-col gap-0.5 rounded-md px-3 py-2.5 outline-none aria-selected:bg-surface"
                  >
                    <span className="text-sm font-medium text-text">{entry.title}</span>
                    {entry.subtitle ? <span className="text-small text-muted">{entry.subtitle}</span> : null}
                  </Command.Item>
                ))}
              </Command.Group>
            ))}
          </Command.List>
        </Command>
      </DialogContent>
    </Dialog>
  );
}
