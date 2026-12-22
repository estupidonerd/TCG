import "server-only";
import { readFileSync } from "node:fs";
import path from "node:path";
import { parseLegalDocs, type LegalDocs } from "./parse";

// next.config.ts incluye este archivo en lo que se despliega de /privacidad y /terminos.
export function loadLegalDocs(): LegalDocs {
  return parseLegalDocs(readFileSync(path.join(process.cwd(), "docs", "paginas-legales.md"), "utf8"));
}
