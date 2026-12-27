import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { seasonPhase } from "@/lib/seasons/admin";
import type { AdminSeason, LeaderboardRow, WinnersPreview } from "@/lib/seasons/types";
import { ChestForm, CreateSeasonForm, Leaderboard, SeasonCard } from "./forms";

export const metadata = { title: "Temporada" };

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

export default async function SeasonAdminPage({
  searchParams,
}: {
  searchParams: Promise<{ temporada?: string; excluidos?: string }>;
}) {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();
  const params = await searchParams;

  const admin = createAdminClient();
  const [seasonsRes, settingsRes, nowRes] = await Promise.all([
    admin.from("seasons").select("*").order("starts_at", { ascending: false }),
    admin.from("game_settings").select("season_chest_image_url").eq("id", true).single(),
    admin.rpc("game_now"),
  ]);

  if (seasonsRes.error) {
    return <ErrorBox>No se pudo leer las temporadas. ¿Ya corriste la migración 20261027000000 en este proyecto?</ErrorBox>;
  }
  const seasons = (seasonsRes.data ?? []) as AdminSeason[];
  // La hora del juego (con el reloj de pruebas); si no se puede leer, la real.
  const nowMs = typeof nowRes.data === "string" ? new Date(nowRes.data).getTime() : Date.now();
  const phases = new Map(seasons.map((s) => [s.id, seasonPhase(s, nowMs)]));

  // La vista previa de los ganadores, solo de las temporadas que terminaron y no están anunciadas.
  const previews = new Map<string, WinnersPreview | null>();
  await Promise.all(
    seasons
      .filter((s) => ["terminada", "cerrada"].includes(phases.get(s.id) ?? ""))
      .map(async (s) => {
        const { data } = await admin.rpc("admin_preview_winners", { p_season_id: s.id });
        previews.set(s.id, (data as WinnersPreview | null) ?? null);
      }),
  );

  // La lista privada: la temporada elegida o, por defecto, la que está en curso (o la última).
  const current = seasons.find((s) => ["en_curso", "en_curso_abierta"].includes(phases.get(s.id) ?? "")) ?? seasons[0] ?? null;
  const selected = seasons.find((s) => s.id === params.temporada) ?? current;
  const onlyExcluded = params.excluidos === "1";
  let rows: LeaderboardRow[] = [];
  if (selected) {
    const { data } = await admin.rpc("admin_season_leaderboard", { p_season_id: selected.id, p_limit: 1000 });
    rows = ((data ?? []) as LeaderboardRow[]).filter((r) => (onlyExcluded ? r.excluded : true));
  }

  const hasOpen = seasons.some((s) => s.ends_at === null);
  const hasNext = (s: AdminSeason) => seasons.some((o) => o.id !== s.id && new Date(o.starts_at) >= new Date(s.starts_at));
  const chest = (settingsRes.data as { season_chest_image_url: string | null } | null)?.season_chest_image_url ?? null;

  return (
    <div className="flex flex-col gap-10">
      <Section
        title="Temporadas"
        hint="Un ranking privado de monedas ganadas: los jugadores solo ven su total, su ritmo y una franja, nunca la posición ni los totales de otros. Una temporada sin fecha de fin está abierta; al ponerle fecha de fin se crea la siguiente."
      >
        {seasons.length === 0 ? (
          <p className="rounded-lg border border-line bg-surface px-4 py-6 text-center text-sm text-muted">Todavía no hay temporadas. Crea la primera abajo.</p>
        ) : (
          <ul className="flex flex-col gap-3">
            {seasons.map((s) => (
              <SeasonCard key={s.id} season={s} phase={phases.get(s.id)!} hasNext={hasNext(s)} preview={previews.get(s.id) ?? null} />
            ))}
          </ul>
        )}
      </Section>

      <Section
        title="Crear una temporada"
        hint={hasOpen ? "Hay una temporada abierta: ponle fecha de fin para programar la siguiente." : "Sin fecha de fin queda abierta y los jugadores ven el «ritmo»; con fecha de fin, la «temporada perfecta» y la cuenta regresiva."}
      >
        <CreateSeasonForm />
      </Section>

      <Section title="Cofre" hint="El adorno que ven los jugadores mientras la temporada no muestra un premio personalizado.">
        <ChestForm current={chest} />
      </Section>

      <Section title="Ranking privado" hint="Solo lo ve el admin. Quien tenga marca de excluido o esté baneado no cuenta en la franja ni gana.">
        {seasons.length === 0 || !selected ? (
          <p className="text-sm text-muted">Cuando haya una temporada, aquí sale su lista.</p>
        ) : (
          <>
            <nav aria-label="Elegir temporada" className="flex flex-wrap gap-2">
              {seasons.map((s) => (
                <Link
                  key={s.id}
                  href={`${ADMIN.temporada}?temporada=${s.id}${onlyExcluded ? "&excluidos=1" : ""}`}
                  scroll={false}
                  aria-current={s.id === selected.id ? "page" : undefined}
                  className={`flex min-h-11 items-center rounded border px-3 text-sm font-semibold ${
                    s.id === selected.id ? "border-accent bg-accent/10 text-accent" : "border-line-strong bg-surface text-fg/80 hover:border-accent"
                  }`}
                >
                  {s.name}
                </Link>
              ))}
              <Link
                href={`${ADMIN.temporada}?temporada=${selected.id}${onlyExcluded ? "" : "&excluidos=1"}`}
                scroll={false}
                aria-pressed={onlyExcluded}
                className={`flex min-h-11 items-center rounded border px-3 text-sm font-semibold ${
                  onlyExcluded ? "border-danger bg-danger/10 text-danger" : "border-line-strong bg-surface text-fg/80 hover:border-accent"
                }`}
              >
                Solo excluidos
              </Link>
            </nav>
            <Leaderboard seasonId={selected.id} rows={rows} closed={selected.closed_at !== null} />
          </>
        )}
      </Section>
    </div>
  );
}
