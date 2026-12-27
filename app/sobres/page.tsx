import { createClient } from "@/lib/supabase/server";
import { indexSetFrames } from "@/lib/cards/frame";
import { SobresView } from "./sobres-view";
import type { GameSettings, Genre, Trait } from "@/lib/supabase/types";

export const metadata = { title: "Mis sobres" };

export default async function SobresPage() {
  const supabase = await createClient();
  const [{ data: settings }, { data: genres }, { data: traits }, { data: sets }] = await Promise.all([
    supabase.from("game_settings").select("card_back_screen_url, card_template").eq("id", true).single(),
    supabase.from("genres").select("*").order("sort_order"),
    supabase
      .from("traits")
      .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
      .order("sort_order"),
    supabase.from("card_sets").select("*"),
  ]);
  const typedSettings = settings as Pick<GameSettings, "card_back_screen_url" | "card_template"> | null;

  // Sin padding ni fondo propios: la apertura de sobre ocupa toda la pantalla y cada estado controla el suyo.
  return (
    <main className="min-h-[70svh]">
      <SobresView
        cardBackUrl={typedSettings?.card_back_screen_url ?? null}
        cardTemplate={typedSettings?.card_template ?? null}
        setFrames={indexSetFrames(sets)}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
      />
    </main>
  );
}
