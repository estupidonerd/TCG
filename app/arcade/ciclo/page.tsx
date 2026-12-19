import { ChallengeTab } from "@/components/challenges/challenge-tab";
import { LegendaryChallenge } from "@/components/challenges/legendary/legendary-challenge";
import { createClient } from "@/lib/supabase/server";
import { indexSetFrames } from "@/lib/cards/frame";
import type { LegendaryState } from "@/lib/shop/types";
import type { CardTemplate, GameSettings, Genre, TradeDefault, Trait } from "@/lib/supabase/types";

// La subpestaña Ciclo (la legendaria del ciclo). Lee la legendaria del ciclo actual (la imagen especial del ciclo, si
// existe, reemplaza a la del banner) y lo que hace falta para dibujar la carta y revelarla al comprar.
// Mientras ningún ciclo tenga carta se ve el «Muy pronto» de siempre; si hay ciclos pero el actual no
// tiene, se ve «Este ciclo no hay legendaria».
export default async function LegendaryPage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: state }, { data: settings }, { data: genres }, { data: traits }, { data: sets }, { data: profile }] = await Promise.all([
    supabase.rpc("get_my_legendary"),
    supabase.from("game_settings").select("card_template, card_back_screen_url").eq("id", true).single(),
    supabase.from("genres").select("*").order("sort_order"),
    supabase.from("traits").select("*").order("sort_order"),
    supabase.from("card_sets").select("*"),
    user
      ? supabase.from("profiles").select("trade_default").eq("id", user.id).single()
      : Promise.resolve({ data: null }),
  ]);
  const legendary = (state as LegendaryState | null) ?? null;
  const s = settings as Pick<GameSettings, "card_template" | "card_back_screen_url"> | null;

  return (
    <ChallengeTab slot="cycle" join bannerImageOverride={legendary?.banner_url ?? null}>
      {legendary?.any_cycle ? (
        <LegendaryChallenge
          initial={legendary}
          cardTemplate={(s?.card_template as CardTemplate | null) ?? null}
          setFrames={indexSetFrames(sets)}
          genres={(genres as Genre[] | null) ?? []}
          traits={(traits as Trait[] | null) ?? []}
          cardBackUrl={s?.card_back_screen_url ?? null}
          tradeDefault={((profile?.trade_default as TradeDefault | undefined) ?? "publicas") as TradeDefault}
        />
      ) : undefined}
    </ChallengeTab>
  );
}
