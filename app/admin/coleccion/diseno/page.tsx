import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createClient } from "@/lib/supabase/server";
import { SAMPLE_CARD_COLUMNS, toSampleCard } from "@/lib/admin/sample-cards";
import { indexSetFrames } from "@/lib/cards/frame";
import { normalizeCardTemplate } from "@/lib/cards/template";
import { fetchAllPages } from "@/lib/utils/paginate";
import type { GameSettings, Genre, Trait } from "@/lib/supabase/types";
import { DisenoWorkspace } from "./diseno-workspace";

export const metadata = { title: "Diseño" };

export default async function DisenoPage() {
  await requireAdminOrRedirect();

  const supabase = await createClient();
  const [{ data: settings }, { data: genres }, { data: traits }, { data: sampleCardsData }, { data: sets }] =
    await Promise.all([
      supabase.from("game_settings").select("card_template, card_name_font_url").eq("id", true).single(),
      supabase.from("genres").select("*").order("sort_order"),
      supabase.from("traits").select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url").order("sort_order"),
      // La carta de ejemplo con la que arranca la vista previa (la primera con imagen, activas primero). Las demás se
      // buscan por nombre.
      supabase
        .from("cards")
        .select(SAMPLE_CARD_COLUMNS)
        .not("image_front_url", "is", null)
        .order("is_active", { ascending: false })
        .order("sort_order")
        .limit(1),
      supabase.from("card_sets").select("*"),
    ]);

  const typedSettings = settings as Pick<GameSettings, "card_template" | "card_name_font_url"> | null;
  const typedGenres = (genres ?? []) as Genre[];
  const typedTraits = (traits ?? []) as Trait[];

  const firstSample = (sampleCardsData ?? [])[0];
  const initialSample = firstSample
    ? toSampleCard(
        firstSample as unknown as Record<string, unknown>,
        new Map(typedGenres.map((genre) => [genre.id, genre])),
        new Map(typedTraits.map((trait) => [trait.id, trait])),
        indexSetFrames(sets),
      )
    : null;

  // Todas las cartas con imagen, para el buscador de la carta de ejemplo (por páginas: Supabase corta en 1.000).
  const sampleOptions = await fetchAllPages<{ id: string; name: string }>(async (from, to) => {
    const { data, error } = await supabase
      .from("cards")
      .select("id, name")
      .not("image_front_url", "is", null)
      .order("name")
      .order("id")
      .range(from, to);
    return { data: data as { id: string; name: string }[] | null, error };
  });

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Diseño</h1>
      <DisenoWorkspace
        genres={typedGenres}
        traits={typedTraits}
        // Convierte al formato nuevo (centro x/y) lo que esté guardado con el viejo (offsets), sin cambiar cómo se ve
        // la carta. Lo guardado no cambia hasta que se guarde la plantilla.
        initialTemplate={normalizeCardTemplate(typedSettings?.card_template)}
        initialFontUrl={typedSettings?.card_name_font_url ?? null}
        initialSample={initialSample}
        sampleOptions={sampleOptions}
      />
    </div>
  );
}
