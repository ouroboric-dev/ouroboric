import { Shell } from "./components/Shell";
import { Board } from "./views/Board";
import { Epics } from "./views/Epics";
import { Issue } from "./views/Issue";

function Placeholder({ title, body }: { title: string; body: string }) {
  return (
    <main className="mx-auto max-w-4xl px-4 py-8">
      <h1 className="font-heading text-h1 leading-heading">{title}</h1>
      <p className="mt-2 text-muted">{body}</p>
    </main>
  );
}

function RootLayout() {
  return <Shell />;
}

export function BoardPage() {
  return <Board />;
}

export function EpicsPage() {
  return <Epics />;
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
  return <Issue id={id} />;
}

export { RootLayout };
