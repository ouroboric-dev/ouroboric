import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { Button } from "./button";

describe("Button sizes", () => {
  it("keeps the sm variant at the 44px target height", () => {
    render(<Button size="sm">Undo</Button>);
    const tokens = screen.getByRole("button", { name: "Undo" }).className.split(/\s+/);
    expect(tokens).toContain("h-11");
    expect(tokens).not.toContain("h-9");
  });
});
