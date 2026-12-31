import { readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const srcDir = dirname(fileURLToPath(import.meta.url));
const read = (rel: string) => readFileSync(join(srcDir, rel), "utf8");
const css = read("index.css");

function walk(dir: string, out: string[] = []): string[] {
  for (const entry of readdirSync(dir)) {
    const path = join(dir, entry);
    if (statSync(path).isDirectory()) walk(path, out);
    else if (/\.(tsx?|css)$/.test(entry)) out.push(path);
  }
  return out;
}

describe("control-border token (ou-54d Batch 3)", () => {
  it("derives --color-control-border from text and border via color-mix, not hex", () => {
    expect(css).toMatch(/--color-control-border:\s*color-mix\(in srgb, var\(--color-text\) 45%, var\(--color-border\)\)/);
  });

  it("exposes the token as a Tailwind theme colour", () => {
    expect(css).toMatch(/@theme inline \{[\s\S]*?--color-control-border:\s*var\(--color-control-border\)/);
  });

  it("applies the token to controls and delimiter-only cards/columns", () => {
    expect(read("components/ui/input.tsx")).toContain("border-control-border");
    expect(read("components/ui/select.tsx")).toMatch(/SelectPrimitive\.Trigger[\s\S]{0,400}border-control-border/);
    expect(read("components/ui/button.tsx")).toContain("border-control-border");
    expect(read("views/Board.tsx")).toContain('rounded-lg border border-control-border');
    expect(read("components/Drawer.tsx")).toContain("border-control-border");
    expect(read("views/Graph.tsx")).toContain("border border-control-border bg-surface");
    expect(css).toContain(".graph-node-card {\n  overflow: hidden;\n  border: 1px solid var(--color-control-border);");
  });

  it("adds focus-visible text rings to every native select", () => {
    for (const rel of ["views/Board.tsx", "views/Graph.tsx", "components/Drawer.tsx"]) {
      const source = read(rel);
      const selects = [...source.matchAll(/<select[\s\S]*?className="([^"]*)"/g)].map((m) => m[1]);
      expect(selects.length, `${rel} should have native selects`).toBeGreaterThan(0);
      for (const className of selects) {
        expect(className, rel).toContain("border-control-border");
        expect(className, rel).toContain("focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-text");
      }
    }
    const newForm = read("components/NewIssueForm.tsx");
    expect(newForm).toContain("border border-control-border");
    expect(newForm).toContain("focus-visible:ring-text");
    expect(newForm).not.toContain("border border-border");
  });
});

describe("tinted warn/crit badges and destructive button (ou-54d Batch 3)", () => {
  it("badge warning uses text-text on a tinted warn background", () => {
    expect(css).toMatch(/\.tint-warn\s*\{[^}]*background:\s*color-mix\(in srgb, var\(--color-warn\) 15%, var\(--color-surface\)\);[^}]*color:\s*var\(--color-text\)/);
    expect(read("components/ui/badge.tsx")).toContain('warning: "tint-warn border-control-border');
    expect(read("components/ui/badge.tsx")).not.toContain("bg-warn text-on-accent");
  });

  it("destructive button uses text-text on a tinted crit background", () => {
    expect(css).toMatch(/\.tint-crit\s*\{[^}]*background:\s*color-mix\(in srgb, var\(--color-crit\) 15%, var\(--color-surface\)\);[^}]*color:\s*var\(--color-text\)/);
    expect(read("components/ui/button.tsx")).toContain('destructive: "tint-crit border border-control-border');
    expect(read("components/ui/button.tsx")).not.toContain("bg-crit text-on-accent");
  });
});

describe("spotlight dim floor and edge-label halo (ou-54d Batch 3)", () => {
  it("dims spotlighted nodes and edges to at least 0.45", () => {
    const graph = read("views/Graph.tsx");
    expect(graph).not.toMatch(/opacity=\{dimmed \? 0\.(15|2) : undefined\}/);
    expect(graph.match(/opacity=\{dimmed \? 0\.45 : undefined\}/g)).toHaveLength(3);
  });

  it("gives edge labels a surface halo and lifts them above the line", () => {
    expect(css).toMatch(/\.graph-edge-label\s*\{[^}]*paint-order:\s*stroke;[^}]*stroke:\s*var\(--color-surface\);[^}]*stroke-width:\s*4;/);
    expect(read("views/Graph.tsx")).toContain("y={(edge.y1 + edge.y2) / 2 - 10}");
  });
});

describe("focus rings to the text floor (ou-54d Batch 3)", () => {
  it("uses ring-text, not ring-accent, on button/input/select/dialog focus", () => {
    for (const rel of ["components/ui/button.tsx", "components/ui/input.tsx", "components/ui/select.tsx", "components/ui/dialog.tsx"]) {
      const source = read(rel);
      expect(source, rel).not.toContain("ring-accent");
      expect(source, rel).toContain("ring-text");
    }
  });

  it("marks the selected graph node with aria-pressed and a focus-visible outline", () => {
    expect(read("views/Graph.tsx")).toContain("aria-pressed={selected}");
    expect(css).toMatch(/\.graph-node:focus-visible\s*\{[^}]*(outline:\s*2px solid var\(--color-text\)|stroke:\s*var\(--color-text\);\s*stroke-width:\s*2)/);
  });

  it("adds no hex colours outside the generated tokens.css", () => {
    for (const path of walk(srcDir)) {
      if (path.endsWith("tokens.css")) continue;
      expect(readFileSync(path, "utf8"), path).not.toMatch(/#[0-9a-fA-F]{3,8}\b/);
    }
  });
});
