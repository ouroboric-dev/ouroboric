import { useEffect, useState, type ReactNode } from "react";
import { Link, Outlet, useNavigate } from "@tanstack/react-router";
import { Info, Moon, Plus, RefreshCw, Search, Sun } from "lucide-react";
import { useIssues } from "../api/hooks";
import { needsYou } from "../model/model";
import { applyTheme, chooseTheme, savedTheme } from "../theme";
import { Badge } from "./ui/badge";
import { Button } from "./ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "./ui/dialog";
import { CommandPalette } from "./CommandPalette";
import { NewIssueForm } from "./NewIssueForm";
import { PendingBanner } from "./PendingBanner";

export const NAV_ITEMS = [
  { key: "epics", label: "Epics", to: "/epics", shortcut: "1" },
  { key: "board", label: "Board", to: "/", shortcut: "2" },
  { key: "graph", label: "Graph", to: "/graph", shortcut: "3" },
  { key: "needs-you", label: "Needs You", to: "/needs-you", shortcut: "4" },
] as const;

export function formatUpdatedAt(timestamp: number | undefined): string {
  if (!timestamp) return "";
  return `Updated ${new Date(timestamp).toLocaleTimeString([], {
    hour: "2-digit",
    minute: "2-digit",
  })}`;
}

function systemDark(): boolean {
  return (
    typeof globalThis.matchMedia === "function" &&
    globalThis.matchMedia("(prefers-color-scheme: dark)").matches
  );
}

function toggleTheme(): void {
  const saved = savedTheme();
  if (saved === "light") chooseTheme("dark");
  else if (saved === "dark") chooseTheme("system");
  else chooseTheme(systemDark() ? "light" : "dark");
  applyTheme(savedTheme());
}

function isDarkTheme(mode: ReturnType<typeof savedTheme>): boolean {
  return mode === "dark" || (mode === "system" && systemDark());
}

interface ShellProps {
  children?: ReactNode;
}

export function Shell({ children }: ShellProps) {
  const navigate = useNavigate();
  const issuesQuery = useIssues();
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [aboutOpen, setAboutOpen] = useState(false);
  const [newIssueOpen, setNewIssueOpen] = useState(false);
  const [themeMode, setThemeMode] = useState<ReturnType<typeof savedTheme>>(() => savedTheme());

  const handleToggleTheme = () => {
    toggleTheme();
    setThemeMode(savedTheme());
  };

  const needsYouCount = issuesQuery.data
    ? (() => {
        const byId = new Map(issuesQuery.data.map((issue) => [issue.id, issue]));
        const result = needsYou(issuesQuery.data, byId);
        return result.gates.length + result.flagged.length;
      })()
    : 0;

  const handleRefresh = () => {
    void issuesQuery.refetch();
  };

  return (
    <div className="min-h-screen bg-bg font-body text-text">
      <a
        href="#main"
        className="sr-only focus:not-sr-only focus:absolute focus:left-4 focus:top-4 focus:z-50 focus:bg-surface focus:px-3 focus:py-2"
      >
        Skip to content
      </a>

      <header className="flex flex-wrap items-center gap-2 border-b border-border px-3 py-2 sm:gap-4 sm:px-4 sm:py-3">
        <Link to="/" aria-label="Board home" className="flex shrink-0">
          <img className="logo logo-light" src="/logo/ouroboric-logo-horizontal.svg" alt="Ouroboric" />
          <img
            className="logo logo-dark"
            src="/logo/ouroboric-logo-horizontal-dark.svg"
            alt=""
            aria-hidden="true"
          />
        </Link>

        <Button
          type="button"
          variant="outline"
          className="min-w-0 flex-1 justify-start text-muted sm:flex-none sm:min-w-56 sm:max-w-full"
          onClick={() => setPaletteOpen(true)}
          aria-label="Jump to issue (Ctrl K or slash)"
        >
          <Search aria-hidden="true" className="shrink-0" /> <span className="min-w-0 truncate">Jump to issue…</span> <kbd className="shrink-0 rounded border border-border bg-bg px-1 py-0.5 font-mono text-small text-muted">Ctrl K</kbd>
        </Button>

        <div className="ml-auto flex w-full flex-wrap items-center gap-1 sm:w-auto sm:gap-2">
          <span className="hidden text-sm text-muted min-[960px]:inline" aria-live="polite">
            {issuesQuery.isFetching ? "Updating…" : formatUpdatedAt(issuesQuery.dataUpdatedAt)}
          </span>
          <Dialog open={aboutOpen} onOpenChange={setAboutOpen}>
            <DialogTrigger asChild>
              <Button type="button" variant="outline" aria-label="About">
                <Info aria-hidden="true" /> <span>About</span>
              </Button>
            </DialogTrigger>
            <DialogContent aria-label="About this board">
              <DialogHeader>
                <DialogTitle>About this board</DialogTitle>
              </DialogHeader>
              <DialogDescription className="text-base leading-relaxed text-text">
                <p>The company tracker. Anyone can read everything. Changes need a signed-in
                browser session: a write made while signed out is stored as a pending change
                and surfaces through the pending banner, to retry after sign-in.</p>
                <p><strong>Statuses:</strong> Backlog (deferred), Pinned, Ready (open, not blocked),
                Blocked (derived from open blockers — never a drop target), In progress, In review,
                Done (closed). <strong>Priorities:</strong> P0 urgent through P4 lowest.</p>
                <p><strong>Needs You</strong> lists gates — build pauses that need a person — and
                issues flagged <code>needs-human</code> or <code>human</code>. Decisions happen in
                the factory run, an automated build session that pauses for a person; the board
                shows gates, it cannot decide them.</p>
              </DialogDescription>
            </DialogContent>
          </Dialog>
          <Button type="button" variant="outline" aria-label="Refresh" onClick={handleRefresh} disabled={issuesQuery.isFetching}>
            <RefreshCw aria-hidden="true" /> <span>Refresh</span>
          </Button>
          <Button type="button" onClick={() => setNewIssueOpen(true)}>
            <Plus aria-hidden="true" /> New
          </Button>
          <Button
            type="button"
            variant="ghost"
            size="icon"
            onClick={handleToggleTheme}
            aria-label="Toggle theme"
            title="Toggle theme"
          >
            {isDarkTheme(themeMode) ? (
              <Sun aria-hidden="true" />
            ) : (
              <Moon aria-hidden="true" />
            )}
          </Button>
        </div>
      </header>

      <p className="px-4 pt-2 text-small text-muted min-[960px]:hidden" aria-live="polite">
        {issuesQuery.isFetching ? "Updating…" : formatUpdatedAt(issuesQuery.dataUpdatedAt)}
      </p>

      <div className="flex flex-col min-[960px]:flex-row">
        <aside className="w-full shrink-0 border-b border-border px-3 py-2 min-[960px]:w-48 min-[960px]:border-b-0 min-[960px]:border-r min-[960px]:py-4">
          <nav aria-label="Views" className="flex flex-row gap-1 overflow-x-auto min-[960px]:flex-col min-[960px]:overflow-visible">
            {NAV_ITEMS.map((item) => (
              <Link
                key={item.key}
                to={item.to}
                aria-keyshortcuts={item.shortcut}
                className="flex min-h-11 shrink-0 items-center gap-2 whitespace-nowrap rounded-md px-3 py-2 text-sm text-text hover:bg-surface"
                activeProps={{ "aria-current": "page", className: "flex min-h-11 shrink-0 items-center gap-2 whitespace-nowrap rounded-md px-3 py-2 text-sm font-bold bg-surface text-text" }}
              >
                {item.label}
                <kbd className="ml-auto rounded border border-border bg-bg px-1 py-0.5 font-mono text-small text-muted">{item.shortcut}</kbd>
                {item.key === "needs-you" && needsYouCount > 0 ? (
                  <Badge variant="warning" aria-label={`${needsYouCount} items need you`}>
                    {needsYouCount}
                  </Badge>
                ) : null}
              </Link>
            ))}
          </nav>
        </aside>

        <div id="main" tabIndex={-1} className="min-w-0 flex-1 outline-none">
          <PendingBanner />
          {children ?? <Outlet />}
          <footer className="border-t border-border px-4 py-4 text-sm text-muted">
            <details>
              <summary className="cursor-pointer text-text">Keyboard shortcuts</summary>
            <p className="mt-2">
              Keyboard: <kbd>1</kbd> Epics · <kbd>2</kbd> Board · <kbd>3</kbd> Graph · <kbd>4</kbd>{" "}
              Needs You · <kbd>/</kbd> search (try an ID) · <kbd>n</kbd> new issue · <kbd>r</kbd>{" "}
              refresh · <kbd>t</kbd> theme · <kbd>Esc</kbd> close. Drag cards, or press Enter on a
              card to move or edit it. Graph: arrow keys pan, <kbd>+</kbd>/<kbd>−</kbd> zoom,{" "}
              <kbd>0</kbd> fit.
            </p>
            </details>
          </footer>
        </div>
      </div>

      <CommandPalette open={paletteOpen} onOpenChange={setPaletteOpen} onNewIssue={() => setNewIssueOpen(true)} onRefresh={handleRefresh} />

      <NewIssueForm open={newIssueOpen} onOpenChange={setNewIssueOpen} />

      <KeyboardShortcuts
        onNavigate={(to) => void navigate({ to })}
        onNewIssue={() => setNewIssueOpen(true)}
        onRefresh={handleRefresh}
        onToggleTheme={handleToggleTheme}
        onOpenPalette={() => setPaletteOpen(true)}
      />
    </div>
  );
}

function KeyboardShortcuts(props: {
  onNavigate: (to: string) => void;
  onNewIssue: () => void;
  onRefresh: () => void;
  onToggleTheme: () => void;
  onOpenPalette: () => void;
}) {
  // Digit / single-letter shortcuts, in the same order as the sidebar
  // and the footer legend. Ignored while typing or with modifiers.
  const { onNavigate, onNewIssue, onRefresh, onToggleTheme, onOpenPalette } = props;
  useEffect(() => {
    function onKeyDown(event: KeyboardEvent) {
      if (event.metaKey || event.ctrlKey || event.altKey) return;
      const target = event.target as HTMLElement | null;
      if (target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT" || target.isContentEditable)) return;
      const nav = NAV_ITEMS.find((item) => item.shortcut === event.key);
      if (nav) {
        event.preventDefault();
        onNavigate(nav.to);
      } else if (event.key === "n") {
        onNewIssue();
      } else if (event.key === "r") {
        onRefresh();
      } else if (event.key === "t") {
        onToggleTheme();
      } else if (event.key === "/") {
        event.preventDefault();
        onOpenPalette();
      }
    }
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, [onNavigate, onNewIssue, onRefresh, onToggleTheme, onOpenPalette]);
  return null;
}
