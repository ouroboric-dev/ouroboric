import { Link, Outlet } from "@tanstack/react-router";

function Placeholder({ title, body }: { title: string; body: string }) {
  return (
    <main className="mx-auto max-w-4xl px-4 py-8">
      <h1 className="font-heading text-h1 leading-heading">{title}</h1>
      <p className="mt-2 text-muted">{body}</p>
    </main>
  );
}

function RootLayout() {
  return (
    <div className="min-h-screen bg-bg font-body text-text">
      <a
        href="#main"
        className="sr-only focus:not-sr-only focus:absolute focus:left-4 focus:top-4 focus:z-10 focus:bg-surface focus:px-3 focus:py-2"
      >
        Skip to content
      </a>
      <header className="flex items-center gap-6 border-b border-border px-4 py-3">
        <Link to="/" aria-label="Board home">
          <img
            className="logo logo-light"
            src="/logo/ouroboric-logo-horizontal.svg"
            alt="Ouroboric"
          />
          <img
            className="logo logo-dark"
            src="/logo/ouroboric-logo-horizontal-dark.svg"
            alt=""
            aria-hidden="true"
          />
        </Link>
        <nav aria-label="Views" className="flex gap-4">
          <Link to="/epics" className="[&.active]:font-bold" activeProps={{ className: "font-bold" }}>
            Epics
          </Link>
          <Link to="/" className="[&.active]:font-bold" activeProps={{ className: "font-bold" }}>
            Board
          </Link>
          <Link to="/graph" className="[&.active]:font-bold" activeProps={{ className: "font-bold" }}>
            Graph
          </Link>
          <Link to="/needs-you" className="[&.active]:font-bold" activeProps={{ className: "font-bold" }}>
            Needs You
          </Link>
        </nav>
      </header>
      <div id="main">
        <Outlet />
      </div>
    </div>
  );
}

export function BoardPage() {
  return <Placeholder title="Board" body="Board placeholder — the board view lands in a later task." />;
}

export function EpicsPage() {
  return <Placeholder title="Epics" body="Epics placeholder — the epics view lands in a later task." />;
}

export function GraphPage() {
  return <Placeholder title="Graph" body="Graph placeholder — the graph view lands in a later task." />;
}

export function NeedsYouPage() {
  return (
    <Placeholder title="Needs You" body="Needs You placeholder — the needs-you view lands in a later task." />
  );
}

export function IssuePage({ id }: { id: string }) {
  return (
    <Placeholder
      title={`Issue ${id}`}
      body={`Task record placeholder for ${id} — the record page lands in a later task.`}
    />
  );
}

export { RootLayout };
