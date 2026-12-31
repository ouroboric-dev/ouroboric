import { describe, expect, it } from "vitest";
import { ApiError, BoardApi, clearPendingAction, isSignInNeeded, storePendingAction, takePendingAction } from "./client";
import type { StorageLike } from "./client";

function jsonResponse(status: number, body: unknown) {
  return { status, ok: status >= 200 && status < 300, async text() { return JSON.stringify(body); } };
}
function textResponse(status: number, body: string) {
  return { status, ok: status >= 200 && status < 300, async text() { return body; } };
}
function stubFetch(handler: (url: string, init?: Record<string, unknown>) => unknown) {
  const calls: Array<{ url: string; init?: Record<string, unknown> }> = [];
  const fetchFn = async (url: string, init: Record<string, unknown> = {}) => { calls.push({ url, init }); return handler(url, init); };
  return { calls, fetchFn };
}
function memoryStorage(): StorageLike {
  const data = new Map<string, string>();
  return {
    getItem: (k) => (data.has(k) ? data.get(k)! : null),
    setItem: (k, v) => data.set(k, String(v)),
    removeItem: (k) => data.delete(k),
  };
}

describe("BoardApi routes", () => {
  it("list() calls exactly GET /api/issues with no query string or body", async () => {
    const { calls, fetchFn } = stubFetch(() => jsonResponse(200, [{ id: "ou-1", title: "One", status: "open" }]));
    const api = new BoardApi(fetchFn as never, memoryStorage());
    await expect(api.list()).resolves.toEqual([{ id: "ou-1", title: "One", status: "open" }]);
    expect(calls).toHaveLength(1);
    expect(calls[0].url).toBe("/api/issues");
    expect(calls[0].init?.method).toBe("GET");
    expect("body" in (calls[0].init ?? {})).toBe(false);
    expect((calls[0].init?.headers as Record<string, string> | undefined)?.["content-type"]).toBeUndefined();
  });
  it("show() hits GET /api/issues/:id and unwraps array / {issues:[0]} / bare object", async () => {
    const bare = stubFetch(() => jsonResponse(200, { id: "ou-2", title: "Two", status: "ready" }));
    const api1 = new BoardApi(bare.fetchFn as never, memoryStorage());
    await expect(api1.show("ou-2")).resolves.toEqual({ id: "ou-2", title: "Two", status: "ready" });
    expect(bare.calls[0].url).toBe("/api/issues/ou-2");
    const arr = stubFetch(() => jsonResponse(200, [{ id: "ou-2", title: "Two", status: "ready" }]));
    await expect(new BoardApi(arr.fetchFn as never, memoryStorage()).show("ou-2")).resolves.toEqual({ id: "ou-2", title: "Two", status: "ready" });
    const wrapped = stubFetch(() => jsonResponse(200, { issues: [{ id: "ou-2", title: "Two", status: "ready" }] }));
    await expect(new BoardApi(wrapped.fetchFn as never, memoryStorage()).show("ou-2")).resolves.toEqual({ id: "ou-2", title: "Two", status: "ready" });
    const encoded = stubFetch(() => jsonResponse(200, { id: "a b/c", title: "X", status: "open" }));
    await new BoardApi(encoded.fetchFn as never, memoryStorage()).show("a b/c");
    expect(encoded.calls[0].url).toBe("/api/issues/a%20b%2Fc");
  });
  it("create() POSTs JSON body to /api/issues", async () => {
    const { calls, fetchFn } = stubFetch(() => jsonResponse(201, { id: "ou-3", title: "New", status: "open" }));
    const body = { title: "New", description: "Details", type: "task", priority: 1, labels: ["ui"], assignee: "founder", notes: "Note" };
    await expect(new BoardApi(fetchFn as never, memoryStorage()).create(body)).resolves.toEqual({ id: "ou-3", title: "New", status: "open" });
    expect(calls[0].url).toBe("/api/issues"); expect(calls[0].init?.method).toBe("POST");
    expect((calls[0].init?.headers as Record<string, string>)["content-type"]).toBe("application/json");
    expect(JSON.parse(calls[0].init!.body as string)).toEqual(body);
  });
  it("update() PATCHes only the given body", async () => {
    const { calls, fetchFn } = stubFetch(() => jsonResponse(200, { id: "ou-4", title: "Four", status: "in_progress" }));
    await new BoardApi(fetchFn as never, memoryStorage()).update("ou-4", { status: "in_progress", labels: ["a"], assignee: "founder" });
    expect(calls[0].url).toBe("/api/issues/ou-4"); expect(calls[0].init?.method).toBe("PATCH");
    expect(JSON.parse(calls[0].init!.body as string)).toEqual({ status: "in_progress", labels: ["a"], assignee: "founder" });
  });
  it("close() without reason sends {}; with reason sends {reason}", async () => {
    const a = stubFetch(() => jsonResponse(200, { id: "ou-5", status: "closed" }));
    await new BoardApi(a.fetchFn as never, memoryStorage()).close("ou-5");
    expect(a.calls[0].url).toBe("/api/issues/ou-5/close"); expect(a.calls[0].init?.method).toBe("POST");
    expect(JSON.parse(a.calls[0].init!.body as string)).toEqual({});
    const b = stubFetch(() => jsonResponse(200, { id: "ou-6", status: "closed" }));
    await new BoardApi(b.fetchFn as never, memoryStorage()).close("ou-6", "done");
    expect(JSON.parse(b.calls[0].init!.body as string)).toEqual({ reason: "done" });
  });
});

describe("BoardApi errors", () => {
  it("401 JSON throws ApiError 401 with server message; HTML 401 keeps 401; 502 HTML keeps 502", async () => {
    await expect(new BoardApi(stubFetch(() => jsonResponse(401, { error: "sign in required" })).fetchFn as never, memoryStorage()).create({ title: "X" }))
      .rejects.toMatchObject({ name: "ApiError", status: 401, message: "sign in required" });
    const err = await new BoardApi(stubFetch(() => textResponse(401, "<html>Login</html>")).fetchFn as never, memoryStorage()).update("ou-7", { status: "review" }).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(ApiError); expect((err as ApiError).status).toBe(401);
    const err502 = await new BoardApi(stubFetch(() => textResponse(502, "<html>Bad gateway</html>")).fetchFn as never, memoryStorage()).list().catch((e: unknown) => e);
    expect(err502).toBeInstanceOf(ApiError); expect((err502 as ApiError).status).toBe(502);
  });
  it("non-JSON 2xx throws ApiError 401 (redirect to login page)", async () => {
    const err = await new BoardApi(stubFetch(() => textResponse(200, "<html>Sign in</html>")).fetchFn as never, memoryStorage()).create({ title: "X" }).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(ApiError); expect((err as ApiError).status).toBe(401);
  });
  it("422 without error field / empty error falls back to non-empty status message", async () => {
    for (const body of [{ detail: "nope" }, { error: "" }]) {
      const err = await new BoardApi(stubFetch(() => jsonResponse(422, body)).fetchFn as never, memoryStorage()).create({ title: "" }).catch((e: unknown) => e);
      expect(err).toBeInstanceOf(ApiError); expect((err as ApiError).status).toBe(422);
      expect((err as ApiError).message).toBeTruthy();
    }
  });
});

describe("pending-action queue", () => {
  it("round-trips without clearing on take; queue preserves order; legacy single reads as one", () => {
    const s = memoryStorage();
    expect(takePendingAction(s)).toBeNull();
    const action = { kind: "update", id: "ou-8", body: { status: "review" } };
    storePendingAction(s, action);
    expect(takePendingAction(s)).toEqual(action); expect(takePendingAction(s)).toEqual(action);
    clearPendingAction(s); expect(takePendingAction(s)).toBeNull();
    storePendingAction(s, { kind: "create", body: { title: "T" } });
    storePendingAction(s, { kind: "close", id: "ou-9" });
    storePendingAction(s, { kind: "drop", id: "ou-10", target: "in_progress" });
    expect(takePendingAction(s)).toEqual({ kind: "create", body: { title: "T" } });
    clearPendingAction(s); expect(takePendingAction(s)).toEqual({ kind: "close", id: "ou-9" });
    clearPendingAction(s); expect(takePendingAction(s)).toEqual({ kind: "drop", id: "ou-10", target: "in_progress" });
    clearPendingAction(s); expect(takePendingAction(s)).toBeNull();
    const legacy = memoryStorage();
    legacy.setItem("board-pending-action", JSON.stringify({ kind: "update", id: "ou-8", body: { status: "review" } }));
    expect(takePendingAction(legacy)).toEqual({ kind: "update", id: "ou-8", body: { status: "review" } });
    storePendingAction(legacy, { kind: "close", id: "ou-9" });
    expect(takePendingAction(legacy)).toEqual({ kind: "update", id: "ou-8", body: { status: "review" } });
    clearPendingAction(legacy); expect(takePendingAction(legacy)).toEqual({ kind: "close", id: "ou-9" });
  });
  it("isSignInNeeded is true only for 401", () => {
    expect(isSignInNeeded(new ApiError(401, "no"))).toBe(true);
    expect(isSignInNeeded(new ApiError(502, "bad"))).toBe(false);
    expect(isSignInNeeded(new ApiError(422, "bad"))).toBe(false);
    expect(isSignInNeeded(null)).toBe(false);
    expect(isSignInNeeded(new Error("boom"))).toBe(false);
  });
});
