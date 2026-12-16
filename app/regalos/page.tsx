import { createClient } from "@/lib/supabase/server";
import { indexSetFrames } from "@/lib/cards/frame";
import { RegalosView } from "./regalos-view";
import type { GameSettings, Genre, MyGifts, Trait } from "@/lib/supabase/types";

export default async function RegalosPage() {
  const supabase = await createClient();
  const [{ data: gifts, error }, { data: settings }, { data: genres }, { data: traits }, { data: sets }] =
    await Promise.all([
      supabase.rpc("get_my_gifts"),
      supabase
        .from("game_settings")
        .select("id, card_back_screen_url, card_template")
        .eq("id", true)
        .single(),
      supabase.from("genres").select("*").order("sort_order"),
      supabase
        .from("traits")
        .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
        .order("sort_order"),
      supabase.from("card_sets").select("*"),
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
        setFrames={indexSetFrames(sets)}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
      />
    </main>
  );
}
