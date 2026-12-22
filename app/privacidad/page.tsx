import type { Metadata } from "next";
import { LegalPage } from "@/components/legal/legal-page";
import { legalMetadata } from "@/lib/legal/metadata";
import { loadLegalDocs } from "@/lib/legal/load";

export const metadata: Metadata = legalMetadata("/privacidad", "Política de privacidad", "Qué datos tuyos usamos en Estúpido Nerd TCG, para qué y cómo puedes controlarlos.");

export default function PrivacidadPage() {
  return <LegalPage blocks={loadLegalDocs().privacidad} />;
}
