import { ChallengeTab } from "@/components/challenges/challenge-tab";
import { SeasonChallenge } from "@/components/challenges/seasons/season-challenge";
import { createClient } from "@/lib/supabase/server";
import { indexSetFrames } from "@/lib/cards/frame";
import type { PastSeason, SeasonProgress } from "@/lib/seasons/types";
import type { CardTemplate, GameSettings, Genre, Trait } from "@/lib/supabase/types";

// La subpestaña Temporada. El banner (con la imagen especial cuando el admin la activa al anunciar) lo dibuja
// ChallengeTab. Lee el avance del jugador y sus temporadas pasadas; si todavía no hay ninguna (o la base no tiene
// las temporadas), queda el «Muy pronto» de siempre.
export default async function SeasonPage() {
  const supabase = await createClient();
  const [{ data: progress }, { data: past }, { data: settings }, { data: genres }, { data: traits }, { data: sets }] = await Promise.all([
    supabase.rpc("get_my_season_progress"),
    supabase.rpc("get_my_past_seasons"),
    supabase.from("game_settings").select("card_template").eq("id", true).single(),
    supabase.from("genres").select("*").order("sort_order"),
    supabase.from("traits").select("*").order("sort_order"),
    supabase.from("card_sets").select("*"),
  ]);
  const data = (progress as SeasonProgress | null) ?? null;
  const pastSeasons = (past as PastSeason[] | null) ?? [];
  const hasContent = Boolean(data && (data.season || data.previous || pastSeasons.length > 0));

  return (
    <ChallengeTab slot="season" join>
      {data && hasContent ? (
        <SeasonChallenge
          initial={data}
          past={pastSeasons}
          cardTemplate={((settings as Pick<GameSettings, "card_template"> | null)?.card_template as CardTemplate | null) ?? null}
          setFrames={indexSetFrames(sets)}
          genres={(genres as Genre[] | null) ?? []}
          traits={(traits as Trait[] | null) ?? []}
        />
      ) : undefined}
    </ChallengeTab>
  );
}
