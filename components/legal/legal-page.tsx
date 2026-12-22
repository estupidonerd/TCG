import { SHOW_LEGAL_REVIEW_BANNER } from "@/lib/legal/config";
import type { Block, Span } from "@/lib/legal/parse";

const linkClass = "text-accent underline underline-offset-2";

function Inline({ spans }: { spans: Span[] }) {
  return spans.map((span, i) => {
    if (span.type === "text") return span.text;
    if (span.type === "link") {
      return (
        <a key={i} href={span.href} className={linkClass}>
          {span.text}
        </a>
      );
    }
    const Tag = span.type;
    return (
      <Tag key={i}>
        <Inline spans={span.children} />
      </Tag>
    );
  });
}

function BlockView({ block }: { block: Block }) {
  switch (block.type) {
    case "h1":
      return <h1 className="text-3xl sm:text-4xl">{block.text}</h1>;
    case "h2":
      return <h2 className="mt-4 text-xl">{block.text}</h2>;
    case "h3":
      return <h3 className="mt-2 text-lg font-bold">{block.text}</h3>;
    case "p":
      return (
        <p>
          <Inline spans={block.spans} />
        </p>
      );
    case "ul":
    case "ol": {
      const List = block.type;
      return (
        <List className={`flex flex-col gap-2 pl-6 ${block.type === "ul" ? "list-disc" : "list-decimal"}`}>
          {block.items.map((item, i) => (
            <li key={i}>
              <Inline spans={item} />
            </li>
          ))}
        </List>
      );
    }
  }
}

// Una columna de lectura. Los tamaños van en rem para que crezcan al ampliar; las palabras largas (correos) se parten.
export function LegalPage({ blocks }: { blocks: Block[] }) {
  return (
    <main className="mx-auto w-full max-w-2xl px-4 py-8 sm:px-6">
      {SHOW_LEGAL_REVIEW_BANNER && (
        <p role="note" className="mb-4 rounded border border-highlight bg-highlight/25 px-3 py-2 text-center text-sm font-bold text-fg">
          Versión en revisión legal
        </p>
      )}
      {/* Con un mat equipado, todo el texto va en una sola caja (clase mat-header). */}
      <article className="mat-header flex flex-col gap-4 break-words text-base leading-relaxed text-fg">
        {blocks.map((block, i) => (
          <BlockView key={i} block={block} />
        ))}
      </article>
    </main>
  );
}
