import { createClient } from "@/lib/supabase/server";
import { RegalosView } from "./regalos-view";
import type { GameSettings, Genre, MyGifts, Trait } from "@/lib/supabase/types";

export default async function RegalosPage() {
  const supabase = await createClient();
  const [{ data: gifts, error }, { data: settings }, { data: genres }, { data: traits }] =
    await Promise.all([
      supabase.rpc("get_my_gifts"),
      supabase
        .from("game_settings")
        .select("id, card_back_screen_url, card_template")
        .eq("id", true)
        .single(),
      supabase
        .from("genres")
        .select(
          "id, slug, name, sort_order, base_ability_name, base_ability_text, fandom_ability_name, fandom_ability_text, color_hex, icon_url",
        )
        .order("sort_order"),
      supabase
        .from("traits")
        .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
        .order("sort_order"),
    ]);

  const typedSettings = settings as GameSettings | null;
  const myGifts: MyGifts = (gifts as MyGifts | null) ?? { pending_count: 0, pending: [], opened: [] };

  return (
    <main className="min-h-svh">
      <RegalosView
        gifts={myGifts}
        loadError={error ? "No pudimos cargar tus regalos. Intenta de nuevo en un momento." : null}
        cardBackUrl={typedSettings?.card_back_screen_url ?? null}
        cardTemplate={typedSettings?.card_template ?? null}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
      />
    </main>
  );
}
