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
  it("renders bold and italic emphasis", () => {
    const { container } = render(<Markdown text={"A **bold** word and an *italic* word."} />);
    expect(container.querySelector("strong")?.textContent).toBe("bold");
    expect(container.querySelector("em")?.textContent).toBe("italic");
    expect(container.textContent).not.toContain("**");
    expect(container.textContent).not.toContain("*italic*");
  });
  it("keeps multiplication and intra-word asterisks literal, renders bounded italic", () => {
    const { container } = render(<Markdown text={"2 * 3 and a*b and *foo*bar and an *italic* word."} />);
    expect(container.querySelectorAll("em")).toHaveLength(1);
    expect(container.querySelector("em")?.textContent).toBe("italic");
    expect(container.textContent).toContain("2 * 3");
    expect(container.textContent).toContain("a*b");
    expect(container.textContent).toContain("*foo*bar");
  });
  it("keeps emphasis markers literal inside inline code", () => {
    const { container } = render(<Markdown text={"Use `**not bold**` and `*not italic*` literally"} />);
    expect(container.querySelector("strong")).toBeNull();
    expect(container.querySelector("em")).toBeNull();
    expect(container.querySelectorAll("code")).toHaveLength(2);
    expect(container.querySelectorAll("code")[0].textContent).toBe("**not bold**");
  });
  it("styles links like breadcrumb links", () => {
    render(<Markdown text={"[ok](https://example.com)"} />);
    const ok = screen.getByRole("link", { name: "ok" });
    expect(ok.className).toContain("text-accent-text");
    expect(ok.className).toContain("underline");
    expect(ok.className).toContain("underline-offset-4");
  });
  it("applies emphasis inside link labels without breaking the link", () => {
    const { container } = render(<Markdown text={"[**bold** label](https://example.com)"} />);
    const link = screen.getByRole("link", { name: "bold label" });
    expect(link).toHaveAttribute("href", "https://example.com");
    expect(container.querySelector("strong")?.textContent).toBe("bold");
  });
  it("renders protocol-relative links as plain text, not links", () => {
    const { container } = render(<Markdown text={"[x](//evil.example)"} />);
    expect(screen.queryByRole("link", { name: "x" })).toBeNull();
    expect(screen.getByText("x")).toBeInTheDocument();
    expect(container.querySelectorAll("a")).toHaveLength(0);
  });
});
