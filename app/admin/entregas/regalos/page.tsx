import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { loadPackTypes } from "@/app/admin/entregas/automaticos/data";
import type { PlayerOption } from "@/lib/admin/search-players";
import type { AdminCosmetics } from "@/lib/cosmetics/types";
import { listGiftBatches } from "./actions";
import type { GiftPickableCard } from "./gift-cards-field";
import { RegalosWorkspace } from "./regalos-workspace";

export const metadata = { title: "Regalos" };

// El jugador que llega en la dirección («Dar algo» desde Usuarios): se busca por su código y solo vale si coincide.
async function playerByCode(admin: ReturnType<typeof createAdminClient>, code: string): Promise<PlayerOption | null> {
  if (!/^[A-Za-z0-9]{4,16}$/.test(code)) return null;
  const { data } = await admin.rpc("admin_list_users", { p_search: code, p_limit: 8, p_offset: 0 });
  const row = ((data ?? []) as {
    id: string;
    display_name: string | null;
    player_code: string | null;
    email: string | null;
    is_banned: boolean | null;
  }[]).find((u) => u.player_code?.toLowerCase() === code.toLowerCase());
  return row ? { id: row.id, name: row.display_name, code: row.player_code, email: row.email ?? "", banned: Boolean(row.is_banned) } : null;
}

export default async function AdminRegalosPage({
  searchParams,
}: {
  searchParams: Promise<{ jugador?: string; seccion?: string }>;
}) {
  // Lee con el cliente service_role: comprueba el rol ella misma.
  await requireAdminOrRedirect();
  const { jugador, seccion } = await searchParams;

  const supabase = await createClient();
  const admin = createAdminClient();
  const [{ data: cards }, { data: packs }, batches, items, cosmetics, packRules, initialPlayer] = await Promise.all([
    supabase.from("cards").select("id, name, rarity, is_active, variant_of").order("name"),
    // Solo sobres no archivados (create_gift_batch también los rechaza).
    supabase.from("pack_types").select("id, name").is("archived_at", null).order("name"),
    // Cada parte avisa por su cuenta si su migración todavía no está en este proyecto.
    listGiftBatches().then(
      (rows) => ({ rows, error: null as string | null }),
      (err: unknown) => ({
        rows: [],
        error: err instanceof Error ? err.message : "No se pudieron cargar los regalos.",
      }),
    ),
    // Los objetos retirados (como la antigua «forja extra») no se pueden dar.
    admin.from("item_catalog").select("item_key, label, max_quantity").eq("is_active", true).order("item_key"),
    admin.rpc("admin_list_cosmetics"),
    admin.from("pack_rules").select("id").limit(1),
    jugador ? playerByCode(admin, jugador) : Promise.resolve(null),
  ]);

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Regalos</h1>
      <RegalosWorkspace
        key={initialPlayer?.id ?? "nadie"}
        initialPlayer={initialPlayer}
        openBulk={seccion === "masivo"}
        cards={(cards as GiftPickableCard[] | null) ?? []}
        packTypes={(packs as { id: string; name: string }[] | null) ?? []}
        batches={batches.rows}
        batchesError={batches.error}
        items={items.error ? null : ((items.data ?? []) as { item_key: string; label: string; max_quantity: number | null }[])}
        cosmetics={cosmetics.error || !cosmetics.data ? null : (cosmetics.data as AdminCosmetics).cosmetics}
        bulkPackTypes={packRules.error ? null : await loadPackTypes(admin)}
      />
    </div>
  );
}
