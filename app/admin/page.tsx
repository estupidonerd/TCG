import Link from "next/link";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { ADMIN_MENUS } from "@/lib/admin/routes";
import { getAdminStats } from "./actions";

export default async function AdminHomePage() {
  // Repite el guard del layout: esta página llama directo a una acción
  // que usa el cliente service_role (getAdminStats), y Next puede empezar
  // a renderizarla en paralelo con el layout.
  await requireAdminOrRedirect();
  const stats = await getAdminStats();

  const n = (value: number) => value.toLocaleString("es-CO");
  // Detalle de "Jugadores registrados": los nuevos siempre; baneadas y
  // eliminadas solo si hay, como números aparte para que no confundan el total
  // (las baneadas están dentro del total; las eliminadas ya no).
  const playerDetails = [
    `${n(stats.newUsersLast7Days)} ${stats.newUsersLast7Days === 1 ? "nuevo" : "nuevos"} en los últimos 7 días`,
    ...(stats.bannedUsers > 0
      ? [stats.bannedUsers === 1 ? "1 baneada (incluida en el total)" : `${n(stats.bannedUsers)} baneadas (incluidas en el total)`]
      : []),
    ...(stats.deletedAccounts > 0
      ? [stats.deletedAccounts === 1 ? "1 eliminada (ya no está en el total)" : `${n(stats.deletedAccounts)} eliminadas (ya no están en el total)`]
      : []),
  ];

  const STAT_ITEMS: { label: string; value: string; details?: string[] }[] = [
    { label: "Jugadores registrados", value: n(stats.totalUsers), details: playerDetails },
    {
      label: "Códigos canjeados / generados",
      value: `${stats.redeemedCodes.toLocaleString("es-CO")} / ${stats.totalCodes.toLocaleString("es-CO")}`,
    },
    { label: "Cartas en circulación", value: stats.cardsInCirculation.toLocaleString("es-CO") },
    { label: "Mazos guardados", value: stats.savedDecks.toLocaleString("es-CO") },
    { label: "Intercambios completados", value: stats.completedTrades.toLocaleString("es-CO") },
  ];

  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-3 sm:grid-cols-3">
        {STAT_ITEMS.map((item) => (
          <div key={item.label} className="rounded-lg border border-marca-noche/10 bg-white p-4">
            <p className="text-2xl font-bold text-marca-noche">{item.value}</p>
            <p className="mt-1 text-xs text-marca-noche/60">{item.label}</p>
            {item.details && item.details.length > 0 && (
              <ul className="mt-2 flex flex-col gap-0.5 border-t border-marca-noche/10 pt-2 text-[11px] text-marca-noche/60">
                {item.details.map((detail) => (
                  <li key={detail}>{detail}</li>
                ))}
              </ul>
            )}
          </div>
        ))}
      </div>

      {/* Una tarjeta por menú, de la misma lista que el menú de arriba. */}
      <div className="grid gap-4 sm:grid-cols-2">
        {ADMIN_MENUS.map((menu) => (
          <section key={menu.key} className="rounded-lg border border-marca-noche/10 bg-white p-4">
            <h2 className="text-lg">
              <Link href={menu.root} className="hover:text-marca-violeta">
                {menu.label}
              </Link>
            </h2>
            <ul className="mt-2 flex flex-wrap gap-2">
              {menu.items.map((item) => (
                <li key={item.href}>
                  <Link
                    href={item.href}
                    className="flex min-h-11 items-center rounded-lg border border-marca-noche/10 px-3 text-sm font-semibold text-marca-noche transition-colors hover:border-marca-violeta hover:text-marca-violeta"
                  >
                    {item.label}
                  </Link>
                </li>
              ))}
            </ul>
          </section>
        ))}
      </div>
    </div>
  );
}
