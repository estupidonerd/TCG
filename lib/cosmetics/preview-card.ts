// La CARTA REAL de las vistas previas de los cosméticos (Ajustes del jugador y admin de Skins y dorsos): se dibuja con los
// mismos componentes que el detalle (imagen, marco oficial, capa de la carta y borde de rareza) y el cover encima.
// Aquí se arma qué carta se usa y con qué datos. Las lecturas usan el cliente que se les pase (el del jugador, con su
// RLS, o el de servicio en el admin).
import type { SupabaseClient } from "@supabase/supabase-js";
import { indexSetFrames } from "../cards/frame.ts";
import { sortCardsBySet } from "../utils/sort-cards-by-set.ts";
import { SAMPLE_CARD_COLUMNS, toSampleCard, type TemplateSampleCard } from "../admin/sample-cards.ts";
import type { CardTemplate, Genre, Rarity, Trait } from "../supabase/types.ts";

export type PreviewCardData = TemplateSampleCard & { rarity: Rarity };
export type PreviewCard = { card: PreviewCardData; template: CardTemplate | null };

const COLUMNS = `${SAMPLE_CARD_COLUMNS}, rarity, set_id, sort_order`;
const TRAIT_COLUMNS = "id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url";

// Lo común: la plantilla de carta, los géneros, los rasgos y las expansiones (para el marco de cada una).
async function loadShared(supabase: SupabaseClient) {
  const [{ data: settings }, { data: genres }, { data: traits }, { data: sets }] = await Promise.all([
    supabase.from("game_settings").select("card_template").eq("id", true).single(),
    supabase.from("genres").select("*"),
    supabase.from("traits").select(TRAIT_COLUMNS),
    supabase.from("card_sets").select("*").order("released_at"),
  ]);
  return {
    template: ((settings as { card_template: CardTemplate | null } | null)?.card_template ?? null) as CardTemplate | null,
    genresById: new Map(((genres ?? []) as Genre[]).map((g) => [g.id, g])),
    traitsById: new Map(((traits ?? []) as Trait[]).map((t) => [t.id, t])),
    sets: (sets ?? []) as { id: string }[],
  };
}

function build(row: Record<string, unknown>, shared: Awaited<ReturnType<typeof loadShared>>): PreviewCard {
  const base = toSampleCard(row, shared.genresById, shared.traitsById, indexSetFrames(shared.sets));
  return { card: { ...base, rarity: row.rarity as Rarity }, template: shared.template };
}

// Para el jugador: la primera carta de su colección (en el orden de la Colección: expansión por fecha y, dentro, por
// sort_order). Si no tiene ninguna, la primera carta activa, no secreta y no variante (las demás las oculta la RLS).
export async function loadPlayerPreviewCard(supabase: SupabaseClient, userId: string): Promise<PreviewCard | null> {
  const shared = await loadShared(supabase);
  const { data: owned } = await supabase.from("user_cards").select("card_id").eq("user_id", userId);
  const ids = ((owned ?? []) as { card_id: string }[]).map((r) => r.card_id);
  if (ids.length > 0) {
    const { data } = await supabase
      .from("cards")
      .select(COLUMNS)
      .in("id", ids.slice(0, 300))
      .not("image_front_url", "is", null);
    const rows = (data ?? []) as unknown as (Record<string, unknown> & { set_id: string; sort_order: number })[];
    const first = sortCardsBySet(rows, shared.sets)[0];
    if (first) return build(first, shared);
  }
  const { data: fallback } = await supabase
    .from("cards")
    .select(COLUMNS)
    .eq("is_active", true)
    .is("variant_of", null)
    .not("image_front_url", "is", null)
    .order("sort_order")
    .limit(1);
  const row = (fallback ?? [])[0] as Record<string, unknown> | undefined;
  return row ? build(row, shared) : null;
}

// Para el admin: la carta de ejemplo de siempre (la primera con imagen, las activas primero; la misma con la que
// arranca la vista previa de la plantilla en /admin/sitio/ajustes).
export async function loadAdminPreviewCard(supabase: SupabaseClient): Promise<PreviewCard | null> {
  const shared = await loadShared(supabase);
  const { data } = await supabase
    .from("cards")
    .select(COLUMNS)
    .not("image_front_url", "is", null)
    .order("is_active", { ascending: false })
    .order("sort_order")
    .limit(1);
  const row = (data ?? [])[0] as Record<string, unknown> | undefined;
  return row ? build(row, shared) : null;
}
