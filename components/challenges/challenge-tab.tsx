import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getChallengesConfig } from "@/lib/challenges/get-config";
import { enabledTabs, tabBySlot, visibleBannerImage, type ChallengeBanner as BannerRow, type ChallengeSlot } from "@/lib/challenges/types";
import { ChallengeBanner } from "./challenge-banner";
import { ComingSoon } from "./coming-soon";

// Página de una subpestaña de /retos: su banner arriba y debajo su espacio de
// contenido (por ahora «Muy pronto»). Si la subpestaña está apagada, lleva a la
// primera activa; si no hay ninguna, es un 404.
export async function ChallengeTab({ slot }: { slot: ChallengeSlot }) {
  const supabase = await createClient();
  const config = await getChallengesConfig(supabase);

  if (config.label === "" || !config.enabled[slot]) {
    const first = config.label === "" ? undefined : enabledTabs(config.enabled)[0];
    if (first) redirect(`/retos/${first.path}`);
    notFound();
  }

  const { data } = await supabase
    .from("challenge_banners")
    .select("slot, title, subtitle, title_color, subtitle_color, image_url, alt_image_url, show_alt")
    .eq("slot", slot)
    .maybeSingle();
  const banner = data as Pick<BannerRow, "slot" | "title" | "subtitle" | "title_color" | "subtitle_color" | "image_url" | "alt_image_url" | "show_alt"> | null;
  const tab = tabBySlot(slot);

  return (
    <main className="mx-auto flex min-h-svh w-full max-w-5xl flex-col gap-6 px-4 pb-12 pt-4 sm:px-6">
      <ChallengeBanner
        title={banner?.title ?? null}
        subtitle={banner?.subtitle ?? null}
        titleColor={banner?.title_color}
        subtitleColor={banner?.subtitle_color}
        imageUrl={banner ? visibleBannerImage(banner) : null}
        heading={tab.label}
      />
      <ComingSoon name={tab.label} />
    </main>
  );
}
