import { ChallengeTab } from "@/components/challenges/challenge-tab";
import { ForgeChallenge } from "@/components/challenges/forge/forge-challenge";
import { createClient } from "@/lib/supabase/server";
import { indexSetFrames } from "@/lib/cards/frame";
import type { CardTemplate, GameSettings, Genre, TradeDefault, Trait } from "@/lib/supabase/types";

// La subpestaña Forja. Lee de la base lo que hace falta para dibujar las cartas y revelar el
// resultado (plantilla, dorso, géneros, rasgos y la preferencia de intercambio); lo demás lo pide
// la pantalla.
export default async function ForgePage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: settings }, { data: genres }, { data: traits }, { data: sets }, { data: profile }] = await Promise.all([
    supabase.from("game_settings").select("card_template, card_back_screen_url").eq("id", true).single(),
    supabase.from("genres").select("*").order("sort_order"),
    supabase.from("traits").select("*").order("sort_order"),
    supabase.from("card_sets").select("*"),
    user
      ? supabase.from("profiles").select("trade_default").eq("id", user.id).single()
      : Promise.resolve({ data: null }),
  ]);
  const s = settings as Pick<GameSettings, "card_template" | "card_back_screen_url"> | null;

  return (
    <ChallengeTab slot="forge" join>
      <ForgeChallenge
        cardTemplate={(s?.card_template as CardTemplate | null) ?? null}
        setFrames={indexSetFrames(sets)}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
        cardBackUrl={s?.card_back_screen_url ?? null}
        tradeDefault={((profile?.trade_default as TradeDefault | undefined) ?? "publicas") as TradeDefault}
      />
    </ChallengeTab>
  );
}
