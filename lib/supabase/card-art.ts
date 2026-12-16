import type { createClient } from "./server";
import type { CardTemplate, Genre, Trait } from "./types";
import { indexSetFrames } from "@/lib/cards/frame";

const TRAIT_COLUMNS = "id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url";

// El jugador siempre ve la carta completa (marco, íconos, Poder, Score) en
// cualquier lugar donde aparezca -- colección, sobre, intercambios, mazos.
// La única excepción es la vista de impresión tipo postal. Este helper
// centraliza el fetch de género/rasgo (con color_hex/icon_url), la plantilla
// general y el marco de cada expansión, en vez de repetir las mismas
// consultas en cada page.tsx.
//
// genres y card_sets se leen con select("*") a propósito: son pocas filas y
// así la pantalla no se rompe si las columnas de marco todavía no existen en
// esta base (antes de la migración o después de un rollback).
export async function getCardArtContext(supabase: Awaited<ReturnType<typeof createClient>>) {
  const [{ data: genres }, { data: traits }, { data: settings }, { data: sets }] = await Promise.all([
    supabase.from("genres").select("*").order("sort_order"),
    supabase.from("traits").select(TRAIT_COLUMNS).order("sort_order"),
    supabase.from("game_settings").select("card_template").eq("id", true).single(),
    supabase.from("card_sets").select("*"),
  ]);

  const genresById = new Map(((genres ?? []) as Genre[]).map((g) => [g.id, g]));
  const traitsById = new Map(((traits ?? []) as Trait[]).map((t) => [t.id, t]));
  const cardTemplate = (settings?.card_template as CardTemplate | null) ?? null;
  const setFrames = indexSetFrames(sets);

  return { genresById, traitsById, cardTemplate, setFrames };
}
