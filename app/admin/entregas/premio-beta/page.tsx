import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { DEFAULT_PARAMS } from "@/lib/beta/reward";
import { previewReward } from "./actions";
import { RewardAdmin } from "./reward-admin";
import type { LogRow } from "./types";

export const metadata = { title: "Premio de la beta" };

export default async function BetaRewardPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();
  const admin = createAdminClient();
  const [{ data: settings, error }, { data: log }, { data: packs }] = await Promise.all([
    admin.from("game_settings").select("beta_reward_armed, access_mode").eq("id", true).maybeSingle(),
    admin
      .from("beta_reward_log")
      .select("cards_before, packs_granted, leftover_cards, coins_granted, had_legendary, executed_at, profiles(display_name, player_code)")
      .order("cards_before", { ascending: false }),
    admin.from("pack_types").select("id, name").is("archived_at", null).order("name"),
  ]);
  if (error || !settings) {
    return (
      <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
        No se pudo leer el premio de la beta. ¿Ya corriste la migración 20261128000000 en este proyecto?
      </p>
    );
  }

  type Row = Omit<LogRow, "name" | "code"> & { profiles: { display_name: string | null; player_code: string | null } | null };
  const rows: LogRow[] = ((log ?? []) as unknown as Row[]).map(({ profiles, ...r }) => ({
    ...r,
    name: profiles?.display_name ?? null,
    code: profiles?.player_code ?? null,
  }));

  const packTypes = (packs ?? []) as { id: string; name: string }[];
  // El tipo «BetaRewards», si existe, viene elegido.
  const suggested = packTypes.find((p) => p.name.toLowerCase().includes("betarewards"))?.id ?? "";
  const preview = rows.length === 0 ? await previewReward(suggested, DEFAULT_PARAMS) : null;
  const s = settings as { beta_reward_armed: boolean; access_mode: string };

  return (
    <RewardAdmin
      armed={s.beta_reward_armed}
      packTypes={packTypes}
      suggested={suggested}
      initialPreview={preview?.ok ? preview.value : null}
      initialError={preview && !preview.ok ? preview.error : null}
      log={rows}
    />
  );
}
