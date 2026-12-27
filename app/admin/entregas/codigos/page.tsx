import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createClient } from "@/lib/supabase/server";
import { CodesForm } from "./codes-form";
import { CodesManager } from "./codes-manager";
import { CreateCodesToggle } from "./create-codes-toggle";
import { getCodeBatchStats } from "./actions";
import type { PackType } from "@/lib/supabase/types";

// Una sola página para crear códigos, ver sus estadísticas por lote y
// editarlos (antes, /admin/entregas/codigos y /admin/entregas/codigos/stats; esa ruta ahora
// redirige aquí).
export default async function AdminCodesPage() {
  // Llama a una acción que usa el cliente service_role: se repite el guard del
  // layout por si Next renderiza esta página en paralelo.
  await requireAdminOrRedirect();
  const supabase = await createClient();
  const [{ data: packTypes }, batches] = await Promise.all([
    supabase
      .from("pack_types")
      .select("id, name, cards_count, rarity_weights, allowed_set_ids, guaranteed_rarity, archived_at")
      .order("name"),
    getCodeBatchStats(),
  ]);
  const typedPacks = (packTypes as PackType[] | null) ?? [];

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Códigos</h1>
      <CreateCodesToggle>
        {/* Solo sobres no archivados para crear códigos. */}
        <CodesForm packTypes={typedPacks.filter((p) => !p.archived_at)} />
      </CreateCodesToggle>
      <h2 className="text-lg">Lotes</h2>
      <CodesManager
        batches={batches}
        packTypes={typedPacks.map((p) => ({ id: p.id, name: p.name, archived: Boolean(p.archived_at) }))}
      />
    </div>
  );
}
