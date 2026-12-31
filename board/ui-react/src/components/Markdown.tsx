import type { ReactNode } from "react";

/**
 * Safe markdown subset, built with React elements only: headings,
 * unordered/ordered lists, task checkboxes, inline code, links and
 * `**bold**` / `*italic*` emphasis.
 * Input is never injected as HTML — every string becomes a text
 * child, so markup in the source renders literally.
 */

function safeHref(url: string): string | null {
  const trimmed = url.trim();
  if (/^https?:/i.test(trimmed)) return trimmed;
  if (trimmed.startsWith("/") && !trimmed.startsWith("//")) return trimmed;
  if (trimmed.length > 1 && trimmed.startsWith("#")) return trimmed;
  return null; // protocol-relative, javascript:, data:, empty, and anything else
}

const isWordChar = (ch: string | undefined) => ch !== undefined && /[A-Za-z0-9_]/.test(ch);

/** `**bold**` and `*italic*` in a plain-text segment. `**` is tried
 * first; emphasis never nests and unmatched markers stay literal.
 * A single `*` only opens emphasis when preceded by the start of the
 * segment, whitespace or punctuation, and only closes when followed by
 * the end, whitespace or punctuation — so `2 * 3`, `a*b` and
 * `*foo*bar` stay literal. Emphasis content may not start or end with
 * whitespace, so `* 3 *` (multiplication) does not misfire either. */
function renderEmphasis(text: string, keyPrefix: string): ReactNode[] {
  const nodes: ReactNode[] = [];
  let plainStart = 0;
  let keyIndex = 0;
  const flushPlain = (end: number) => {
    if (end > plainStart) nodes.push(text.slice(plainStart, end));
  };
  for (let i = 0; i < text.length; i++) {
    if (text.startsWith("**", i)) {
      const close = text.indexOf("**", i + 2);
      const content = close === -1 ? "" : text.slice(i + 2, close);
      if (content && !content.includes("*")) {
        flushPlain(i);
        nodes.push(<strong key={`${keyPrefix}-${keyIndex++}`}>{content}</strong>);
        i = close + 1; // loop increment lands past the closing `**`
        plainStart = i + 1;
        continue;
      }
      continue;
    }
    if (text[i] === "*" && !isWordChar(text[i - 1]) && !/\s/.test(text[i + 1] ?? "") && text[i + 1] !== "*") {
      // Find a closing `*` with a boundary after it and non-space edges.
      let close = -1;
      for (let j = i + 1; j < text.length; j++) {
        if (text[j] !== "*") continue;
        const content = text.slice(i + 1, j);
        if (content && !content.includes("*") && !/\s/.test(content[0]) && !/\s/.test(content[content.length - 1]) && !isWordChar(text[j + 1])) {
          close = j;
          break;
        }
      }
      if (close !== -1) {
        flushPlain(i);
        nodes.push(<em key={`${keyPrefix}-${keyIndex++}`}>{text.slice(i + 1, close)}</em>);
        i = close;
        plainStart = i + 1;
      }
    }
  }
  flushPlain(text.length);
  return nodes;
}

function renderInline(text: string, keyPrefix: string): ReactNode[] {
  const nodes: ReactNode[] = [];
  // Split on inline code spans first so their contents stay literal,
  // including any `**` / `*` markers inside them.
  const parts = text.split(/(`[^`]+`)/g);
  let index = 0;
  for (const part of parts) {
    if (part.length >= 2 && part.startsWith("`") && part.endsWith("`")) {
      nodes.push(<code key={`${keyPrefix}-c${index++}`} className="break-words">{part.slice(1, -1)}</code>);
      continue;
    }
    // Links in the remaining plain text; emphasis applies to the text
    // around links and inside link labels, never inside a href.
    const linkPattern = /\[([^\]]+)\]\(([^)\s]+)\)/g;
    let cursor = 0;
    let match: RegExpExecArray | null;
    while ((match = linkPattern.exec(part)) !== null) {
      if (match.index > cursor) nodes.push(...renderEmphasis(part.slice(cursor, match.index), `${keyPrefix}-p${index++}`));
      const href = safeHref(match[2]);
      nodes.push(href ? (
        <a key={`${keyPrefix}-l${index++}`} href={href} rel="noreferrer" className="text-accent-text underline underline-offset-4">{renderEmphasis(match[1], `${keyPrefix}-lbl${index}`)}</a>
      ) : (
        <span key={`${keyPrefix}-t${index++}`}>{renderEmphasis(match[1], `${keyPrefix}-bad${index}`)}</span>
      ));
      cursor = match.index + match[0].length;
    }
    if (cursor < part.length) nodes.push(...renderEmphasis(part.slice(cursor), `${keyPrefix}-r${index++}`));
  }
  return nodes;
}

type Block =
  | { kind: "heading"; level: number; text: string }
  | { kind: "paragraph"; text: string }
  | { kind: "ul"; items: string[] }
  | { kind: "ol"; items: string[] };

function parseBlocks(text: string): Block[] {
  const blocks: Block[] = [];
  let list: { kind: "ul" | "ol"; items: string[] } | null = null;
  let paragraph: string | null = null;
  const flushList = () => { if (list) { blocks.push(list); list = null; } };
  const flushParagraph = () => { if (paragraph) { blocks.push({ kind: "paragraph", text: paragraph }); paragraph = null; } };
  const flush = () => { flushList(); flushParagraph(); };
  for (const line of text.split(/\r?\n/)) {
    const heading = /^(#{1,6})\s+(.*)$/.exec(line);
    const taskOrBullet = /^\s*[-*]\s+(.*)$/.exec(line);
    const ordered = /^\s*\d+[.)]\s+(.*)$/.exec(line);
    if (heading) {
      flush();
      blocks.push({ kind: "heading", level: heading[1].length, text: heading[2] });
    } else if (taskOrBullet) {
      flushParagraph();
      if (list?.kind !== "ul") { flushList(); list = { kind: "ul", items: [] }; }
      list.items.push(taskOrBullet[1]);
    } else if (ordered) {
      flushParagraph();
      if (list?.kind !== "ol") { flushList(); list = { kind: "ol", items: [] }; }
      list.items.push(ordered[1]);
    } else if (line.trim() === "") {
      flush();
    } else {
      // Soft-wrapped lines belong to one paragraph (CommonMark joins
      // them with a space), not one <p> per source line.
      paragraph = paragraph ? `${paragraph} ${line.trim()}` : line.trim();
    }
  }
  flush();
  return blocks;
}

export function Markdown({ text }: { text: string }) {
  return (
    <div className="max-w-[65ch]">
      {parseBlocks(text).map((block, i) => {
        if (block.kind === "heading") {
          const level = Math.min(block.level, 6);
          const content = renderInline(block.text, `h${i}`);
          // Distinct steps per level, so structure reads at a glance
          // instead of every heading at one size.
          if (level === 1) return <h2 key={i} className="mt-6 first:mt-0 font-heading text-h2 leading-heading">{content}</h2>;
          if (level === 2) return <h3 key={i} className="mt-6 first:mt-0 font-heading text-h3 leading-heading">{content}</h3>;
          if (level === 3) return <h4 key={i} className="mt-4 first:mt-0 text-body font-semibold">{content}</h4>;
          if (level === 4) return <h5 key={i} className="mt-4 first:mt-0 text-body font-medium">{content}</h5>;
          return <h6 key={i} className="mt-4 first:mt-0 text-body font-medium">{content}</h6>;
        }
        if (block.kind === "ul" || block.kind === "ol") {
          const List = block.kind === "ul" ? "ul" : "ol";
          return (
            <List key={i} className={`mt-4 first:mt-0 [text-wrap:pretty] ${block.kind === "ul" ? "list-disc space-y-1 pl-6" : "list-decimal space-y-1 pl-6"}`}>
              {block.items.map((item, j) => {
                const task = /^\[( |x|X)\]\s+(.*)$/.exec(item);
                return (
                  <li key={j}>
                    {task ? (
                      <>
                        <input type="checkbox" readOnly tabIndex={-1} checked={task[1].toLowerCase() === "x"} className="mr-2 align-middle" aria-label={task[2]} />
                        {renderInline(task[2], `t${i}-${j}`)}
                      </>
                    ) : renderInline(item, `l${i}-${j}`)}
                  </li>
                );
              })}
            </List>
          );
        }
        return <p key={i} className="mt-4 first:mt-0 leading-body [text-wrap:pretty]">{renderInline(block.text, `p${i}`)}</p>;
      })}
    </div>
  );
}

/** Inline-only Markdown for one line of text, in a span: excerpts that
 * must stay inside phrasing content (such as a button card). */
export function MarkdownInline({ text }: { text: string }) {
  return <span>{renderInline(text, "inline")}</span>;
}
