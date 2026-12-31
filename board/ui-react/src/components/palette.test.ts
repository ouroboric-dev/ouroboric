import { describe, expect, it } from "vitest";
import { filterPaletteEntries, issuePaletteEntries, paletteEntries } from "./palette";
import type { Issue } from "../model/types";

const issues: Issue[] = [
  { id: "ou-9s6.7", title: "React board UI", status: "in_progress" },
  { id: "ou-9s6.6", title: "Epic spine", status: "open" },
  { id: "ou-42", title: "Fix search", status: "closed" },
];

describe("palette filtering", () => {
  it("empty query returns every entry in order", () => {
    const entries = paletteEntries(issues);
    expect(filterPaletteEntries(entries, "")).toEqual(entries);
    expect(filterPaletteEntries(entries, "   ")).toEqual(entries);
  });

  it("filters issues by title, id and status case-insensitively", () => {
    const entries = paletteEntries(issues);
    expect(filterPaletteEntries(entries, "react").map((e) => e.id)).toContain("issue:ou-9s6.7");
    expect(filterPaletteEntries(entries, "OU-42").map((e) => e.id)).toContain("issue:ou-42");
    expect(filterPaletteEntries(entries, "closed").map((e) => e.id)).toContain("issue:ou-42");
  });

  it("matches view jumps and actions by label", () => {
    const entries = paletteEntries(issues);
    expect(filterPaletteEntries(entries, "graph").map((e) => e.id)).toContain("view:/graph");
    expect(filterPaletteEntries(entries, "new").map((e) => e.id)).toContain("action:new");
    expect(filterPaletteEntries(entries, "refresh").map((e) => e.id)).toContain("action:refresh");
  });

  it("returns nothing for a query with no match", () => {
    expect(filterPaletteEntries(paletteEntries(issues), "zzz-no-match")).toEqual([]);
  });

  it("issuePaletteEntries carry title, id and status for display", () => {
    const [first] = issuePaletteEntries(issues);
    expect(first).toMatchObject({
      id: "issue:ou-9s6.7",
      kind: "issue",
      title: "React board UI",
      to: "/issue/ou-9s6.7",
    });
    expect(first.subtitle).toContain("ou-9s6.7");
    expect(first.subtitle).toContain("In progress");
  });
});
