import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";

const STALE_DAYS = 31;

// El aviso de Patreon arriba de TODAS las pantallas del admin: cuánto hay por resolver y si el CSV está viejo. Solo
// avisa. Si no se puede leer (por ejemplo, la migración todavía no está), no muestra nada.
export async function PatreonBar() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return null;
  const { data, error } = await createAdminClient().rpc("admin_patron_bar", { p_admin_id: user.id });
  if (error || !data) return null;
  const bar = data as { pending: number; conflicts: number; csv_days: number | null };

  const parts: string[] = [];
  if (bar.pending > 0) {
    const conflicts = bar.conflicts > 0 ? ` (${bar.conflicts} en conflicto)` : "";
    parts.push(`Patreon: ${bar.pending} por resolver${conflicts}.`);
  }
  if (bar.csv_days === null) parts.push("Todavía no has subido el CSV de Patreon.");
  else if (bar.csv_days > STALE_DAYS) parts.push(`El CSV de Patreon es de hace ${bar.csv_days} días.`);
  if (parts.length === 0) return null;

  return (
    <div
      role="status"
      className={`flex flex-wrap items-center justify-center gap-x-3 gap-y-1 px-4 py-2 text-center text-sm font-bold ${
        bar.conflicts > 0 ? "bg-marca-rojo text-marca-claro" : "bg-marca-amarillo text-marca-noche"
      }`}
    >
      <span>{parts.join(" ")}</span>
      <Link href="/admin/patreon" className="font-semibold underline underline-offset-2">
        Ir a Patreon
      </Link>
    </div>
  );
}
