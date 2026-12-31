import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { Markdown } from "./Markdown";

describe("Markdown safe subset", () => {
  it("renders headings and escapes raw HTML", () => {
    const { container } = render(<Markdown text={"# Heading\n\n<script>alert(1)</script>"} />);
    expect(screen.getByRole("heading", { name: "Heading" })).toBeInTheDocument();
    expect(container.querySelector("script")).toBeNull();
    expect(screen.getByText("<script>alert(1)</script>")).toBeInTheDocument();
  });
  it("renders unordered and ordered lists", () => {
    const { container } = render(<Markdown text={"- one\n- two\n\n1. first\n2. second"} />);
    expect(container.querySelectorAll("ul li")).toHaveLength(2);
    expect(container.querySelectorAll("ol li")).toHaveLength(2);
    expect(screen.getByText("two")).toBeInTheDocument();
  });
  it("renders task checkboxes disabled with checked state", () => {
    const { container } = render(<Markdown text={"- [ ] todo\n- [x] done"} />);
    const boxes = container.querySelectorAll('input[type="checkbox"]');
    expect(boxes).toHaveLength(2);
    expect(boxes[0]).toBeDisabled();
    expect(boxes[0]).not.toBeChecked();
    expect(boxes[1]).toBeChecked();
  });
  it("renders inline code as text, not markup", () => {
    const { container } = render(<Markdown text={"Use `<b>bold</b>` safely"} />);
    const code = container.querySelector("code");
    expect(code).not.toBeNull();
    expect(code?.textContent).toBe("<b>bold</b>");
    expect(container.querySelector("b")).toBeNull();
  });
  it("renders safe links and drops unsafe hrefs", () => {
    const { container } = render(<Markdown text={"[ok](https://example.com) and [bad](javascript:alert(1))"} />);
    const ok = screen.getByRole("link", { name: "ok" });
    expect(ok).toHaveAttribute("href", "https://example.com");
    expect(screen.queryByRole("link", { name: "bad" })).toBeNull();
    expect(screen.getByText("bad")).toBeInTheDocument();
    expect(container.querySelectorAll("a")).toHaveLength(1);
  });
  it("renders protocol-relative links as plain text, not links", () => {
    const { container } = render(<Markdown text={"[x](//evil.example)"} />);
    expect(screen.queryByRole("link", { name: "x" })).toBeNull();
    expect(screen.getByText("x")).toBeInTheDocument();
    expect(container.querySelectorAll("a")).toHaveLength(0);
  });
});
