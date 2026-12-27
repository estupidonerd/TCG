// Las tarjetas del Home salen de una sola lista: las mismas secciones de la barra, cada una con su imagen (opcional),
// su destino y su punto rojo.
import type { BrandImageSlot, HomeBrand } from "../home/brand.ts";
import type { NoticePlacement } from "./notices.ts";
import type { NavSection, SectionId } from "./sections.ts";

export const CARD_IMAGE_SLOT: Record<SectionId, BrandImageSlot> = {
  coleccion: "home_card_collection_url",
  arcade: "home_card_arcade_url",
  mercado: "home_card_market_url",
  taller: "home_card_workshop_url",
};

export type HomeCard = { id: SectionId; name: string; image: string | null; href: string; dot: string | null };

export function homeCards(sections: NavSection[], brand: HomeBrand, placement: NoticePlacement): HomeCard[] {
  return sections.map((section) => ({
    id: section.id,
    name: section.label,
    image: brand[CARD_IMAGE_SLOT[section.id]],
    href: section.href,
    dot: placement.sections[section.id] ?? null,
  }));
}
