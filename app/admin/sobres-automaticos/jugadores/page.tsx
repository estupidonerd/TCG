import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import type { ScheduleRow } from "@/lib/packs/auto-admin";
import { loadPackTypes, MissingMigration } from "../data";
import { PlayersAdmin } from "./players-admin";

export const metadata = { title: "Sobres automáticos: jugadores" };

export default async function JugadoresPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  const { user } = await requireAdminOrRedirect();
  const admin = createAdminClient();
  const [list, rules] = await Promise.all([
    admin.rpc("admin_list_pack_schedules", { p_admin_id: user.id }),
    admin.from("pack_rules").select("id, name").order("sort_order").order("created_at"),
  ]);
  if (list.error || rules.error) return <MissingMigration />;
  return (
    <PlayersAdmin
      rows={(list.data ?? []) as ScheduleRow[]}
      rules={(rules.data ?? []) as { id: string; name: string }[]}
      packTypes={await loadPackTypes(admin)}
    />
  );
}
