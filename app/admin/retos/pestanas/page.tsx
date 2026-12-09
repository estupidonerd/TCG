import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { NO_TABS_ENABLED, parseTabsEnabled } from "@/lib/challenges/types";
import { TabsForm } from "../tabs-form";

export const metadata = { title: "Retos · Pestañas activas" };

export default async function TabsPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const { data, error } = await admin
    .from("game_settings")
    .select("challenges_tab_label, challenges_tabs_enabled")
    .eq("id", true)
    .single();

  if (error || !data) {
    return (
      <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
        No se pudo leer la configuración. ¿Ya corriste la migración 20261010000000_challenges_tab.sql en este
        proyecto?
      </p>
    );
  }

  return (
    <TabsForm
      initialLabel={typeof data.challenges_tab_label === "string" ? data.challenges_tab_label : ""}
      initialEnabled={data ? parseTabsEnabled(data.challenges_tabs_enabled) : NO_TABS_ENABLED}
    />
  );
}
