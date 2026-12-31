import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { RouterProvider } from "@tanstack/react-router";
import { router } from "./router";
import { applySavedTheme } from "./theme";
import "./index.css";

/** Hash deep links from the vanilla build (#/issue/<id>) land on the path route. */
export function redirectHashDeepLink(): void {
  const hash = window.location.hash;
  if (hash.startsWith("#/issue/")) {
    const id = decodeURIComponent(hash.slice("#/issue/".length));
    if (id) {
      window.history.replaceState(null, "", `/issue/${id}`);
    }
  }
}

redirectHashDeepLink();
applySavedTheme();

const queryClient = new QueryClient();

const rootElement = document.getElementById("root");
if (!rootElement) {
  throw new Error("No #root element to render into");
}

createRoot(rootElement).render(
  <StrictMode>
    <QueryClientProvider client={queryClient}>
      <RouterProvider router={router} />
    </QueryClientProvider>
  </StrictMode>,
);
