import { Shell } from "./components/Shell";
import { Board } from "./views/Board";
import { Epics } from "./views/Epics";
import { Graph } from "./views/Graph";
import { Issue } from "./views/Issue";
import { NeedsYou } from "./views/NeedsYou";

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
  return <Graph />;
}

export function NeedsYouPage() {
  return <NeedsYou />;
}

export function IssuePage({ id }: { id: string }) {
  return <Issue id={id} />;
}

export { RootLayout };
