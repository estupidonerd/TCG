import { createClient } from "@/lib/supabase/server";
import { BlockedUsersSection } from "./blocked-users-section";
import { PersonalizeSection } from "./personalize-section";
import { AppearanceSection } from "./appearance-section";
import { AccountCard } from "@/components/account/account-card";
import { visibleSections } from "@/lib/settings/sections";
import type { PublicProfile } from "@/lib/supabase/types";
import { hasAnythingToPersonalize } from "@/lib/cosmetics/equipped";
import { loadPlayerPreviewCard } from "@/lib/cosmetics/preview-card";
import { getMyCosmetics } from "@/lib/cosmetics/get-my-cosmetics";

export default async function AjustesPage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const { data: blocks } = await supabase
    .from("blocked_users")
    .select("blocked_id, created_at")
    .eq("blocker_id", user!.id)
    .order("created_at", { ascending: false });

  const blockedIds = ((blocks as { blocked_id: string }[] | null) ?? []).map((b) => b.blocked_id);

  let profilesById = new Map<string, PublicProfile>();
  if (blockedIds.length > 0) {
    const { data: profiles } = await supabase.rpc("get_public_profiles", {
      p_user_ids: blockedIds,
    });
    profilesById = new Map(((profiles as PublicProfile[] | null) ?? []).map((p) => [p.id, p]));
  }

  const blockedUsers = ((blocks as { blocked_id: string }[] | null) ?? []).map((b) => ({
    blockedId: b.blocked_id,
    profile: profilesById.get(b.blocked_id) ?? null,
  }));

  // «Personalizar» solo sale si el jugador tiene algún cosmético (y están encendidos). Si la consulta falla (una
  // migración que aún no está en ese proyecto), la sección simplemente no sale.
  const cosmetics = await getMyCosmetics();
  // La vista previa de «Personalizar» usa una carta REAL (la primera de su colección), solo si la sección se va a ver.
  const previewCard = hasAnythingToPersonalize(cosmetics) ? await loadPlayerPreviewCard(supabase, user!.id) : null;

  return (
    <main className="mx-auto flex min-h-svh max-w-2xl flex-col gap-6 px-4 py-8 sm:px-6">
      <h1 className="text-3xl sm:text-4xl">Ajustes</h1>
      {/* Las secciones salen en el orden de lib/settings/sections.ts; las apagadas no se dibujan. */}
      {visibleSections().map((id) => {
        if (id === "bloqueados") return <BlockedUsersSection key={id} initialBlockedUsers={blockedUsers} />;
        if (id === "cuenta") return <AccountCard key={id} user={user!} />;
        if (id === "personalizar") {
          return hasAnythingToPersonalize(cosmetics) ? <PersonalizeSection key={id} initial={cosmetics!} previewCard={previewCard} /> : null;
        }
        if (id === "apariencia") return <AppearanceSection key={id} />;
        return null;
      })}
    </main>
  );
}
