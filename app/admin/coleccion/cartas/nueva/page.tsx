import { createClient } from "@/lib/supabase/server";
import { CardForm } from "../card-form";
import { loadBaseCardOptions } from "@/lib/supabase/base-cards";
import type {
  CardSet,
  CardTemplate,
  GameSettings,
  Genre,
  Trait,
} from "@/lib/supabase/types";

export default async function NewCardPage() {
  const supabase = await createClient();
  const [{ data: sets }, { data: genres }, { data: traits }, { data: settings }, baseCards] =
    await Promise.all([
      supabase
        .from("card_sets")
        .select("*")
        .order("name"),
      supabase
        .from("genres")
        .select("*")
        .order("sort_order"),
      supabase
        .from("traits")
        .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
        .order("sort_order"),
      supabase.from("game_settings").select("card_template").eq("id", true).single(),
      loadBaseCardOptions(supabase),
    ]);

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Nueva carta</h1>
      <CardForm
        sets={(sets as CardSet[] | null) ?? []}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
        baseCardOptions={baseCards}
        cardTemplate={(settings as GameSettings | null)?.card_template as CardTemplate | null}
      />
    </div>
  );
}
