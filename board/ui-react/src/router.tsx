import {
  createRootRoute,
  createRoute,
  createRouter,
  redirect,
} from "@tanstack/react-router";
import {
  BoardPage,
  EpicsPage,
  GraphPage,
  IssuePage,
  NeedsYouPage,
  RootLayout,
} from "./App";
import { EpicsTree } from "./views/Epics";

const rootRoute = createRootRoute({
  component: RootLayout,
});

const boardRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/",
  component: BoardPage,
});

const epicsRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/epics",
  component: EpicsPage,
});

const epicsTreeRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/epics/$id",
  component: function EpicsTreeRoute() {
    const { id } = epicsTreeRoute.useParams();
    return <EpicsTree id={id} />;
  },
});

const graphRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/graph",
  component: GraphPage,
});

const needsYouRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/needs-you",
  component: NeedsYouPage,
});

const issueRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/issue/$id",
  component: function IssueRoute() {
    const { id } = issueRoute.useParams();
    return <IssuePage id={id} />;
  },
});

// Catch-all: hash deep links and stray paths fall through to the board
// rather than a blank page; /issue/<id> is served by issueRoute above.
const catchAllRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "$",
  beforeLoad: () => {
    throw redirect({ to: "/" });
  },
});

const routeTree = rootRoute.addChildren([
  boardRoute,
  epicsRoute,
  epicsTreeRoute,
  graphRoute,
  needsYouRoute,
  issueRoute,
  catchAllRoute,
]);

export const router = createRouter({ routeTree });

declare module "@tanstack/react-router" {
  interface Register {
    router: typeof router;
  }
}
