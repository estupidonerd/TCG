import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import type { LegendaryCycles } from "@/lib/shop/types";
import type { AdminCosmetics } from "@/lib/cosmetics/types";
import { CycleTable } from "./cycle-table";

export const metadata = { title: "Retos · Ciclo" };

export default async function LegendaryAdminPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const [{ data, error }, cosmeticsRes, settingsRes] = await Promise.all([
    admin.rpc("admin_list_legendary_cycles", { p_from: null, p_count: 13 }),
    // Los cosméticos que se pueden elegir como extra. Si la migración de cosméticos no está, la lista queda vacía.
    admin.rpc("admin_list_cosmetics"),
    // La imagen base del sobre (/admin/ajustes): es la que usa el sobre de un ciclo que no tiene imagen propia.
    admin.from("game_settings").select("pack_image_url").eq("id", true).maybeSingle(),
  ]);
  if (error || !data) {
    return (
      <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
        No se pudo leer la legendaria. ¿Ya corriste la migración 20261024000000 en este proyecto?
      </p>
    );
  }
  const cycles = data as LegendaryCycles;
  const baseImageUrl = (settingsRes.data as { pack_image_url: string | null } | null)?.pack_image_url ?? null;
  const cosmetics = cosmeticsRes.error ? [] : ((cosmeticsRes.data as AdminCosmetics | null)?.cosmetics ?? []);

  return (
    <div className="flex flex-col gap-6">
      <section className="flex flex-col gap-1">
        <h2 className="text-lg">Legendaria por ciclos</h2>
        <p className="text-sm text-muted">
          Cada ciclo dura 28 días exactos, de jueves 00:00 a miércoles 23:59 (hora de Colombia). Las fechas salen solas:
          tú solo eliges la carta, el precio y, si quieres, una imagen especial. Un ciclo sin carta es válido (ese mes no
          hay legendaria y lo que ahorren los jugadores pasa al siguiente). Una vez que alguien compra, la carta de ese
          ciclo ya no se puede cambiar (el precio, el sobre y el extra sí). Solo se puede comprar una por jugador y ciclo. Cada ciclo puede llevar un sobre propio (imagen y piel) para abrir la compra y un extra sorpresa (una skin y un dorso, elegidos entre los cosméticos ya creados) que el jugador recibe, además de la carta, al comprar.
        </p>
      </section>
      <CycleTable cycles={cycles.cycles} currentCycle={cycles.current_cycle} cosmetics={cosmetics} baseImageUrl={baseImageUrl} />
    </div>
  );
}
