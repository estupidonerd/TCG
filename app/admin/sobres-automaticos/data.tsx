import "server-only";
import { createAdminClient } from "@/lib/supabase/admin";

export type PackTypeOption = { id: string; name: string; archived: boolean };

export async function loadPackTypes(admin: ReturnType<typeof createAdminClient>): Promise<PackTypeOption[]> {
  const { data, error } = await admin.from("pack_types").select("id, name, archived_at").order("name");
  if (error) throw new Error(error.message);
  return ((data ?? []) as { id: string; name: string; archived_at: string | null }[]).map((p) => ({
    id: p.id,
    name: p.name,
    archived: Boolean(p.archived_at),
  }));
}

export function MissingMigration() {
  return (
    <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
      No se pudieron leer los sobres automáticos. ¿Ya corriste la migración 20261113000000 en este proyecto?
    </p>
  );
}
