// Qué imágenes hay que teñir para una hoja de impresión. Puro: ni React ni red.
//
// En pantalla el marco y los íconos se colorean con máscaras CSS. Al imprimir, Safari no respeta esas máscaras
// (tapa el arte y deja los íconos como cuadrados) y el PDF de Chrome se ve mal en Mac. Por eso la hoja usa imágenes
// ya teñidas: aquí se decide cuáles, con las mismas reglas que la carta en pantalla.
import { resolveCardFrame, resolveIconColor, type GenreFrame, type SetFrame } from "../cards/frame.ts";

export type TintJob = { url: string; color: string };

// Las imágenes ya teñidas, por tintKey.
export type Tinted = Record<string, string>;

export const tintKey = (url: string, color: string) => `${color.toLowerCase()}|${url}`;

type TintCard = {
  applyArtTemplate: boolean;
  cardSet: SetFrame | null;
  genre: ({ color_hex: string | null; icon_url: string | null } & GenreFrame) | null;
  trait: { icon_url: string | null } | null;
};

// Una entrada por combinación de imagen y color: cada una se tiñe una sola vez aunque salga en muchas cartas.
export function tintJobs(cards: TintCard[], template: { marco_url: string | null } | null): TintJob[] {
  const jobs = new Map<string, TintJob>();
  const add = (url: string | null | undefined, color: string | null) => {
    if (url && color) jobs.set(tintKey(url, color), { url, color });
  };
  for (const card of cards) {
    // Sin plantilla, o con arte que ya trae todo, no se le superpone nada.
    if (!template || !card.applyArtTemplate) continue;
    const frame = resolveCardFrame(template, card.genre, card.cardSet);
    if (frame.kind === "generic") add(frame.url, frame.color);
    const iconColor = resolveIconColor(card.genre, card.cardSet);
    add(card.genre?.icon_url, iconColor);
    add(card.trait?.icon_url, iconColor);
  }
  return Array.from(jobs.values());
}
