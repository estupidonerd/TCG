// Las páginas legales salen de docs/paginas-legales.md: SOLO lo que está entre las dos marcas. Este lector entiende lo
// poco de Markdown que usa ese archivo (títulos, párrafos de una línea, listas, negrita, cursiva y enlaces). Puro (sin
// archivos ni React) para poder probarlo.

export const LEGAL_START = "=== INICIO DE LOS TEXTOS ===";
export const LEGAL_END = "=== FIN DE LOS TEXTOS ===";

export type Span =
  | { type: "text"; text: string }
  | { type: "strong" | "em"; children: Span[] }
  | { type: "link"; href: string; text: string };

export type Block =
  | { type: "h1" | "h2" | "h3"; text: string }
  | { type: "p"; spans: Span[] }
  | { type: "ul" | "ol"; items: Span[][] };

// Enlaces sueltos en el texto: correos, los dos sitios de las autoridades y, en los términos, la política.
const AUTO_LINKS = /([\w.+-]+@[\w-]+(?:\.[\w-]+)+)|\b(sic\.gov\.co|aepd\.es)\b|(Política de privacidad)/g;

function textSpans(text: string, linkPolicy: boolean): Span[] {
  const spans: Span[] = [];
  let last = 0;
  for (const match of text.matchAll(AUTO_LINKS)) {
    const [found, email, site, policy] = match;
    if (policy && !linkPolicy) continue;
    if (match.index > last) spans.push({ type: "text", text: text.slice(last, match.index) });
    const href = email ? `mailto:${email}` : site ? `https://${site}` : "/privacidad";
    spans.push({ type: "link", href, text: found });
    last = match.index + found.length;
  }
  if (last < text.length) spans.push({ type: "text", text: text.slice(last) });
  return spans;
}

// **negrita**, *cursiva* y [texto](enlace). Los marcadores [COMPLETAR: …] no llevan paréntesis: quedan tal cual.
export function parseInline(text: string, linkPolicy = false): Span[] {
  const spans: Span[] = [];
  const pattern = /\*\*(.+?)\*\*|\*(.+?)\*|\[([^\]]+)\]\((https?:\/\/[^)\s]+|\/[^)\s]*|mailto:[^)\s]+)\)/g;
  let last = 0;
  for (const match of text.matchAll(pattern)) {
    const [found, strong, em, label, href] = match;
    if (match.index > last) spans.push(...textSpans(text.slice(last, match.index), linkPolicy));
    if (strong !== undefined) spans.push({ type: "strong", children: parseInline(strong, linkPolicy) });
    else if (em !== undefined) spans.push({ type: "em", children: parseInline(em, linkPolicy) });
    else spans.push({ type: "link", href, text: label });
    last = match.index + found.length;
  }
  if (last < text.length) spans.push(...textSpans(text.slice(last), linkPolicy));
  return spans;
}

export function parseBlocks(markdown: string, linkPolicy = false): Block[] {
  const blocks: Block[] = [];
  for (const raw of markdown.split("\n")) {
    const line = raw.trim();
    if (!line || line === "---") continue;
    const heading = /^(#{1,3}) (.+)$/.exec(line);
    if (heading) {
      blocks.push({ type: `h${heading[1].length}` as "h1" | "h2" | "h3", text: heading[2] });
      continue;
    }
    const bullet = /^[-*] (.+)$/.exec(line);
    const numbered = /^\d+\. (.+)$/.exec(line);
    const item = bullet ?? numbered;
    if (item) {
      const type = bullet ? "ul" : "ol";
      const previous = blocks.at(-1);
      if (previous?.type === type) previous.items.push(parseInline(item[1], linkPolicy));
      else blocks.push({ type, items: [parseInline(item[1], linkPolicy)] });
      continue;
    }
    blocks.push({ type: "p", spans: parseInline(line, linkPolicy) });
  }
  return blocks;
}

export type LegalDocs = { privacidad: Block[]; terminos: Block[] };

// Corta entre las marcas y separa los dos documentos por sus títulos (h1). Si el archivo no tiene esa forma, falla:
// mejor que no compile a que se publique algo que no es.
export function parseLegalDocs(file: string): LegalDocs {
  const lines = file.split("\n").map((l) => l.trim());
  const start = lines.indexOf(LEGAL_START);
  const end = lines.indexOf(LEGAL_END);
  if (start === -1 || end === -1 || end <= start) throw new Error("docs/paginas-legales.md: faltan las marcas de inicio y fin de los textos.");
  const text = lines.slice(start + 1, end).join("\n");
  const parts = text.split(/^(?=# )/m).filter((p) => p.trim());
  if (parts.length !== 2 || !/^# Política de privacidad/.test(parts[0]) || !/^# Términos/.test(parts[1])) {
    throw new Error("docs/paginas-legales.md: se esperaban dos títulos, «Política de privacidad…» y luego «Términos…».");
  }
  return { privacidad: parseBlocks(parts[0]), terminos: parseBlocks(parts[1], true) };
}
