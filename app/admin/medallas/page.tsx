import Link from "next/link";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { fetchAllPages } from "@/lib/utils/paginate";
import type { AdminFamily, AdminLevel, AdminTitle } from "@/lib/medals/types";
import { FamiliesAdmin, type CardOption } from "./families-admin";
import { GenericIconForm } from "./generic-icon-form";

export const metadata = { title: "Medallas" };

type LevelRow = Omit<AdminLevel, "holders" | "value" | "is_active"> & {
  family_id: string | null;
  level_value: number | null;
  level_active: boolean;
};

export default async function AdminMedallasPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const [families, levels, titles, settings] = await Promise.all([
    admin.from("medal_families").select("id, name, icon_url, rule_type, rule_params, is_active, sort_order, visibility").order("sort_order").order("created_at"),
    admin
      .from("medals")
      .select("id, family_id, name, level_value, level_order, starts_title_id, manual_name, description, reward_card_id, level_active")
      .order("level_order"),
    admin.from("medal_titles").select("id, name, is_base, mark_url, color_token, color_hex, intensity, sort_order").order("sort_order"),
    admin.from("game_settings").select("medal_generic_icon_url").eq("id", true).maybeSingle(),
  ]);
  if (families.error || levels.error || titles.error || settings.error) {
    return (
      <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
        No se pudo leer el catálogo de medallas. ¿Ya corriste la migración 20261118000000 en este proyecto?
      </p>
    );
  }

  // Todas las cartas (también las inactivas y las secretas: el admin las lee todas) para los buscadores. Por páginas.
  const cards = await fetchAllPages<{ id: string; name: string; is_active: boolean }>(async (from, to) => {
    const res = await admin.from("cards").select("id, name, is_active").order("name").order("id").range(from, to);
    return { data: res.data as { id: string; name: string; is_active: boolean }[] | null, error: res.error };
  });
  const cardOptions: CardOption[] = cards.map((c) => ({ id: c.id, name: c.is_active ? c.name : `${c.name} (inactiva)` }));

  // Cuántos jugadores tienen cada nivel.
  const owned = await fetchAllPages<{ medal_id: string }>(async (from, to) => {
    const res = await admin.from("user_medals").select("medal_id").order("user_id").order("medal_id").range(from, to);
    return { data: res.data as { medal_id: string }[] | null, error: res.error };
  });
  const holders = new Map<string, number>();
  for (const row of owned) holders.set(row.medal_id, (holders.get(row.medal_id) ?? 0) + 1);

  const rows = (levels.data ?? []) as LevelRow[];
  const list: AdminFamily[] = ((families.data ?? []) as Omit<AdminFamily, "levels">[]).map((family) => ({
    ...family,
    levels: rows
      .filter((row) => row.family_id === family.id)
      .map((row) => ({
        id: row.id,
        name: row.name,
        value: row.level_value,
        level_order: row.level_order,
        starts_title_id: row.starts_title_id,
        manual_name: row.manual_name,
        description: row.description,
        reward_card_id: row.reward_card_id,
        is_active: row.level_active,
        holders: holders.get(row.id) ?? 0,
      })),
  }));

  return (
    <div className="flex flex-col gap-6">
      <section className="flex flex-col gap-2">
        <h1 className="text-2xl">Medallas</h1>
        <p className="max-w-3xl text-sm text-marca-noche/70">
          Cada familia tiene un ícono y una regla; sus niveles son las medallas que se ganan. El nombre de cada nivel se arma solo
          con el título que le toque y su número. Las automáticas se otorgan solas cuando el jugador cumple la regla; las manuales
          las das tú desde Usuarios. Desactivar un nivel lo deja en quien ya lo tiene; borrarlo se lo quita.
        </p>
        <Link href="/admin/titulos" className="self-start text-sm font-semibold text-marca-violeta underline underline-offset-4">
          Editar los títulos (nombres, marcas y colores)
        </Link>
      </section>
      <GenericIconForm iconUrl={(settings.data as { medal_generic_icon_url: string | null } | null)?.medal_generic_icon_url ?? null} />
      <FamiliesAdmin families={list} titles={(titles.data ?? []) as AdminTitle[]} cards={cardOptions} />
    </div>
  );
}
