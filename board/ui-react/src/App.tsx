import { lazy, Suspense } from "react";
import { Shell } from "./components/Shell";
import { LoadingSkeleton } from "./components/LoadingSkeleton";

// Each view ships as its own chunk; the shell stays eager so the
// header, nav and palette are ready on first paint.
const Board = lazy(() => import("./views/Board").then((m) => ({ default: m.Board })));
const Epics = lazy(() => import("./views/Epics").then((m) => ({ default: m.Epics })));
const EpicsTree = lazy(() => import("./views/Epics").then((m) => ({ default: m.EpicsTree })));
const Graph = lazy(() => import("./views/Graph").then((m) => ({ default: m.Graph })));
const Issue = lazy(() => import("./views/Issue").then((m) => ({ default: m.Issue })));
const NeedsYou = lazy(() => import("./views/NeedsYou").then((m) => ({ default: m.NeedsYou })));

function RootLayout() {
  return <Shell />;
}

export function BoardPage() {
  return (
    <Suspense fallback={<LoadingSkeleton />}>
      <Board />
    </Suspense>
  );
}

export function EpicsPage() {
  return (
    <Suspense fallback={<LoadingSkeleton />}>
      <Epics />
    </Suspense>
  );
}

export function EpicsTreePage({ id }: { id: string }) {
  return (
    <Suspense fallback={<LoadingSkeleton />}>
      <EpicsTree id={id} />
    </Suspense>
  );
}

export function GraphPage() {
  return (
    <Suspense fallback={<LoadingSkeleton />}>
      <Graph />
    </Suspense>
  );
}

export function NeedsYouPage() {
  return (
    <Suspense fallback={<LoadingSkeleton />}>
      <NeedsYou />
    </Suspense>
  );
}

export function IssuePage({ id }: { id: string }) {
  return (
    <Suspense fallback={<LoadingSkeleton />}>
      <Issue id={id} />
    </Suspense>
  );
}

export { RootLayout };
