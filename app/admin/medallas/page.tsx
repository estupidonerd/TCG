import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { fetchAllPages } from "@/lib/utils/paginate";
import type { AdminMedal } from "@/lib/medals/types";
import type { MedalRule } from "@/lib/medals/rules";
import { MedalsAdmin, type CardOption } from "./medals-admin";

export const metadata = { title: "Medallas" };

type MedalRow = Omit<AdminMedal, "holders" | "reward_card_name">;

export default async function AdminMedallasPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const { data, error } = await admin
    .from("medals")
    .select("id, slug, name, description, icon_url, is_automatic, auto_rule, reward_card_id, is_active, sort_order")
    .order("sort_order")
    .order("created_at");
  if (error) {
    return (
      <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
        No se pudo leer el catálogo de medallas. ¿Ya corriste las migraciones 20261108000000 y 20261109000000 en este proyecto?
      </p>
    );
  }
  const rows = (data ?? []) as (Omit<MedalRow, "auto_rule"> & { auto_rule: MedalRule | null })[];

  // Todas las cartas (también las inactivas y las secretas: el admin las lee todas) para los buscadores. Por páginas.
  const cards = await fetchAllPages<{ id: string; name: string; is_active: boolean }>(async (from, to) => {
    const res = await admin.from("cards").select("id, name, is_active").order("name").order("id").range(from, to);
    return { data: res.data as { id: string; name: string; is_active: boolean }[] | null, error: res.error };
  });
  const cardOptions: CardOption[] = cards.map((c) => ({ id: c.id, name: c.is_active ? c.name : `${c.name} (inactiva)` }));
  const cardNames = new Map(cardOptions.map((c) => [c.id, c.name]));

  // Cuántos jugadores tienen cada medalla.
  const holders = await Promise.all(
    rows.map(async (m) => {
      const { count } = await admin.from("user_medals").select("user_id", { count: "exact", head: true }).eq("medal_id", m.id);
      return count ?? 0;
    }),
  );

  const medals: AdminMedal[] = rows.map((m, i) => ({
    ...m,
    reward_card_name: m.reward_card_id ? (cardNames.get(m.reward_card_id) ?? "Carta que ya no existe") : null,
    holders: holders[i],
  }));

  return (
    <div className="flex flex-col gap-6">
      <section className="flex flex-col gap-1">
        <h1 className="text-2xl">Medallas</h1>
        <p className="max-w-3xl text-sm text-marca-noche/70">
          El catálogo de medallas del juego. Las automáticas se otorgan solas cuando el jugador cumple su regla (las de cartas se
          revisan cada vez que cambia su colección). Las manuales las das tú desde Usuarios. Una medalla no se borra: se desactiva, y
          quien ya la tiene la conserva con su carta. Una carta elegida como recompensa se marca sola como carta de medalla: nunca sale
          en sobres ni de premio por defecto, y queda oculta en la Colección hasta que el jugador la gane.
        </p>
      </section>
      <MedalsAdmin medals={medals} cards={cardOptions} />
    </div>
  );
}
