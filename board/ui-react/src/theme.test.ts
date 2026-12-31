import { describe, expect, it, beforeEach } from "vitest";
import { applySavedTheme, chooseTheme, savedTheme } from "./theme";

describe("theme (scaffold smoke)", () => {
  beforeEach(() => {
    localStorage.clear();
    delete document.documentElement.dataset.theme;
  });

  it("defaults to system with no data-theme and nothing stored", () => {
    expect(savedTheme()).toBe("system");
    applySavedTheme();
    expect(document.documentElement.dataset.theme).toBeUndefined();
  });

  it("keeps a chosen mode and restores it", () => {
    chooseTheme("dark");
    expect(document.documentElement.dataset.theme).toBe("dark");
    expect(localStorage.getItem("board-mode")).toBe("dark");
    delete document.documentElement.dataset.theme;
    applySavedTheme();
    expect(document.documentElement.dataset.theme).toBe("dark");
  });

  it("system clears the stored mode and data-theme", () => {
    chooseTheme("light");
    chooseTheme("system");
    expect(localStorage.getItem("board-mode")).toBeNull();
    expect(document.documentElement.dataset.theme).toBeUndefined();
  });
});
