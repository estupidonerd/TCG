import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getCardArtContext } from "@/lib/supabase/card-art";
import { setFrameFor } from "@/lib/cards/frame";
import { DeckBuilder } from "@/app/mazos/deck-builder";
import type { BuilderCard } from "@/app/mazos/deck-builder";

export default async function NuevoMazoPage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const [{ count }, { data: settings }] = await Promise.all([
    supabase.from("decks").select("id", { count: "exact", head: true }).eq("user_id", user!.id),
    supabase.from("game_settings").select("max_decks_per_user").eq("id", true).single(),
  ]);

  // Mismo límite que aplica save_deck en el servidor: en el límite (o por
  // encima) se vuelve a la lista, que muestra "Llegaste al máximo de mazos".
  if ((count ?? 0) >= ((settings?.max_decks_per_user as number | undefined) ?? 1)) {
    redirect("/mazos");
  }

  const [{ data: userCards }, { data: cards }, { data: genres }, { data: traits }, cardArt] =
    await Promise.all([
      supabase.from("user_cards").select("card_id, quantity").eq("user_id", user!.id).gt("quantity", 0),
      supabase
        .from("cards")
        .select(
          "id, set_id, slug, name, rarity, image_front_url, genre_id, trait_id, power, score, use_card_name_as_display, display_line_1, display_line_2, display_line_3, apply_art_template, name_shadow_intensity, name_font_size, name_line_height",
        )
        .eq("is_active", true),
      supabase.from("genres").select("id, name, sort_order").order("sort_order"),
      supabase.from("traits").select("id, name, sort_order").order("sort_order"),
      getCardArtContext(supabase),
    ]);

  const ownedMap = new Map(
    ((userCards as { card_id: string; quantity: number }[] | null) ?? []).map((r) => [
      r.card_id,
      r.quantity,
    ]),
  );

  const myCards: BuilderCard[] = (
    (cards as (Omit<BuilderCard, "owned" | "genre" | "trait" | "cardSet"> & { set_id: string })[] | null) ?? []
  )
    .filter((c) => ownedMap.has(c.id))
    .map((c) => ({
      ...c,
      owned: ownedMap.get(c.id)!,
      cardSet: setFrameFor(cardArt.setFrames, c.set_id),
      genre: c.genre_id ? (cardArt.genresById.get(c.genre_id) ?? null) : null,
      trait: c.trait_id ? (cardArt.traitsById.get(c.trait_id) ?? null) : null,
    }));

  return (
    <main className="min-h-svh px-4 py-8 sm:px-6">
      <DeckBuilder
        deckId={null}
        initialName=""
        initialSelection={{}}
        myCards={myCards}
        genres={(genres as { id: string; name: string }[] | null) ?? []}
        traits={(traits as { id: string; name: string }[] | null) ?? []}
        cardTemplate={cardArt.cardTemplate}
      />
    </main>
  );
}
