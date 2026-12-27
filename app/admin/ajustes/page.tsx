import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { SettingsForm } from "./settings-form";
import { GenresForm } from "./genres-form";
import { TraitsForm } from "./traits-form";
import { CardTemplateForm } from "./card-template-form";
import { SAMPLE_CARD_COLUMNS, toSampleCard } from "@/lib/admin/sample-cards";
import { TestClockSection } from "./test-clock-section";
import { DeckLimitForm } from "./deck-limit-form";
import { PackDrawWeightsForm } from "./pack-draw-weights-form";
import { MedalsSinceForm } from "./medals-since-form";
import { HelpSettingsForm } from "./help-settings-form";
import { HomeBrandForm } from "./home-brand-form";
import { getHomeBrand } from "@/lib/home/get-brand";
import { isoToColombiaLocal } from "@/lib/shop/admin";
import { isTestEnv } from "@/lib/config/app-env";
import { indexSetFrames } from "@/lib/cards/frame";
import { normalizeCardTemplate } from "@/lib/cards/template";
import { fetchAllPages } from "@/lib/utils/paginate";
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
          "id, card_back_screen_url, card_back_print_url, postal_back_print_url, pack_image_url, card_template, card_name_font_url, max_decks_per_user, variant_draw_weight, weekly_featured_multiplier, medals_count_since",
        )
        .eq("id", true)
        .single(),
      supabase.from("genres").select("*").order("sort_order"),
      supabase
        .from("traits")
        .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
        .order("sort_order"),
      // La carta de ejemplo con la que arranca la vista previa (la primera con imagen, activas primero). Las demás se
      // buscan por nombre desde el formulario.
      supabase
        .from("cards")
        .select(SAMPLE_CARD_COLUMNS)
        .not("image_front_url", "is", null)
        .order("is_active", { ascending: false })
        .order("sort_order")
        .limit(1),
      supabase.from("card_sets").select("*"),
    ]);
  const setFrames = indexSetFrames(sets);

  const typedSettings = settings as GameSettings | null;
  const typedGenres = (genres ?? []) as Genre[];
  const typedTraits = (traits ?? []) as Trait[];
  const genresById = new Map(typedGenres.map((genre) => [genre.id, genre]));
  const traitsById = new Map(typedTraits.map((trait) => [trait.id, trait]));

  const firstSample = (sampleCardsData ?? [])[0];
  const initialSample = firstSample
    ? toSampleCard(firstSample as unknown as Record<string, unknown>, genresById, traitsById, setFrames)
    : null;

  // Todas las cartas con imagen, para el buscador de la carta de ejemplo (por páginas: Supabase corta en 1.000).
  const sampleOptions = await fetchAllPages<{ id: string; name: string }>(async (from, to) => {
    const { data, error } = await supabase
      .from("cards")
      .select("id, name")
      .not("image_front_url", "is", null)
      .order("name")
      .order("id")
      .range(from, to);
    return { data: data as { id: string; name: string }[] | null, error };
  });

  // Aparte: si la migración de Ayuda no está en este proyecto, el resto de la pantalla sigue igual.
  const { data: helpRow } = await supabase.from("game_settings").select("contact_email, guide_pdf_url").eq("id", true).maybeSingle();
  const help = helpRow as { contact_email: string | null; guide_pdf_url: string | null } | null;

  const brand = await getHomeBrand();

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

      <PackDrawWeightsForm
        initialVariantWeight={typedSettings?.variant_draw_weight ?? 0.2}
        initialWeeklyMultiplier={typedSettings?.weekly_featured_multiplier ?? 3}
      />

      <MedalsSinceForm initialValue={isoToColombiaLocal(typedSettings?.medals_count_since ?? null)} />

      <HelpSettingsForm initialEmail={help?.contact_email ?? ""} pdfUrl={help?.guide_pdf_url ?? null} />

      <HomeBrandForm initial={brand} />

      <GenresForm genres={typedGenres} marcoUrl={typedSettings?.card_template?.marco_url ?? null} />
      <TraitsForm traits={typedTraits} />
      <CardTemplateForm
        // Convierte al formato nuevo (centro x/y) lo que esté guardado con el viejo (offsets),
        // sin cambiar cómo se ve la carta. Lo guardado no cambia hasta que se guarde la plantilla.
        initialTemplate={normalizeCardTemplate(typedSettings?.card_template)}
        initialFontUrl={typedSettings?.card_name_font_url ?? null}
        initialSample={initialSample}
        sampleOptions={sampleOptions}
      />

      {isTestEnv && <TestClockSection />}
    </div>
  );
}
