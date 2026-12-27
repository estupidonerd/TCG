import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { forgeRulesLines } from "@/lib/forge/admin";
import { formatDay } from "@/lib/challenges/daily/share";
import type { AdminForgeItem, ForgeOdds, ForgeSettings, ForgeStats } from "@/lib/forge/types";
import type { Rarity } from "@/lib/supabase/types";
import { ForgeItemsAdmin } from "./items-admin";
import { SettingsForm } from "./settings-form";
import { Simulator, type SimCard } from "./simulator";

export const metadata = { title: "Forja" };

const DAY_OPTIONS = [7, 14, 30];

function Section({ title, hint, children }: { title: string; hint?: string; children: React.ReactNode }) {
  return (
    <section className="flex flex-col gap-3">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-lg">{title}</h2>
        {hint && <p className="text-sm text-muted">{hint}</p>}
      </div>
      {children}
    </section>
  );
}

function ErrorBox({ children }: { children: React.ReactNode }) {
  return <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">{children}</p>;
}

export default async function ForgeAdminPage({ searchParams }: { searchParams: Promise<{ dias?: string }> }) {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const params = await searchParams;
  const requested = Number(params.dias);
  const days = DAY_OPTIONS.includes(requested) ? requested : 14;

  const admin = createAdminClient();
  const [settingsRes, consolationRes, cardsRes, statsRes, itemsRes] = await Promise.all([
    admin
      .from("game_settings")
      .select("forge_min_cards, forge_max_cards, forge_keep_copies, forge_fail_floor, forge_odds")
      .eq("id", true)
      .single(),
    admin.from("forge_consolation_values").select("rarity, coins"),
    // Las cartas que se pueden simular: activas y no legendarias (las variantes también).
    admin
      .from("cards")
      .select("id, name, rarity, variant_of")
      .eq("is_active", true)
      .neq("rarity", "legendaria")
      .order("name"),
    admin.rpc("admin_forge_stats", { p_days: days }),
    admin.rpc("admin_list_forge_items"),
  ]);

  if (settingsRes.error || !settingsRes.data || consolationRes.error) {
    return (
      <ErrorBox>
        No se pudo leer la configuración de la forja. ¿Ya corriste las migraciones 20261021000000 y 20261110000000 en este proyecto?
      </ErrorBox>
    );
  }

  const consolation = Object.fromEntries(
    ((consolationRes.data ?? []) as { rarity: string; coins: number }[]).map((r) => [r.rarity, r.coins]),
  );
  const settings: ForgeSettings = {
    minCards: settingsRes.data.forge_min_cards,
    maxCards: settingsRes.data.forge_max_cards,
    keepCopies: settingsRes.data.forge_keep_copies,
    failFloor: Number(settingsRes.data.forge_fail_floor),
    odds: settingsRes.data.forge_odds as ForgeOdds,
    consolation: {
      comun: consolation.comun ?? 0,
      rara: consolation.rara ?? 0,
      epica: consolation.epica ?? 0,
      legendaria: consolation.legendaria ?? 0,
    },
  };
  const simCards: SimCard[] = ((cardsRes.data ?? []) as { id: string; name: string; rarity: Rarity; variant_of: string | null }[]).map(
    (c) => ({ id: c.id, name: c.name, rarity: c.rarity, isVariant: c.variant_of !== null }),
  );
  const stats = (statsRes.data ?? null) as ForgeStats | null;
  const items = (itemsRes.data ?? []) as AdminForgeItem[];

  return (
    <div className="flex flex-col gap-10">
      <Section
        title="Ajustes"
        hint="Todo es editable y vale desde la próxima forja. La base revisa los límites."
      >
        <SettingsForm initial={settings} />
      </Section>

      <Section
        title="Objetos de forja"
        hint="Cada forja admite como máximo uno, y se gasta aunque falle. Se venden en la Tienda («Objetos de forja») o se regalan desde Entregas > Regalos. No se borran: se desactivan."
      >
        {itemsRes.error ? <ErrorBox>No se pudieron leer los objetos.</ErrorBox> : <ForgeItemsAdmin items={items} />}
      </Section>

      <Section
        title="Cómo se calculan los pesos"
        hint="Las reglas exactas, con los números que tienes guardados ahora mismo."
      >
        <ul className="flex flex-col gap-2 rounded-lg border border-line bg-surface p-4 text-sm text-fg">
          {forgeRulesLines(settings).map((line) => (
            <li key={line} className="list-inside list-disc">
              {line}
            </li>
          ))}
        </ul>
      </Section>

      <Section
        title="Simulador"
        hint="Elige cartas y cuántas copias, y simula forjas sin tocar ningún dato de nadie. Sirve para calibrar los pesos."
      >
        <Simulator cards={simCards} items={items} />
      </Section>

      <Section title="Estadísticas" hint="Forjas por día de juego, resultados y los jugadores que más forjan.">
        <nav aria-label="Elegir cuántos días" className="flex flex-wrap gap-2">
          {DAY_OPTIONS.map((option) => (
            <Link
              key={option}
              href={option === 14 ? ADMIN.forja : `${ADMIN.forja}?dias=${option}`}
              scroll={false}
              aria-current={option === days ? "page" : undefined}
              className={`flex min-h-11 items-center rounded border px-3 text-sm font-semibold ${
                option === days ? "border-accent bg-accent/10 text-accent" : "border-line-strong bg-surface text-fg/80 hover:border-accent"
              }`}
            >
              Últimos {option} días
            </Link>
          ))}
        </nav>
        {statsRes.error || !stats ? (
          <ErrorBox>No se pudieron leer las estadísticas.</ErrorBox>
        ) : (
          <div className="grid gap-6 lg:grid-cols-2">
            <div className="overflow-x-auto rounded-lg border border-line bg-surface">
              <table className="w-full text-left text-sm">
                <caption className="sr-only">Forjas por día</caption>
                <thead className="border-b border-line text-xs uppercase text-muted">
                  <tr>
                    <th scope="col" className="px-3 py-2">Día</th>
                    <th scope="col" className="px-3 py-2 text-right">Forjas</th>
                    <th scope="col" className="px-3 py-2 text-right">Con objeto</th>
                    <th scope="col" className="px-3 py-2 text-right">Cartas</th>
                    <th scope="col" className="px-3 py-2 text-right">Var.</th>
                    <th scope="col" className="px-3 py-2 text-right">Rara</th>
                    <th scope="col" className="px-3 py-2 text-right">Épica</th>
                    <th scope="col" className="px-3 py-2 text-right">Común</th>
                    <th scope="col" className="px-3 py-2 text-right">Leg.</th>
                    <th scope="col" className="px-3 py-2 text-right">Falla</th>
                  </tr>
                </thead>
                <tbody>
                  {stats.days.length === 0 ? (
                    <tr>
                      <td colSpan={10} className="px-3 py-4 text-center text-muted">Todavía nadie forjó.</td>
                    </tr>
                  ) : (
                    stats.days.map((d) => (
                      <tr key={d.day} className="border-b border-line last:border-0">
                        <th scope="row" className="px-3 py-2 font-semibold text-fg">{formatDay(d.day)}</th>
                        <td className="px-3 py-2 text-right tabular-nums">{d.forges}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.items}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.cards}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.variant}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.rare}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.epic}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.common}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.legendary}</td>
                        <td className="px-3 py-2 text-right tabular-nums">{d.fail}</td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>
            <div className="flex flex-col gap-4">
              <div className="rounded-lg border border-line bg-surface p-4 text-sm text-fg">
                <p className="font-semibold">Resultados ({stats.outcomes.total} forjas)</p>
                <p className="mt-1 text-muted">
                  Variante {stats.outcomes.variant} · Rara {stats.outcomes.rare} · Épica {stats.outcomes.epic} · Común{" "}
                  {stats.outcomes.common} · Legendaria {stats.outcomes.legendary} · Falla {stats.outcomes.fail}
                </p>
                {stats.items.length > 0 && (
                  <p className="mt-2 text-muted">
                    Objetos usados: {stats.items.map((i) => `${i.name} ${i.forges} (fallaron ${i.fail})`).join(" · ")}
                  </p>
                )}
              </div>
              <div className="overflow-x-auto rounded-lg border border-line bg-surface">
                <table className="w-full text-left text-sm">
                  <caption className="sr-only">Los 10 jugadores que más forjan</caption>
                  <thead className="border-b border-line text-xs uppercase text-muted">
                    <tr>
                      <th scope="col" className="px-3 py-2">Jugador</th>
                      <th scope="col" className="px-3 py-2 text-right">Forjas</th>
                      <th scope="col" className="px-3 py-2 text-right">Cartas puestas</th>
                    </tr>
                  </thead>
                  <tbody>
                    {stats.top_players.length === 0 ? (
                      <tr>
                        <td colSpan={3} className="px-3 py-4 text-center text-muted">Todavía nadie forjó.</td>
                      </tr>
                    ) : (
                      stats.top_players.map((p, i) => (
                        <tr key={`${p.player}-${i}`} className="border-b border-line last:border-0">
                          <th scope="row" className="px-3 py-2 font-semibold text-fg">{p.player}</th>
                          <td className="px-3 py-2 text-right tabular-nums">{p.forges}</td>
                          <td className="px-3 py-2 text-right tabular-nums">{p.cards}</td>
                        </tr>
                      ))
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        )}
      </Section>
    </div>
  );
}
