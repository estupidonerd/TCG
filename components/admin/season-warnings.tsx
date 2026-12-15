import Link from "next/link";
import { createAdminClient } from "@/lib/supabase/admin";
import { formatDate, warningBarText } from "@/lib/seasons/admin";
import type { SeasonWarning } from "@/lib/seasons/types";

// Las barras de advertencia de las temporadas, arriba de TODAS las pantallas del admin: la roja (una temporada
// termina pronto sin premio) y la amarilla (una temporada ya terminó y falta cerrarla y anunciarla). Cada una con
// un enlace a la pestaña Temporada. Si no se pueden leer (por ejemplo, la migración todavía no está), no muestra nada.
export async function SeasonWarnings() {
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_season_warnings");
  if (error || !Array.isArray(data) || data.length === 0) return null;
  const warnings = data as SeasonWarning[];

  return (
    <div>
      {warnings.map((w) => (
        <div
          key={`${w.code}-${w.season_id}`}
          role="status"
          className={`flex flex-wrap items-center justify-center gap-x-3 gap-y-1 px-4 py-2 text-center text-sm font-bold ${
            w.level === "red" ? "bg-marca-rojo text-marca-claro" : "bg-marca-amarillo text-marca-noche"
          }`}
        >
          <span>{warningBarText(w.level, { date: formatDate(w.date), name: w.season_name })}</span>
          <Link href="/admin/retos/temporada" className="font-semibold underline underline-offset-2">
            Ir a Temporada
          </Link>
        </div>
      ))}
    </div>
  );
}
