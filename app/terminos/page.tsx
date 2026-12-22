import type { Metadata } from "next";
import { LegalPage } from "@/components/legal/legal-page";
import { legalMetadata } from "@/lib/legal/metadata";
import { loadLegalDocs } from "@/lib/legal/load";

export const metadata: Metadata = legalMetadata("/terminos", "Términos de uso", "Las reglas para jugar en Estúpido Nerd TCG.");

export default function TerminosPage() {
  return <LegalPage blocks={loadLegalDocs().terminos} />;
}
