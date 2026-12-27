import { notFound } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { CardForm } from "../card-form";
import { MedalMark } from "./medal-mark";
import { loadBaseCardOptions } from "@/lib/supabase/base-cards";
import type {
  Card,
  CardSet,
  CardTemplate,
  GameSettings,
  Genre,
  Trait,
} from "@/lib/supabase/types";

const SIGNED_URL_TTL_SECONDS = 60 * 10;

export default async function EditCardPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  // Esta página lee con la service_role (archivo de impresión y medallas): comprueba el rol ella misma.
  await requireAdminOrRedirect();
  const { id } = await params;
  const supabase = await createClient();

  const [
    { data: card },
    { data: sets },
    { data: genres },
    { data: traits },
    { data: settings },
    baseCards,
  ] = await Promise.all([
      supabase
        .from("cards")
        .select(
          "id, set_id, slug, name, description, rarity, image_front_url, print_front_url, artist, is_active, released_at, sort_order, genre_id, trait_id, power, score, is_fandom, use_card_name_as_display, display_line_1, display_line_2, display_line_3, chapter_info, apply_art_template, name_shadow_intensity, name_font_size, name_line_height, variant_of, is_secret, is_medal_reward",
        )
        .eq("id", id)
        .single(),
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
      // Excluye la carta que se está editando: no puede ser variante de sí
      // misma (la base también lo rechaza con un check constraint, esto
      // solo evita que aparezca como opción elegible en el buscador).
      loadBaseCardOptions(supabase, id),
    ]);

  if (!card) notFound();

  const typedCard = card as Card;

  // card-print es privado: print_front_url guarda el path dentro del
  // bucket, no una URL usable directamente. Para mostrar la previsualización
  // de lo ya guardado hace falta una signed URL, generada acá con el
  // cliente service_role (por eso el guard está al principio).
  const admin = createAdminClient();
  const printFrontSigned = typedCard.print_front_url
    ? await admin.storage
        .from("card-print")
        .createSignedUrl(typedCard.print_front_url, SIGNED_URL_TTL_SECONDS)
    : null;

  // Carta de medalla: qué medallas la tienen de recompensa (medals solo la lee service_role).
  const medalNames = typedCard.is_medal_reward
    ? (((await admin.from("medals").select("name").eq("reward_card_id", id).order("name")).data ?? []) as { name: string }[]).map((m) => m.name)
    : [];

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Editar carta</h1>
      {typedCard.is_medal_reward && <MedalMark cardId={id} medals={medalNames} isActive={typedCard.is_active} />}
      <CardForm
        initialCard={typedCard}
        sets={(sets as CardSet[] | null) ?? []}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
        baseCardOptions={baseCards}
        initialPrintFrontPreviewUrl={printFrontSigned?.data?.signedUrl ?? null}
        cardTemplate={(settings as GameSettings | null)?.card_template as CardTemplate | null}
      />
    </div>
  );
}
