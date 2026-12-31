import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

describe("prefers-reduced-motion", () => {
  it("stops pulse animation and smooth scrolling when motion is reduced", () => {
    const css = readFileSync(`${process.cwd()}/src/index.css`, "utf8");
    const block = css.match(/@media \(prefers-reduced-motion: reduce\) \{[\s\S]*?\n\}/);
    expect(block, "a prefers-reduced-motion block").not.toBeNull();
    expect(block![0]).toContain(".animate-pulse");
    expect(block![0]).toMatch(/animation:\s*none/);
    expect(block![0]).toContain("scroll-behavior");
  });
});
