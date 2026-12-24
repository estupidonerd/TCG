import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import type { Overview, TierMapRow } from "@/lib/patreon/admin";
import { PATRON_TIERS, TIER_LABELS } from "@/lib/patreon/shared";
import { CsvImport } from "./csv-import";
import { PatreonSettings } from "./settings";
import { PlayerTier } from "./player-tier";
import { PendingList } from "./pending";
import { PinnedList } from "./pinned";

export const metadata = { title: "Patreon" };

export default async function PatreonPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  const { user } = await requireAdminOrRedirect();
  const admin = createAdminClient();
  const [overview, settings, map, tierMedals, medals] = await Promise.all([
    admin.rpc("admin_patron_overview", { p_admin_id: user.id }),
    admin
      .from("game_settings")
      .select("patreon_message_url, patreon_message_template, patron_cut_acolito, patron_cut_heraldo")
      .eq("id", true)
      .single(),
    admin.from("patron_tier_map").select("tier_name, game_tier").order("game_tier").order("tier_name"),
    admin.from("patron_tier_medals").select("game_tier, medal_id"),
    admin.from("medals").select("id, name").eq("is_automatic", false).order("sort_order").order("family_id").order("level_order"),
  ]);

  if (overview.error || settings.error || map.error) {
    return (
      <div className="flex flex-col gap-2">
        <h1 className="text-2xl">Patreon</h1>
        <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm">
          No se pudo leer. Si todavía no corriste la migración de Patreon (20261122000000) en este proyecto, córrela primero.
        </p>
      </div>
    );
  }

  const data = overview.data as Overview;
  const s = settings.data as {
    patreon_message_url: string | null;
    patreon_message_template: string;
    patron_cut_acolito: number;
    patron_cut_heraldo: number;
  };
  const chosen = Object.fromEntries(
    ((tierMedals.data ?? []) as { game_tier: string; medal_id: string | null }[]).map((r) => [r.game_tier, r.medal_id ?? ""]),
  );

  return (
    <div className="flex flex-col gap-8">
      <section className="flex flex-col gap-1">
        <h1 className="text-2xl">Patreon</h1>
        <p className="text-sm text-marca-noche/70">
          {PATRON_TIERS.map((t) => `${TIER_LABELS[t]}: ${data.tiers[t] ?? 0}`).join(" · ")}
        </p>
      </section>
      <PendingList data={data} />
      <PlayerTier />
      <PinnedList pinned={data.pinned} />
      <CsvImport lastImport={data.last_import} />
      <PatreonSettings
        settings={{
          url: s.patreon_message_url ?? "",
          template: s.patreon_message_template,
          cutAcolito: String(s.patron_cut_acolito),
          cutHeraldo: String(s.patron_cut_heraldo),
        }}
        tierMap={(map.data ?? []) as TierMapRow[]}
        tierMedals={chosen}
        medals={(medals.data ?? []) as { id: string; name: string }[]}
      />
    </div>
  );
}
