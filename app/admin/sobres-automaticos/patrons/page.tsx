import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { MissingMigration } from "../data";
import { PatronsAdmin } from "./patrons-admin";

export const metadata = { title: "Sobres automáticos: Patreons" };

export default async function PatronsPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();
  const admin = createAdminClient();
  const { count, error } = await admin.from("profiles").select("id", { count: "exact", head: true }).eq("is_patron", true);
  if (error) return <MissingMigration />;
  return <PatronsAdmin patrons={count ?? 0} />;
}
