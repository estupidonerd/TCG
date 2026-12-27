import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { CollapsibleSection } from "@/components/admin/collapsible-section";
import { FieldGroup, FieldGroups } from "@/components/admin/field-group";
import { CurrencyIconForm } from "./currency-icon-form";
import { SettingsForm } from "./settings-form";
import { TestClockSection } from "./test-clock-section";
import { DeckLimitForm } from "./deck-limit-form";
import { PackDrawWeightsForm } from "./pack-draw-weights-form";
import { MedalsSinceForm } from "./medals-since-form";
import { HelpSettingsForm } from "./help-settings-form";
import { isoToColombiaLocal } from "@/lib/shop/admin";
import { isTestEnv } from "@/lib/config/app-env";
import type { GameSettings } from "@/lib/supabase/types";

const SIGNED_URL_TTL_SECONDS = 60 * 10;

export const metadata = { title: "Ajustes" };

export default async function AdminAjustesPage() {
  // Esta página usa el cliente service_role para generar la signed URL del
  // dorso de impresión (bucket privado). Se repite el guard acá -no solo
  // confiar en el layout- por la misma razón que en /admin/entregas/codigos/stats:
  // Next puede renderizar esta página en paralelo con el layout.
  await requireAdminOrRedirect();

  const supabase = await createClient();
  const { data: settings } = await supabase
    .from("game_settings")
    .select(
      "id, card_back_screen_url, card_back_print_url, postal_back_print_url, pack_image_url, currency_icon_url, max_decks_per_user, variant_draw_weight, weekly_featured_multiplier, medals_count_since",
    )
    .eq("id", true)
    .single();

  const typedSettings = settings as GameSettings | null;

  // Aparte: si la migración de Ayuda no está en este proyecto, el resto de la pantalla sigue igual.
  const { data: helpRow } = await supabase.from("game_settings").select("contact_email, guide_pdf_url").eq("id", true).maybeSingle();
  const help = helpRow as { contact_email: string | null; guide_pdf_url: string | null } | null;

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
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Ajustes</h1>

      <CollapsibleSection id="ajustes-reglas" title="Reglas del juego" defaultOpen>
        <FieldGroups>
          <FieldGroup title="Mazos">
            <DeckLimitForm initialMax={typedSettings?.max_decks_per_user ?? 1} />
          </FieldGroup>
          <FieldGroup
            title="Sorteo de sobres"
            note="Reparten el sorteo dentro de cada rareza. No cambian la probabilidad de cada rareza. Los dos en 1 dejan el sorteo parejo."
          >
            <PackDrawWeightsForm
              initialVariantWeight={typedSettings?.variant_draw_weight ?? 0.2}
              initialWeeklyMultiplier={typedSettings?.weekly_featured_multiplier ?? 3}
            />
          </FieldGroup>
          <FieldGroup title="Medallas">
            <MedalsSinceForm initialValue={isoToColombiaLocal(typedSettings?.medals_count_since ?? null)} />
          </FieldGroup>
        </FieldGroups>
      </CollapsibleSection>

      <CollapsibleSection id="ajustes-imagenes" title="Imágenes base">
        <FieldGroups>
          <FieldGroup title="Dorsos y sobre">
            <div className="min-w-0 sm:col-span-2">
              <SettingsForm
                initialScreenUrl={typedSettings?.card_back_screen_url ?? null}
                initialPrintPreviewUrl={printSigned?.data?.signedUrl ?? null}
                initialPostalBackPreviewUrl={postalBackSigned?.data?.signedUrl ?? null}
                initialPackImageUrl={typedSettings?.pack_image_url ?? null}
              />
            </div>
          </FieldGroup>
          <FieldGroup title="Ícono de la moneda">
            <div className="min-w-0 sm:col-span-2">
              <CurrencyIconForm initialUrl={(settings as { currency_icon_url: string | null } | null)?.currency_icon_url ?? null} />
            </div>
          </FieldGroup>
        </FieldGroups>
      </CollapsibleSection>

      <CollapsibleSection id="ajustes-ayuda" title="Ayuda">
        <HelpSettingsForm initialEmail={help?.contact_email ?? ""} pdfUrl={help?.guide_pdf_url ?? null} />
      </CollapsibleSection>

      {isTestEnv && (
        <CollapsibleSection id="ajustes-reloj" title="Reloj de pruebas" note="Solo existe en Pruebas.">
          <TestClockSection />
        </CollapsibleSection>
      )}
    </div>
  );
}
