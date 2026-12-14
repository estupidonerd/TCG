import { ChallengeTab } from "@/components/challenges/challenge-tab";
import { DailyChallenge } from "@/components/challenges/daily/daily-challenge";
import { createClient } from "@/lib/supabase/server";
import type { DailyInfo } from "@/lib/challenges/daily/types";

// Lo que cuenta la pantalla de entrada (monedas y tiempo) sale de los ajustes que
// edita el admin; si no se pueden leer, la pantalla simplemente no los menciona.
async function getDailyInfo(): Promise<DailyInfo | null> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("game_settings")
    .select("daily_coins_per_correct, daily_perfect_bonus, daily_seconds_per_question")
    .eq("id", true)
    .single();
  if (error || !data) return null;
  return {
    coinsPerCorrect: Number(data.daily_coins_per_correct ?? 0),
    perfectBonus: Number(data.daily_perfect_bonus ?? 0),
    secondsPerQuestion: Number(data.daily_seconds_per_question ?? 0),
  };
}

export default async function DailyChallengePage() {
  const info = await getDailyInfo();
  return (
    <ChallengeTab slot="daily">
      <div className="px-4 pt-6 sm:px-6">
        <DailyChallenge info={info} />
      </div>
    </ChallengeTab>
  );
}
