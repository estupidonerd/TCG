import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import type { PodcastStats } from "@/lib/podcast/types";
import { AdminTabs } from "@/components/admin/admin-tabs";
import { PODCAST_TABS } from "@/lib/admin/routes";

export const metadata = { title: "Podcast" };

const n = (value: number) => value.toLocaleString("es-CO");

export default async function PodcastLayout({ children }: { children: React.ReactNode }) {
  // Repite el guard del admin: esta pantalla llama con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_podcast_stats");
  const stats = (data as PodcastStats | null) ?? null;

  return (
    <div className="flex flex-col gap-6">
      <h1 className="text-2xl">Podcast</h1>

      {error || !stats ? (
        <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          No se pudieron leer los números del podcast. ¿Ya corriste la migración
          20261008000000_podcast_data.sql en este proyecto?
        </p>
      ) : (
        <section aria-label="Resumen de los datos del podcast" className="flex flex-col gap-2">
          <dl className="grid grid-cols-2 gap-2 min-[640px]:grid-cols-5">
            {[
              { label: "Obras", value: stats.episodes },
              { label: "Con notas de Juan y Diego distintas", value: stats.with_different_host_scores },
              { label: "Con género", value: stats.with_genre },
              { label: "Frases activas de Juan", value: stats.active_quotes_juan },
              { label: "Frases activas de Diego", value: stats.active_quotes_diego },
            ].map((item) => (
              <div key={item.label} className="flex flex-col gap-1 rounded-lg border border-line bg-surface px-3 py-2">
                <dt className="order-2 text-xs leading-tight text-muted">{item.label}</dt>
                <dd className="order-1 text-2xl font-black text-fg">{n(item.value)}</dd>
              </div>
            ))}
          </dl>
          <p className="text-xs text-muted">
            Cuantas más obras con notas distintas, género y frases activas, más días de reto distintos se
            pueden generar.
          </p>
        </section>
      )}

      <AdminTabs tabs={PODCAST_TABS} label="Secciones del podcast" />
      {children}
    </div>
  );
}
