import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { SettingsForm } from "./settings-form";
import { GenresForm } from "./genres-form";
import { TraitsForm } from "./traits-form";
import { CardTemplateForm, type TemplateSampleCard } from "./card-template-form";
import { TestClockSection } from "./test-clock-section";
import { DeckLimitForm } from "./deck-limit-form";
import { isTestEnv } from "@/lib/config/app-env";
import { indexSetFrames, setFrameFor } from "@/lib/cards/frame";
import { normalizeCardTemplate } from "@/lib/cards/template";
import type { GameSettings, Genre, Trait } from "@/lib/supabase/types";

const SIGNED_URL_TTL_SECONDS = 60 * 10;

export default async function AdminAjustesPage() {
  // Esta página usa el cliente service_role para generar la signed URL del
  // dorso de impresión (bucket privado). Se repite el guard acá -no solo
  // confiar en el layout- por la misma razón que en /admin/codes/stats:
  // Next puede renderizar esta página en paralelo con el layout.
  await requireAdminOrRedirect();

  const supabase = await createClient();
  const [{ data: settings }, { data: genres }, { data: traits }, { data: sampleCardsData }, { data: sets }] =
    await Promise.all([
      supabase
        .from("game_settings")
        .select(
          "id, card_back_screen_url, card_back_print_url, postal_back_print_url, pack_image_url, card_template, card_name_font_url, max_decks_per_user",
        )
        .eq("id", true)
        .single(),
      supabase.from("genres").select("*").order("sort_order"),
      supabase
        .from("traits")
        .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
        .order("sort_order"),
      supabase
        .from("cards")
        .select(
          "id, set_id, name, image_front_url, power, score, use_card_name_as_display, display_line_1, display_line_2, display_line_3, chapter_info, artist, genre_id, trait_id, apply_art_template, name_shadow_intensity, name_font_size, name_line_height",
        )
        .eq("is_active", true)
        .not("image_front_url", "is", null)
        .order("sort_order")
        .limit(20),
      supabase.from("card_sets").select("*"),
    ]);
  const setFrames = indexSetFrames(sets);

  const typedSettings = settings as GameSettings | null;
  const typedGenres = (genres ?? []) as Genre[];
  const typedTraits = (traits ?? []) as Trait[];
  const genresById = new Map(typedGenres.map((genre) => [genre.id, genre]));
  const traitsById = new Map(typedTraits.map((trait) => [trait.id, trait]));

  const sampleCards: TemplateSampleCard[] = (sampleCardsData ?? []).map((card) => ({
    id: card.id as string,
    cardSet: setFrameFor(setFrames, card.set_id as string),
    name: card.name as string,
    image_front_url: card.image_front_url as string | null,
    power: card.power as number | null,
    score: card.score as number | null,
    use_card_name_as_display: card.use_card_name_as_display as boolean,
    display_line_1: card.display_line_1 as string | null,
    display_line_2: card.display_line_2 as string | null,
    display_line_3: card.display_line_3 as string | null,
    chapter_info: card.chapter_info as string | null,
    artist: card.artist as string | null,
    genre: card.genre_id ? (genresById.get(card.genre_id as string) ?? null) : null,
    trait: card.trait_id ? (traitsById.get(card.trait_id as string) ?? null) : null,
    apply_art_template: card.apply_art_template as boolean,
    name_shadow_intensity: card.name_shadow_intensity as number,
    name_font_size: card.name_font_size as number,
    name_line_height: card.name_line_height as number,
  }));

  const admin = createAdminClient();
  const [printSigned, postalBackSigned] = await Promise.all([
    typedSettings?.card_back_print_url
      ? admin.storage
          .from("card-print")
          .createSignedUrl(typedSettings.card_back_print_url, SIGNED_URL_TTL_SECONDS)
      : Promise.resolve(null),
    typedSettings?.postal_back_print_url
      ? admin.storage
          .from("card-print")
          .createSignedUrl(typedSettings.postal_back_print_url, SIGNED_URL_TTL_SECONDS)
      : Promise.resolve(null),
  ]);

  return (
    <div className="flex flex-col gap-10">
      <div className="flex flex-col gap-4">
        <h1 className="text-2xl">Ajustes del juego</h1>
        <SettingsForm
          initialScreenUrl={typedSettings?.card_back_screen_url ?? null}
          initialPrintPreviewUrl={printSigned?.data?.signedUrl ?? null}
          initialPostalBackPreviewUrl={postalBackSigned?.data?.signedUrl ?? null}
          initialPackImageUrl={typedSettings?.pack_image_url ?? null}
        />
      </div>

      <DeckLimitForm initialMax={typedSettings?.max_decks_per_user ?? 1} />

      <GenresForm genres={typedGenres} marcoUrl={typedSettings?.card_template?.marco_url ?? null} />
      <TraitsForm traits={typedTraits} />
      <CardTemplateForm
        // Convierte al formato nuevo (centro x/y) lo que esté guardado con el viejo (offsets),
        // sin cambiar cómo se ve la carta. Lo guardado no cambia hasta que se guarde la plantilla.
        initialTemplate={normalizeCardTemplate(typedSettings?.card_template)}
        initialFontUrl={typedSettings?.card_name_font_url ?? null}
        sampleCards={sampleCards}
      />

      {isTestEnv && <TestClockSection />}
    </div>
  );
}
