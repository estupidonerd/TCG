import { createClient } from "@/lib/supabase/server";
import { listGiftBatches } from "./actions";
import { RegalosAdmin } from "./regalos-admin";
import type { GiftPickableCard } from "./gift-cards-field";

export default async function AdminRegalosPage() {
  const supabase = await createClient();
  const [{ data: cards }, { data: packs }, batches] = await Promise.all([
    supabase.from("cards").select("id, name, rarity, is_active, variant_of").order("name"),
    // Solo sobres no archivados (create_gift_batch también los rechaza).
    supabase.from("pack_types").select("id, name").is("archived_at", null).order("name"),
    // Si la migración de regalos todavía no está en este proyecto, la pantalla
    // avisa en vez de romperse.
    listGiftBatches().then(
      (rows) => ({ rows, error: null as string | null }),
      (err: unknown) => ({
        rows: [],
        error: err instanceof Error ? err.message : "No se pudieron cargar los regalos.",
      }),
    ),
  ]);

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Regalos</h1>
      <RegalosAdmin
        cards={(cards as GiftPickableCard[] | null) ?? []}
        packTypes={(packs as { id: string; name: string }[] | null) ?? []}
        batches={batches.rows}
        batchesError={batches.error}
      />
    </div>
  );
}
