import { Shell } from "./components/Shell";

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
