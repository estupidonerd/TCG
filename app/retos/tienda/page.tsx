import { ChallengeTab } from "@/components/challenges/challenge-tab";
import { ShopChallenge } from "@/components/challenges/shop/shop-challenge";
import { createClient } from "@/lib/supabase/server";
import type { CardTemplate, GameSettings, Genre, TradeDefault, Trait } from "@/lib/supabase/types";

// La subpestaña Tienda. Lee de la base lo que hace falta para revelar lo comprado (plantilla,
// dorso, géneros, rasgos y la preferencia de intercambio); los artículos los pide la pantalla.
export default async function ShopPage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: settings }, { data: genres }, { data: traits }, { data: profile }] = await Promise.all([
    supabase.from("game_settings").select("card_template, card_back_screen_url").eq("id", true).single(),
    supabase.from("genres").select("*").order("sort_order"),
    supabase.from("traits").select("*").order("sort_order"),
    user
      ? supabase.from("profiles").select("trade_default").eq("id", user.id).single()
      : Promise.resolve({ data: null }),
  ]);
  const s = settings as Pick<GameSettings, "card_template" | "card_back_screen_url"> | null;

  return (
    <ChallengeTab slot="shop">
      <ShopChallenge
        cardTemplate={(s?.card_template as CardTemplate | null) ?? null}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
        cardBackUrl={s?.card_back_screen_url ?? null}
        tradeDefault={((profile?.trade_default as TradeDefault | undefined) ?? "publicas") as TradeDefault}
      />
    </ChallengeTab>
  );
}
