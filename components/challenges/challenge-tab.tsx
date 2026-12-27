import type { ReactNode } from "react";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getChallengesConfig } from "@/lib/challenges/get-config";
import { fallbackFor } from "@/lib/nav/sections";
import {
  tabBySlot,
  visibleBannerImage,
  visibleContentBelow,
  visibleContentLine,
  type ChallengeBanner as BannerRow,
  type ChallengeSlot,
} from "@/lib/challenges/types";
import { ChallengeBanner } from "./challenge-banner";
import { ComingSoon } from "./coming-soon";

// Página de una subpestaña de Arcade: su banner arriba y debajo su espacio de
// contenido (lo que le pasen como children; si no hay nada, «Muy pronto»). Si la subpestaña está apagada, lleva a la
// primera activa de su sección; si no hay ninguna, es un 404. La usan Arcade, la Tienda (Mercado) y la Forja (Taller).
export async function ChallengeTab({
  slot,
  children,
  bannerImageOverride = null,
  headerAction = null,
  join = false,
}: {
  slot: ChallengeSlot;
  children?: ReactNode;
  // Una imagen que reemplaza a la del banner (por ejemplo, la imagen especial del ciclo de la
  // legendaria). El título y el subtítulo siguen siendo los del banner de la subpestaña.
  bannerImageOverride?: string | null;
  // Algo que va en la misma fila que el título del banner, a la derecha (el botón externo de la Tienda).
  headerAction?: ReactNode;
  // Con un mat equipado, la caja del título y la del contenido se ven como una sola (Tienda, Forja, Ciclo y Temporada).
  join?: boolean;
}) {
  const supabase = await createClient();
  const config = await getChallengesConfig(supabase);

  if (config.label === "" || !config.enabled[slot]) {
    const fallback = fallbackFor(slot, config);
    if (fallback) redirect(fallback);
    notFound();
  }

  const { data } = await supabase
    .from("challenge_banners")
    .select(
      "slot, title, subtitle, title_color, subtitle_color, image_url, alt_image_url, show_alt, content_below, alt_content_below, content_line, alt_content_line",
    )
    .eq("slot", slot)
    .maybeSingle();
  const banner = data as Pick<
    BannerRow,
    | "slot"
    | "title"
    | "subtitle"
    | "title_color"
    | "subtitle_color"
    | "image_url"
    | "alt_image_url"
    | "show_alt"
    | "content_below"
    | "alt_content_below"
    | "content_line"
    | "alt_content_line"
  > | null;
  const tab = tabBySlot(slot);

  return (
    <main className="min-h-svh pb-12">
      <ChallengeBanner
        title={banner?.title ?? null}
        subtitle={banner?.subtitle ?? null}
        titleColor={banner?.title_color}
        subtitleColor={banner?.subtitle_color}
        imageUrl={bannerImageOverride ?? (banner ? visibleBannerImage(banner) : null)}
        heading={tab.label}
        contentBelow={banner ? visibleContentBelow(banner) : false}
        contentLine={banner ? visibleContentLine(banner) : undefined}
        action={headerAction}
        join={join}
      >
        {/* El contenido de la subpestaña, en la columna de siempre. */}
        <div className="mat-join-gap mx-auto w-full max-w-5xl px-4 pt-6 sm:px-6">
          {children ?? <ComingSoon name={tab.label} />}
        </div>
      </ChallengeBanner>
    </main>
  );
}
