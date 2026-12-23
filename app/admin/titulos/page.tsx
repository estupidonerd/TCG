import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import type { AdminTitle } from "@/lib/medals/types";
import { TitlesAdmin } from "./titles-admin";

export const metadata = { title: "Títulos de medallas" };

export default async function AdminTitulosPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const [titles, families] = await Promise.all([
    admin.from("medal_titles").select("id, name, is_base, mark_url, color_token, color_hex, intensity, sort_order").order("sort_order"),
    admin.from("medal_families").select("name, icon_url").order("sort_order"),
  ]);
  if (titles.error || families.error) {
    return (
      <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
        No se pudieron leer los títulos. ¿Ya corriste la migración 20261115000000 en este proyecto?
      </p>
    );
  }
  // Los íconos reales para la vista previa.
  const icons = ((families.data ?? []) as { name: string; icon_url: string | null }[]).filter(
    (f): f is { name: string; icon_url: string } => f.icon_url !== null,
  );

  return (
    <div className="flex flex-col gap-6">
      <section className="flex flex-col gap-1">
        <h1 className="text-2xl">Títulos de medallas</h1>
        <p className="max-w-3xl text-sm text-marca-noche/70">
          La lista es la misma para todas las familias. Al cambiar un título se recalculan los nombres de todas las medallas que lo
          usan. El color va en el fondo y el borde del ícono; en /medallas y en la animación además lo tiñe.
        </p>
      </section>
      <TitlesAdmin titles={(titles.data ?? []) as AdminTitle[]} icons={icons} />
    </div>
  );
}
