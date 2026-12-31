import type { ReactNode } from "react";

/**
 * Safe markdown subset, built with React elements only: headings,
 * unordered/ordered lists, task checkboxes, inline code and links.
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

function renderInline(text: string, keyPrefix: string): ReactNode[] {
  const nodes: ReactNode[] = [];
  // Split on inline code spans first so their contents stay literal.
  const parts = text.split(/(`[^`]+`)/g);
  let index = 0;
  for (const part of parts) {
    if (part.length >= 2 && part.startsWith("`") && part.endsWith("`")) {
      nodes.push(<code key={`${keyPrefix}-c${index++}`}>{part.slice(1, -1)}</code>);
      continue;
    }
    // Links in the remaining plain text.
    const linkPattern = /\[([^\]]+)\]\(([^)\s]+)\)/g;
    let cursor = 0;
    let match: RegExpExecArray | null;
    while ((match = linkPattern.exec(part)) !== null) {
      if (match.index > cursor) nodes.push(part.slice(cursor, match.index));
      const href = safeHref(match[2]);
      nodes.push(href ? (
        <a key={`${keyPrefix}-l${index++}`} href={href} rel="noreferrer">{match[1]}</a>
      ) : (
        <span key={`${keyPrefix}-t${index++}`}>{match[1]}</span>
      ));
      cursor = match.index + match[0].length;
    }
    if (cursor < part.length) nodes.push(part.slice(cursor));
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
  const flush = () => { if (list) { blocks.push(list); list = null; } };
  for (const line of text.split(/\r?\n/)) {
    const heading = /^(#{1,6})\s+(.*)$/.exec(line);
    const taskOrBullet = /^\s*[-*]\s+(.*)$/.exec(line);
    const ordered = /^\s*\d+[.)]\s+(.*)$/.exec(line);
    if (heading) {
      flush();
      blocks.push({ kind: "heading", level: heading[1].length, text: heading[2] });
    } else if (taskOrBullet) {
      if (list?.kind !== "ul") { flush(); list = { kind: "ul", items: [] }; }
      list.items.push(taskOrBullet[1]);
    } else if (ordered) {
      if (list?.kind !== "ol") { flush(); list = { kind: "ol", items: [] }; }
      list.items.push(ordered[1]);
    } else if (line.trim() === "") {
      flush();
    } else {
      flush();
      blocks.push({ kind: "paragraph", text: line });
    }
  }
  flush();
  return blocks;
}

export function Markdown({ text }: { text: string }) {
  return (
    <div className="space-y-3">
      {parseBlocks(text).map((block, i) => {
        if (block.kind === "heading") {
          const level = Math.min(block.level, 6);
          const content = renderInline(block.text, `h${i}`);
          if (level === 1) return <h2 key={i} className="font-heading text-h3">{content}</h2>;
          if (level === 2) return <h3 key={i} className="font-heading text-h3">{content}</h3>;
          if (level === 3) return <h4 key={i} className="font-heading text-h3">{content}</h4>;
          if (level === 4) return <h5 key={i} className="font-heading text-h3">{content}</h5>;
          return <h6 key={i} className="font-heading text-h3">{content}</h6>;
        }
        if (block.kind === "ul" || block.kind === "ol") {
          const List = block.kind === "ul" ? "ul" : "ol";
          return (
            <List key={i} className={block.kind === "ul" ? "list-disc space-y-1 pl-6" : "list-decimal space-y-1 pl-6"}>
              {block.items.map((item, j) => {
                const task = /^\[( |x|X)\]\s+(.*)$/.exec(item);
                return (
                  <li key={j}>
                    {task ? (
                      <>
                        <input type="checkbox" disabled checked={task[1].toLowerCase() === "x"} className="mr-2 align-middle" aria-label={task[2]} />
                        {renderInline(task[2], `t${i}-${j}`)}
                      </>
                    ) : renderInline(item, `l${i}-${j}`)}
                  </li>
                );
              })}
            </List>
          );
        }
        return <p key={i} className="leading-body">{renderInline(block.text, `p${i}`)}</p>;
      })}
    </div>
  );
}
