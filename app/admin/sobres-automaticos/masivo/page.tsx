import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { loadPackTypes, MissingMigration } from "../data";
import { BulkAdmin } from "./bulk-admin";

export const metadata = { title: "Sobres automáticos: masivo" };

export default async function MasivoPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();
  const admin = createAdminClient();
  const { error } = await admin.from("pack_rules").select("id").limit(1);
  if (error) return <MissingMigration />;
  return <BulkAdmin packTypes={await loadPackTypes(admin)} />;
}
