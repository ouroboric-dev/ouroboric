import { describe, expect, it } from "vitest";
import { DRAWER_STATUSES, drawerStatusOptions, patchBody } from "./model";

describe("drawerStatusOptions", () => {
  it("lists the writable statuses without blocked or closed", () => {
    expect(drawerStatusOptions("open")).toEqual(
      DRAWER_STATUSES.map((e) => ({ ...e, displayOnly: false })),
    );
    expect(drawerStatusOptions("open").map((e) => e.value)).toEqual(["open", "in_progress", "deferred", "pinned", "review"]);
  });
  it("does not prepend a display-only option for ready (stored ready is the Ready option)", () => {
    expect(drawerStatusOptions("ready")).toHaveLength(5);
    expect(drawerStatusOptions("ready")[0]).toEqual({ value: "open", label: "Ready", displayOnly: false });
  });
  it("prepends closed and unknown statuses as display-only", () => {
    expect(drawerStatusOptions("closed")[0]).toEqual({ value: "closed", label: "Done", displayOnly: true });
    expect(drawerStatusOptions("triaged")[0]).toEqual({ value: "triaged", label: "triaged", displayOnly: true });
    expect(drawerStatusOptions("closed")).toHaveLength(6);
  });
  it("adds no option for empty or writable statuses", () => {
    expect(drawerStatusOptions("")).toHaveLength(5);
    expect(drawerStatusOptions(undefined)).toHaveLength(5);
    expect(drawerStatusOptions("hooked")[0]).toEqual({ value: "hooked", label: "In progress", displayOnly: true });
  });
});

describe("patchBody", () => {
  it("treats ready and open as the same status", () => {
    expect(patchBody({ status: "open" }, { status: "ready" })).toEqual({});
    expect(patchBody({ status: "ready" }, { status: "open" })).toEqual({});
  });
  it("never sends closed", () => {
    expect(patchBody({ status: "closed" }, { status: "open" })).toEqual({});
  });
  it("sends only changed fields, normalising empty labels/assignee", () => {
    expect(patchBody({ labels: ["a"], assignee: "" }, { labels: undefined, assignee: undefined })).toEqual({ labels: ["a"] });
    expect(patchBody({ labels: [], assignee: "ada" }, { labels: [], assignee: "ada" })).toEqual({});
    expect(patchBody({ labels: ["a", "b"], assignee: "ada" }, { labels: ["a"], assignee: "bob" })).toEqual({ labels: ["a", "b"], assignee: "ada" });
  });
});
