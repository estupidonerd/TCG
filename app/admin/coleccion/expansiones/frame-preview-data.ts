import type { createClient } from "@/lib/supabase/server";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";
import type { FramePreviewData } from "./frame-fields";

// Lo que necesita la vista previa del marco en el editor de expansiones: la plantilla y el primer género y
// el primer rasgo que tengan ícono, para que se vea de qué color quedan.
export async function getFramePreviewData(
  supabase: Awaited<ReturnType<typeof createClient>>,
): Promise<FramePreviewData> {
  const [{ data: settings }, { data: genres }, { data: traits }] = await Promise.all([
    supabase.from("game_settings").select("card_template").eq("id", true).single(),
    supabase.from("genres").select("*").not("icon_url", "is", null).not("color_hex", "is", null).order("sort_order").limit(1),
    supabase.from("traits").select("*").not("icon_url", "is", null).order("sort_order").limit(1),
  ]);
  return {
    template: (settings?.card_template as CardTemplate | null) ?? null,
    genre: ((genres ?? [])[0] as Genre | undefined) ?? null,
    trait: ((traits ?? [])[0] as Trait | undefined) ?? null,
  };
}
