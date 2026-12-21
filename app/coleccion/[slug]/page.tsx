import { notFound } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { CardDetail } from "@/components/coleccion/card-detail";
import { indexSetFrames, setFrameFor } from "@/lib/cards/frame";
import { sortCardsBySet } from "@/lib/utils/sort-cards-by-set";
import { canViewCardDetail } from "@/lib/trades/variants";
import { isSecretCard } from "@/lib/cards/secret";
import { SecretCardDetail } from "@/components/coleccion/secret-card-detail";
import type { Card, CardTemplate, Genre, Trait, GameSettings } from "@/lib/supabase/types";

export default async function CardDetailPage({
  params,
}: {
  params: Promise<{ slug: string }>;
}) {
  const { slug } = await params;
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const { data: card } = await supabase
    .from("cards")
    .select(
      "id, set_id, slug, name, description, rarity, image_front_url, print_front_url, artist, is_active, released_at, sort_order, genre_id, trait_id, power, score, is_fandom, use_card_name_as_display, display_line_1, display_line_2, display_line_3, chapter_info, apply_art_template, name_shadow_intensity, name_font_size, name_line_height, variant_of, is_secret, is_medal_reward",
    )
    .eq("slug", slug)
    .eq("is_active", true)
    .single();

  if (!card) {
    // Una carta secreta o variante activa que no tienes no se puede leer (RLS de cards), pero se sigue mostrando su ficha
    // «censurada», igual para todas y sin ningún dato: la función solo contesta sí o no. Cualquier otro caso es un 404.
    const { data: isSecretSlug } = await supabase.rpc("is_secret_card_slug", { p_slug: slug });
    if (isSecretSlug === true) return <SecretCardDetail />;
    notFound();
  }

  const typedCard = card as Card;

  // Una carta secreta (variante o marcada is_secret) que el jugador no tiene NO se puede leer (RLS de cards): la consulta
  // de arriba no la encuentra y se muestra la ficha «censurada» (ver arriba). Esta rama queda para quien sí puede leerla
  // sin tenerla (el admin): igual para todas, sin ningún dato de la carta; si la tiene, se ve como siempre.
  if (isSecretCard(typedCard)) {
    const { data: ownedRow } = await supabase
      .from("user_cards")
      .select("quantity")
      .eq("user_id", user!.id)
      .eq("card_id", typedCard.id)
      .maybeSingle();
    if (!canViewCardDetail(typedCard, (ownedRow as { quantity: number } | null)?.quantity)) return <SecretCardDetail />;
  }

  const [
    { data: genre },
    { data: trait },
    { data: settings },
    { data: userCard },
    { data: allCards },
    { data: sets },
    { data: ownedRows },
    { data: deckCardRows },
  ] = await Promise.all([
    typedCard.genre_id
      ? supabase
          .from("genres")
          .select("*")
          .eq("id", typedCard.genre_id)
          .single()
      : Promise.resolve({ data: null }),
    typedCard.trait_id
      ? supabase
          .from("traits")
          .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
          .eq("id", typedCard.trait_id)
          .single()
      : Promise.resolve({ data: null }),
    supabase
      .from("game_settings")
      .select("id, card_back_screen_url, card_back_print_url, pack_image_url, card_template")
      .eq("id", true)
      .single(),
    supabase
      .from("user_cards")
      .select("quantity, public_quantity")
      .eq("user_id", user!.id)
      .eq("card_id", typedCard.id)
      .maybeSingle(),
    // Liviano a propósito (solo lo necesario para ordenar y armar
    // anterior/siguiente), para no traer todos los datos de todas las
    // cartas activas en cada visita al detalle.
    supabase
      .from("cards")
      .select("id, slug, set_id, sort_order")
      .eq("is_active", true),
    supabase.from("card_sets").select("*").order("released_at"),
    // user_cards solo tiene filas para cartas que el usuario tiene (quantity
    // siempre > 0 por constraint), así que con que exista la fila alcanza.
    supabase.from("user_cards").select("card_id").eq("user_id", user!.id),
    // Cuánto de ESTA carta reserva alguno de mis mazos (RLS ya limita
    // deck_cards a mazos propios) -- el máximo entre mazos, no la suma,
    // mismo criterio que save_deck/set_card_public_quantity en el servidor.
    supabase.from("deck_cards").select("quantity").eq("card_id", typedCard.id),
  ]);

  const deckReserved = ((deckCardRows as { quantity: number }[] | null) ?? []).reduce(
    (max, row) => Math.max(max, row.quantity),
    0,
  );

  // Anterior/siguiente navegan solo entre las conseguidas, en el mismo
  // orden que la grilla (expansión por released_at, adentro por
  // sort_order) -- si la carta actual no está entre las conseguidas
  // (se llegó acá con el filtro "Faltantes" o "Todas"), igual busca la
  // conseguida más cercana antes/después en ese orden.
  const orderedCards = sortCardsBySet(
    (allCards ?? []) as { id: string; slug: string; set_id: string; sort_order: number }[],
    (sets ?? []) as { id: string }[],
  );
  const ownedIds = new Set((ownedRows ?? []).map((row) => row.card_id as string));
  const currentIndex = orderedCards.findIndex((c) => c.slug === slug);

  let prevSlug: string | null = null;
  for (let i = currentIndex - 1; i >= 0; i--) {
    if (ownedIds.has(orderedCards[i].id)) {
      prevSlug = orderedCards[i].slug;
      break;
    }
  }

  let nextSlug: string | null = null;
  for (let i = currentIndex + 1; i < orderedCards.length; i++) {
    if (ownedIds.has(orderedCards[i].id)) {
      nextSlug = orderedCards[i].slug;
      break;
    }
  }

  return (
    <CardDetail
      card={typedCard}
      genre={genre as Genre | null}
      trait={trait as Trait | null}
      cardBackUrl={(settings as GameSettings | null)?.card_back_screen_url ?? null}
      cardTemplate={(settings as GameSettings | null)?.card_template as CardTemplate | null}
      cardSet={setFrameFor(indexSetFrames(sets), typedCard.set_id)}
      quantity={userCard?.quantity ?? 0}
      publicQuantity={userCard?.public_quantity ?? 0}
      deckReserved={deckReserved}
      prevSlug={prevSlug}
      nextSlug={nextSlug}
    />
  );
}
