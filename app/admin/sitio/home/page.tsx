import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { CollapsibleSection } from "@/components/admin/collapsible-section";
import { getHomeBrand } from "@/lib/home/get-brand";
import { pickActiveSplash, splashStatus } from "@/lib/splash/pick";
import type { SplashTheme } from "@/lib/splash/types";
import { HomeBrandForm } from "./home-brand-form";
import { SplashList, type SplashListItem } from "./splash-list";

export const metadata = { title: "Home" };

export default async function HomeAdminPage() {
  // Se repite el guard aquí (no solo en el layout): esta página lee con
  // service_role.
  await requireAdminOrRedirect();

  const brand = await getHomeBrand();
  const admin = createAdminClient();
  const [{ data, error }, clock] = await Promise.all([
    admin.from("splash_themes").select("*").order("created_at", { ascending: false }),
    admin.rpc("game_now"),
  ]);

  // Las etiquetas usan la hora del juego (en Pruebas, la del reloj de pruebas);
  // si no se puede leer, la hora real.
  const now = typeof clock.data === "string" ? new Date(clock.data) : new Date();
  const themes = (data ?? []) as SplashTheme[];
  const showing = pickActiveSplash(themes, now);

  const items: SplashListItem[] = themes.map((theme) => ({
    theme,
    status: splashStatus(theme, now, showing?.id === theme.id),
  }));

  return (
    <div className="flex flex-col gap-4">
      <HomeBrandForm initial={brand} />

      <CollapsibleSection
        id="home-portadas"
        title="Portadas"
        note="Cambian el fondo y el texto de la pantalla de entrada, y el fondo del Home. Sin ninguna activa, la pantalla se ve como siempre. Si hay varias activas a la vez, se muestra la que empezó más recientemente."
      >
        {error ? (
          <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
            No se pudieron leer las portadas ({error.message}). ¿Ya corriste la migración
            20260922000000_splash_themes.sql en este proyecto?
          </p>
        ) : (
          <div className="flex flex-col gap-4">
            <Link
              href={ADMIN.portadaNueva}
              className="flex min-h-11 touch-manipulation items-center self-start rounded bg-marca-rojo px-4 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90"
            >
              Nueva portada
            </Link>
            <SplashList items={items} />
          </div>
        )}
      </CollapsibleSection>
    </div>
  );
}
