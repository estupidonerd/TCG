import { CollapsibleSection } from "@/components/admin/collapsible-section";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { CHALLENGE_TABS, type ChallengeBanner } from "@/lib/challenges/types";
import { BannerSlotForm } from "./banner-slot-form";

export const metadata = { title: "Banners" };

export default async function BannersPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const { data, error } = await admin
    .from("challenge_banners")
    .select(
      "slot, title, subtitle, title_color, subtitle_color, image_url, alt_image_url, show_alt, content_below, alt_content_below, content_line, alt_content_line, updated_at",
    );
  const rows = (data as ChallengeBanner[] | null) ?? [];

  if (error || rows.length === 0) {
    return (
      <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
        No se pudieron leer los banners. ¿Ya corriste la migración 20261010000000_challenges_tab.sql en este
        proyecto?
      </p>
    );
  }

  return (
    <div className="flex flex-col gap-3">
      <p className="text-sm text-muted">
        Cada subpestaña de Arcade tiene su banner: título, subtítulo e imagen. Los jugadores solo ven las
        subpestañas que enciendas en Sitio &gt; Pestañas.
      </p>
      {CHALLENGE_TABS.map((tab) => {
        const row = rows.find((r) => r.slot === tab.slot);
        return row ? (
          // La primera abierta; el navegador recuerda las demás como las dejes.
          <CollapsibleSection key={tab.slot} id={`banner-${tab.slot}`} title={tab.label} defaultOpen={tab.slot === CHALLENGE_TABS[0].slot}>
            <BannerSlotForm slot={tab.slot} label={tab.label} initial={row} />
          </CollapsibleSection>
        ) : null;
      })}
    </div>
  );
}
