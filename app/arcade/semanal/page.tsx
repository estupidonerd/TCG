import { ChallengeTab } from "@/components/challenges/challenge-tab";
import { WeeklyChallenge } from "@/components/challenges/weekly/weekly-challenge";
import { createClient } from "@/lib/supabase/server";
import { indexSetFrames } from "@/lib/cards/frame";
import type { CardTemplate, GameSettings, Genre, Trait } from "@/lib/supabase/types";

// La subpestaña Semanal. Lee de la base lo que hace falta para dibujar la carta de la semana
// (la plantilla y los géneros y rasgos); la semana del jugador la pide la pantalla.
export default async function WeeklyChallengePage() {
  const supabase = await createClient();
  const [{ data: settings }, { data: genres }, { data: traits }, { data: sets }] = await Promise.all([
    supabase.from("game_settings").select("card_template").eq("id", true).single(),
    supabase.from("genres").select("*").order("sort_order"),
    supabase.from("traits").select("*").order("sort_order"),
    supabase.from("card_sets").select("*"),
  ]);

  return (
    <ChallengeTab slot="weekly">
      <WeeklyChallenge
        cardTemplate={(settings as GameSettings | null)?.card_template as CardTemplate | null}
        setFrames={indexSetFrames(sets)}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
      />
    </ChallengeTab>
  );
}
