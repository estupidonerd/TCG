// La carta de ejemplo de la plantilla de carta (/admin/coleccion/diseno): su forma y cómo se arma desde una fila de cards. La
// usan la página (la carta inicial) y la acción que carga la que se busca. Sin dependencias del servidor, para poder
// importarla desde el formulario (solo el tipo) y desde la acción.

import { setFrameFor, type SetFrame, type SetFrames } from "../cards/frame.ts";
import type { Genre, Trait } from "../supabase/types.ts";

export type TemplateSampleCard = {
  id: string;
  name: string;
  image_front_url: string | null;
  power: number | null;
  score: number | null;
  use_card_name_as_display: boolean;
  display_line_1: string | null;
  display_line_2: string | null;
  display_line_3: string | null;
  chapter_info: string | null;
  artist: string | null;
  cardSet: SetFrame | null;
  // Cuáles son su Género y su Rasgo: con esto la vista previa toma lo que se está editando de cada uno.
  genreId: string | null;
  traitId: string | null;
  genre: Pick<Genre, "color_hex" | "icon_url" | "frame_recolor" | "frame_color_hex"> | null;
  trait: Pick<Trait, "color_hex" | "icon_url"> | null;
  apply_art_template: boolean;
  name_shadow_intensity: number;
  name_font_size: number;
  name_line_height: number;
};

export const SAMPLE_CARD_COLUMNS =
  "id, set_id, name, image_front_url, power, score, use_card_name_as_display, display_line_1, display_line_2, display_line_3, chapter_info, artist, genre_id, trait_id, apply_art_template, name_shadow_intensity, name_font_size, name_line_height";

export function toSampleCard(
  card: Record<string, unknown>,
  genresById: Map<string, Genre>,
  traitsById: Map<string, Trait>,
  setFrames: SetFrames,
): TemplateSampleCard {
  return {
    id: card.id as string,
    cardSet: setFrameFor(setFrames, card.set_id as string),
    name: card.name as string,
    image_front_url: card.image_front_url as string | null,
    power: card.power as number | null,
    score: card.score as number | null,
    use_card_name_as_display: card.use_card_name_as_display as boolean,
    display_line_1: card.display_line_1 as string | null,
    display_line_2: card.display_line_2 as string | null,
    display_line_3: card.display_line_3 as string | null,
    chapter_info: card.chapter_info as string | null,
    artist: card.artist as string | null,
    genreId: (card.genre_id as string | null) ?? null,
    traitId: (card.trait_id as string | null) ?? null,
    genre: card.genre_id ? (genresById.get(card.genre_id as string) ?? null) : null,
    trait: card.trait_id ? (traitsById.get(card.trait_id as string) ?? null) : null,
    apply_art_template: card.apply_art_template as boolean,
    name_shadow_intensity: card.name_shadow_intensity as number,
    name_font_size: card.name_font_size as number,
    name_line_height: card.name_line_height as number,
  };
}
