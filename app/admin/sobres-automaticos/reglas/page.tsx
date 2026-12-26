import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { fetchAllPages } from "@/lib/utils/paginate";
import { loadPackTypes, MissingMigration } from "../data";
import { RulesAdmin, type RuleRow } from "./rules-admin";

export const metadata = { title: "Sobres automáticos: reglas" };

export default async function ReglasPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  const { user } = await requireAdminOrRedirect();
  const admin = createAdminClient();
  const { data, error } = await admin
    .from("pack_rules")
    .select(
      "id, name, pack_type_id, audience, patron_tier, cadence, day_of_month, every_days, quantity, max_stored, first_immediately, apply_to_existing, starts_on, is_active, sort_order, pick_one_of_three",
    )
    .order("sort_order")
    .order("created_at");
  if (error) return <MissingMigration />;

  // Cuántos jugadores tiene cada regla (sin contar las quitadas).
  const rows = await fetchAllPages<{ rule_id: string | null }>((from, to) =>
    admin.from("pack_rule_players").select("rule_id").not("rule_id", "is", null).is("removed_at", null).order("id").range(from, to),
  );
  const players = new Map<string, number>();
  for (const r of rows) if (r.rule_id) players.set(r.rule_id, (players.get(r.rule_id) ?? 0) + 1);

  const extras = await admin.rpc("admin_pack_extras", { p_admin_id: user.id });
  const byRule = new Map(
    ((extras.data ?? []) as { rule_id: string; due_day: string; quantity: number }[]).map((e) => [e.rule_id, { due_day: e.due_day, quantity: e.quantity }]),
  );

  const rules = ((data ?? []) as Omit<RuleRow, "players" | "extra">[]).map((r) => ({
    ...r,
    players: players.get(r.id) ?? 0,
    extra: byRule.get(r.id) ?? null,
  }));
  return <RulesAdmin rules={rules} packTypes={await loadPackTypes(admin)} />;
}
