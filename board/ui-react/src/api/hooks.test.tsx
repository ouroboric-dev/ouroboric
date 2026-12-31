import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { renderHook, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { ReactNode } from "react";
import { useCloseIssue, useCreateIssue, useIssue, useIssues, useUpdateIssue } from "./hooks";
import { ApiError } from "./client";

function wrapper(client: QueryClient) {
  return function Wrapper({ children }: { children: ReactNode }) {
    return <QueryClientProvider client={client}>{children}</QueryClientProvider>;
  };
}
function makeClient() {
  return new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
}
function jsonResponse(status: number, body: unknown) {
  return { status, ok: status >= 200 && status < 300, async text() { return JSON.stringify(body); } };
}
const issues = [
  { id: "ou-1", title: "One", status: "open" },
  { id: "ou-2", title: "Two", status: "ready" },
];

beforeEach(() => { localStorage.clear(); });
afterEach(() => { vi.unstubAllGlobals(); });

describe("useIssues", () => {
  it("fetches one unfiltered GET /api/issues", async () => {
    const fetchMock = vi.fn(async (_url: string, _init?: unknown) => jsonResponse(200, issues));
    vi.stubGlobal("fetch", fetchMock);
    const { result } = renderHook(() => useIssues(), { wrapper: wrapper(makeClient()) });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(result.current.data).toEqual(issues);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect((fetchMock.mock.calls as unknown as Array<[string, unknown]>)[0][0]).toBe("/api/issues");
    expect((fetchMock.mock.calls as unknown as Array<[string, unknown]>)[0][1]).toMatchObject({ method: "GET" });
  });
});

describe("useIssue", () => {
  it("serves from the shared list without a show fetch", async () => {
    const fetchMock = vi.fn(async (_url: string, _init?: unknown) => jsonResponse(200, issues));
    vi.stubGlobal("fetch", fetchMock);
    const client = makeClient();
    const { result } = renderHook(() => useIssue("ou-2"), { wrapper: wrapper(client) });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(result.current.data).toEqual(issues[1]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect((fetchMock.mock.calls as unknown as Array<[string, unknown]>)[0][0]).toBe("/api/issues");
  });
  it("falls back to show once when the id is not in the list", async () => {
    const fetchMock = vi.fn(async (url: string) => url === "/api/issues" ? jsonResponse(200, issues) : jsonResponse(200, { id: "ou-9", title: "Nine", status: "open" }));
    vi.stubGlobal("fetch", fetchMock);
    const { result } = renderHook(() => useIssue("ou-9"), { wrapper: wrapper(makeClient()) });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(result.current.data).toEqual({ id: "ou-9", title: "Nine", status: "open" });
    expect((fetchMock.mock.calls as unknown as Array<[string, unknown]>).map((c) => c[0])).toEqual(["/api/issues", "/api/issues/ou-9"]);
  });
  it("does not refetch the show query on remount", async () => {
    const fetchMock = vi.fn(async (url: string) => url === "/api/issues" ? jsonResponse(200, issues) : jsonResponse(200, { id: "ou-9", title: "Nine", status: "open" }));
    vi.stubGlobal("fetch", fetchMock);
    const client = makeClient();
    const first = renderHook(() => useIssue("ou-9"), { wrapper: wrapper(client) });
    await waitFor(() => expect(first.result.current.isSuccess).toBe(true));
    expect(client.getQueryCache().find({ queryKey: ["issue", "ou-9"] })?.isStale()).toBe(false);
    first.unmount();
    const second = renderHook(() => useIssue("ou-9"), { wrapper: wrapper(client) });
    await waitFor(() => expect(second.result.current.isSuccess).toBe(true));
    // Give a stale-time-0 refetch a chance to run before asserting.
    // (The shared list query may refetch; the show query must not.)
    await new Promise((resolve) => setTimeout(resolve, 50));
    expect((fetchMock.mock.calls as unknown as Array<[string, unknown]>).filter((c) => c[0] === "/api/issues/ou-9")).toHaveLength(1);
  });
  it("returns undefined when neither list nor show has the id", async () => {
    vi.stubGlobal("fetch", vi.fn(async (_url: string) => _url === "/api/issues" ? jsonResponse(200, issues) : jsonResponse(200, [])));
    const { result } = renderHook(() => useIssue("nope"), { wrapper: wrapper(makeClient()) });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(result.current.data).toBeUndefined();
  });
});

describe("write mutations", () => {
  it("create invalidates the list on success", async () => {
    const fetchMock = vi.fn(async (_url: string, init?: { method?: string }) => init?.method === "POST" ? jsonResponse(201, { id: "ou-3", title: "New", status: "open" }) : jsonResponse(200, issues));
    vi.stubGlobal("fetch", fetchMock);
    const client = makeClient();
    const { result: listResult } = renderHook(() => useIssues(), { wrapper: wrapper(client) });
    await waitFor(() => expect(listResult.current.isSuccess).toBe(true));
    const { result } = renderHook(() => useCreateIssue(), { wrapper: wrapper(client) });
    result.current.mutate({ title: "New" });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    await waitFor(() => expect((fetchMock.mock.calls as unknown as Array<[string, { method?: string } | undefined]>).filter((c) => c[0] === "/api/issues" && c[1]?.method === "GET")).toHaveLength(2));
  });
  it("update and close invalidate the list on success", async () => {
    const fetchMock = vi.fn(async (_url: string, init?: { method?: string }) => init?.method === "GET" ? jsonResponse(200, issues) : jsonResponse(200, { id: "ou-1", status: "in_progress" }));
    vi.stubGlobal("fetch", fetchMock);
    const client = makeClient();
    const { result: listResult } = renderHook(() => useIssues(), { wrapper: wrapper(client) });
    await waitFor(() => expect(listResult.current.isSuccess).toBe(true));
    const { result: up } = renderHook(() => useUpdateIssue(), { wrapper: wrapper(client) });
    up.current.mutate({ id: "ou-1", body: { status: "in_progress" } });
    await waitFor(() => expect(up.current.isSuccess).toBe(true));
    const { result: cl } = renderHook(() => useCloseIssue(), { wrapper: wrapper(client) });
    cl.current.mutate({ id: "ou-1", reason: "done" });
    await waitFor(() => expect(cl.current.isSuccess).toBe(true));
    expect((fetchMock.mock.calls as unknown as Array<[string, { method?: string } | undefined]>).filter((c) => c[1]?.method === "GET")).toHaveLength(3);
  });
  it("update invalidates the show cache for the affected issue", async () => {
    const fetchMock = vi.fn(async (url: string, init?: { method?: string }) => {
      if (init?.method === "PATCH") return jsonResponse(200, { id: "ou-9", title: "Nine", status: "in_progress" });
      return url === "/api/issues" ? jsonResponse(200, issues) : jsonResponse(200, { id: "ou-9", title: "Nine", status: "in_progress" });
    });
    vi.stubGlobal("fetch", fetchMock);
    const client = makeClient();
    const { result: showResult } = renderHook(() => useIssue("ou-9"), { wrapper: wrapper(client) });
    await waitFor(() => expect(showResult.current.isSuccess).toBe(true));
    const showGets = () => (fetchMock.mock.calls as unknown as Array<[string, { method?: string } | undefined]>).filter((c) => c[0] === "/api/issues/ou-9" && c[1]?.method === "GET");
    expect(showGets()).toHaveLength(1);
    const { result } = renderHook(() => useUpdateIssue(), { wrapper: wrapper(client) });
    result.current.mutate({ id: "ou-9", body: { status: "in_progress" } });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    await waitFor(() => expect(showGets()).toHaveLength(2));
  });
  it("close invalidates the show cache for the affected issue", async () => {
    const fetchMock = vi.fn(async (url: string, init?: { method?: string }) => {
      if (init?.method === "POST") return jsonResponse(200, { id: "ou-9", title: "Nine", status: "closed" });
      return url === "/api/issues" ? jsonResponse(200, issues) : jsonResponse(200, { id: "ou-9", title: "Nine", status: "closed" });
    });
    vi.stubGlobal("fetch", fetchMock);
    const client = makeClient();
    const { result: showResult } = renderHook(() => useIssue("ou-9"), { wrapper: wrapper(client) });
    await waitFor(() => expect(showResult.current.isSuccess).toBe(true));
    const { result } = renderHook(() => useCloseIssue(), { wrapper: wrapper(client) });
    result.current.mutate({ id: "ou-9", reason: "done" });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    await waitFor(() => expect((fetchMock.mock.calls as unknown as Array<[string, unknown]>).filter((c) => c[0] === "/api/issues/ou-9")).toHaveLength(2));
  });
  it("create invalidates the show cache for the id in its response", async () => {
    const fetchMock = vi.fn(async (url: string, init?: { method?: string }) => {
      if (init?.method === "POST") return jsonResponse(201, { id: "ou-3", title: "New", status: "open" });
      return url === "/api/issues" ? jsonResponse(200, issues) : jsonResponse(200, { id: "ou-3", title: "New", status: "open" });
    });
    vi.stubGlobal("fetch", fetchMock);
    const client = makeClient();
    const { result: showResult } = renderHook(() => useIssue("ou-3"), { wrapper: wrapper(client) });
    await waitFor(() => expect(showResult.current.isSuccess).toBe(true));
    const { result } = renderHook(() => useCreateIssue(), { wrapper: wrapper(client) });
    result.current.mutate({ title: "New" });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    await waitFor(() => expect((fetchMock.mock.calls as unknown as Array<[string, unknown]>).filter((c) => c[0] === "/api/issues/ou-3")).toHaveLength(2));
  });
  it("enqueue on 401 (create, update, close) using localStorage queue", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => jsonResponse(401, { error: "sign in required" })));
    const client = makeClient();
    const { result: c } = renderHook(() => useCreateIssue(), { wrapper: wrapper(client) });
    c.current.mutate({ title: "T" });
    await waitFor(() => expect(c.current.isError).toBe(true));
    expect(JSON.parse(localStorage.getItem("board-pending-action")!)).toEqual([{ kind: "create", body: { title: "T" } }]);
    const { result: u } = renderHook(() => useUpdateIssue(), { wrapper: wrapper(client) });
    u.current.mutate({ id: "ou-1", body: { status: "review" } });
    await waitFor(() => expect(u.current.isError).toBe(true));
    expect(JSON.parse(localStorage.getItem("board-pending-action")!)).toHaveLength(2);
    const { result: cl } = renderHook(() => useCloseIssue(), { wrapper: wrapper(client) });
    cl.current.mutate({ id: "ou-2", reason: "done" });
    await waitFor(() => expect(cl.current.isError).toBe(true));
    expect(JSON.parse(localStorage.getItem("board-pending-action")!)).toEqual([
      { kind: "create", body: { title: "T" } },
      { kind: "update", id: "ou-1", body: { status: "review" } },
      { kind: "close", id: "ou-2", body: { reason: "done" } },
    ]);
  });
  it("does not enqueue on non-401 errors", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => jsonResponse(422, { error: "bad" })));
    const { result } = renderHook(() => useCreateIssue(), { wrapper: wrapper(makeClient()) });
    result.current.mutate({ title: "" });
    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(localStorage.getItem("board-pending-action")).toBeNull();
    expect((result.current.error as ApiError).status).toBe(422);
  });
});
