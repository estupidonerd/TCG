import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { formatDay } from "@/lib/challenges/daily/share";
import { addDays, kindLabel, parseDay, readWeights, type DailySettings } from "@/lib/challenges/daily/admin";
import { RegenerateButton } from "./regenerate-button";
import { SettingsForm } from "./settings-form";

export const metadata = { title: "Diario" };

type PreviewQuestion = {
  position: number;
  kind: string;
  difficulty: number;
  prompt: string;
  options: string[];
  correct_index: number;
  fact: string | null;
  source: { episodes?: string[]; quotes?: string[] } | null;
  seconds_limit: number;
};
type Preview = { exists: boolean; day: string; question_count?: number; attempts?: number; questions?: PreviewQuestion[] };
type DayStat = { day: string; started: number; completed: number; avg_correct: number | null; timed_out: number };
type KindStat = { kind: string; answered: number; correct: number; timed_out: number; rate: number | null };
type Stats = { days: DayStat[]; by_kind: KindStat[] };
type Report = {
  id: string;
  day: string;
  position: number;
  note: string | null;
  created_at: string;
  player: string | null;
  kind: string;
  prompt: string;
  options: string[];
  correct_index: number;
  fact: string | null;
};

const DIFFICULTY = ["", "Fácil", "Media", "Difícil"];
const decimal = (value: number | null) => (value === null ? "—" : String(value).replace(".", ","));
const percent = (value: number | null) => (value === null ? "—" : `${Math.round(value * 100)} %`);
const stamp = new Intl.DateTimeFormat("es-CO", { dateStyle: "medium", timeStyle: "short", timeZone: "America/Bogota" });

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
  return (
    <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">{children}</p>
  );
}

export default async function DailyAdminPage({ searchParams }: { searchParams: Promise<{ dia?: string }> }) {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const { data: settingsRow, error: settingsError } = await admin
    .from("game_settings")
    .select(
      "daily_question_count, daily_coins_per_correct, daily_perfect_bonus, daily_seconds_per_question, daily_seconds_extra_long, daily_kind_weights",
    )
    .eq("id", true)
    .single();
  if (settingsError || !settingsRow) {
    return (
      <ErrorBox>
        No se pudo leer la configuración del reto diario. ¿Ya corriste las migraciones 20261013000000 y
        20261014000000 en este proyecto?
      </ErrorBox>
    );
  }
  const settings: DailySettings = {
    questionCount: settingsRow.daily_question_count,
    coinsPerCorrect: settingsRow.daily_coins_per_correct,
    perfectBonus: settingsRow.daily_perfect_bonus,
    secondsPerQuestion: settingsRow.daily_seconds_per_question,
    secondsExtraLong: settingsRow.daily_seconds_extra_long,
    weights: readWeights(settingsRow.daily_kind_weights),
  };

  // El día del juego (con el reloj de pruebas, si está activo) y el que se está viendo.
  const { data: todayRaw } = await admin.rpc("game_day");
  const today = parseDay(todayRaw);
  const params = await searchParams;
  const day = parseDay(params.dia) ?? today;

  const [previewRes, statsRes, reportsRes] = await Promise.all([
    day ? admin.rpc("admin_preview_daily_round", { p_day: day }) : Promise.resolve({ data: null, error: null }),
    admin.rpc("admin_daily_stats", { p_days: 14 }),
    admin.rpc("admin_list_question_reports"),
  ]);
  const preview = (previewRes.data ?? null) as Preview | null;
  const stats = (statsRes.data ?? null) as Stats | null;
  const reports = (reportsRes.data ?? []) as Report[];

  const dayLinks = today ? [-2, -1, 0, 1, 2, 3, 4, 5, 6, 7].map((offset) => addDays(today, offset)) : [];
  const canChange = Boolean(today && day && day >= today && day <= addDays(today, 30));

  return (
    <div className="flex flex-col gap-10">
      <Section
        title="Ajustes"
        hint="Cuántas preguntas hay, cuánto se gana y con qué frecuencia sale cada tipo de pregunta."
      >
        <SettingsForm initial={settings} />
      </Section>

      <Section
        title="Ronda de un día"
        hint="Las preguntas con sus respuestas. La ronda de cada día se arma sola cuando el primer jugador la pide; aquí puedes adelantarla o cambiarla mientras nadie la haya empezado."
      >
        <nav aria-label="Elegir día" className="flex flex-wrap gap-2">
          {dayLinks.map((link) => {
            const active = link === day;
            const label = link === today ? "Hoy" : link === addDays(today ?? link, 1) ? "Mañana" : link.slice(5).replace("-", "/");
            return (
              <Link
                key={link}
                href={link === today ? ADMIN.diario : `${ADMIN.diario}?dia=${link}`}
                // Cambiar de día no sube la página: te quedas mirando la ronda.
                scroll={false}
                aria-current={active ? "page" : undefined}
                className={`flex min-h-11 items-center rounded border px-3 text-sm font-semibold ${
                  active ? "border-accent bg-accent/10 text-accent" : "border-line-strong bg-surface text-fg/80 hover:border-accent"
                }`}
              >
                {label}
              </Link>
            );
          })}
        </nav>

        {previewRes.error ? (
          <ErrorBox>No se pudo leer la ronda de ese día.</ErrorBox>
        ) : !preview || !day ? null : (
          <div className="flex flex-col gap-4 rounded-lg border border-line bg-surface p-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <p className="text-sm font-semibold text-fg">
                {formatDay(day)}
                {preview.exists && (
                  <span className="font-normal text-muted">
                    {" "}
                    · {preview.question_count} preguntas · {preview.attempts ?? 0}{" "}
                    {preview.attempts === 1 ? "jugador la empezó" : "jugadores la empezaron"}
                  </span>
                )}
              </p>
              {canChange && (preview.attempts ?? 0) === 0 && <RegenerateButton day={day} exists={preview.exists} />}
            </div>

            {!preview.exists ? (
              <p className="text-sm text-muted">
                Todavía no hay ronda para este día: se arma sola cuando el primer jugador abre el reto
                {canChange ? ", o puedes generarla ahora." : "."}
              </p>
            ) : (
              <ol className="flex flex-col gap-4">
                {(preview.questions ?? []).map((q) => (
                  <li key={q.position} className="flex flex-col gap-2 border-t border-line pt-4 first:border-t-0 first:pt-0">
                    <p className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-muted">
                      <span className="rounded bg-accent/10 px-2 py-0.5 font-bold text-accent">Pregunta {q.position}</span>
                      <span>{kindLabel(q.kind)}</span>
                      <span>· {DIFFICULTY[q.difficulty] ?? q.difficulty}</span>
                      <span>· {q.seconds_limit === 0 ? "sin límite" : `${q.seconds_limit} s`}</span>
                    </p>
                    <p className="text-base font-semibold text-fg">{q.prompt}</p>
                    <ul className="flex flex-col gap-1">
                      {q.options.map((option, index) => (
                        <li
                          key={index}
                          className={`rounded border px-3 py-1.5 text-sm ${
                            index === q.correct_index
                              ? "border-acierto bg-acierto/10 font-bold text-fg"
                              : "border-line text-fg/70"
                          }`}
                        >
                          {index === q.correct_index && <span className="mr-1">✓</span>}
                          {option}
                          {index === q.correct_index && <span className="sr-only"> (respuesta correcta)</span>}
                        </li>
                      ))}
                    </ul>
                    {q.fact && <p className="text-sm text-muted">Dato curioso: {q.fact}</p>}
                  </li>
                ))}
              </ol>
            )}
          </div>
        )}
      </Section>

      <Section title="Últimos 14 días" hint="Cuántos jugadores empezaron y terminaron el reto, y cuánto acertaron en promedio.">
        {statsRes.error || !stats ? (
          <ErrorBox>No se pudieron leer las estadísticas.</ErrorBox>
        ) : (
          <div className="grid gap-6 lg:grid-cols-2">
            <div className="overflow-x-auto rounded-lg border border-line bg-surface">
              <table className="w-full text-left text-sm">
                <caption className="sr-only">Participación por día</caption>
                <thead className="border-b border-line text-xs uppercase text-muted">
                  <tr>
                    <th scope="col" className="px-3 py-2">Día</th>
                    <th scope="col" className="px-3 py-2 text-right">Empezaron</th>
                    <th scope="col" className="px-3 py-2 text-right">Terminaron</th>
                    <th scope="col" className="px-3 py-2 text-right">Aciertos (prom.)</th>
                    <th scope="col" className="px-3 py-2 text-right">Sin tiempo</th>
                  </tr>
                </thead>
                <tbody>
                  {stats.days.map((row) => (
                    <tr key={row.day} className="border-b border-line last:border-0">
                      <th scope="row" className="px-3 py-2 font-semibold text-fg">{row.day.slice(5).replace("-", "/")}</th>
                      <td className="px-3 py-2 text-right tabular-nums">{row.started}</td>
                      <td className="px-3 py-2 text-right tabular-nums">{row.completed}</td>
                      <td className="px-3 py-2 text-right tabular-nums">{decimal(row.avg_correct)}</td>
                      <td className="px-3 py-2 text-right tabular-nums">{row.timed_out}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <div className="overflow-x-auto rounded-lg border border-line bg-surface">
              <table className="w-full text-left text-sm">
                <caption className="sr-only">Resultados por tipo de pregunta</caption>
                <thead className="border-b border-line text-xs uppercase text-muted">
                  <tr>
                    <th scope="col" className="px-3 py-2">Tipo</th>
                    <th scope="col" className="px-3 py-2 text-right">Respondidas</th>
                    <th scope="col" className="px-3 py-2 text-right">Aciertos</th>
                    <th scope="col" className="px-3 py-2 text-right">Sin tiempo</th>
                  </tr>
                </thead>
                <tbody>
                  {stats.by_kind.length === 0 ? (
                    <tr>
                      <td colSpan={4} className="px-3 py-4 text-center text-muted">Todavía nadie respondió.</td>
                    </tr>
                  ) : (
                    stats.by_kind.map((row) => (
                      <tr key={row.kind} className="border-b border-line last:border-0">
                        <th scope="row" className="px-3 py-2 font-semibold text-fg">{kindLabel(row.kind)}</th>
                        <td className="px-3 py-2 text-right tabular-nums">{row.answered}</td>
                        <td className="px-3 py-2 text-right tabular-nums">
                          {row.correct} <span className="text-muted">({percent(row.rate)})</span>
                        </td>
                        <td className="px-3 py-2 text-right tabular-nums">{row.timed_out}</td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>
          </div>
        )}
      </Section>

      <Section title="Preguntas reportadas" hint="Lo que los jugadores marcaron como mal o confuso (las 200 más recientes).">
        {reportsRes.error ? (
          <ErrorBox>No se pudieron leer los reportes.</ErrorBox>
        ) : reports.length === 0 ? (
          <p className="rounded-lg border border-line bg-surface px-4 py-6 text-center text-sm text-muted">
            Nadie ha reportado preguntas.
          </p>
        ) : (
          <ul className="flex flex-col gap-3">
            {reports.map((report) => (
              <li key={report.id} className="flex flex-col gap-2 rounded-lg border border-line bg-surface p-4">
                <p className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-muted">
                  <span className="font-bold text-fg">{report.player ?? "Cuenta eliminada"}</span>
                  <span>· {stamp.format(new Date(report.created_at))}</span>
                  <span>· Ronda del {formatDay(report.day)}, pregunta {report.position}</span>
                  <span>· {kindLabel(report.kind)}</span>
                </p>
                {report.note ? (
                  <p className="rounded bg-highlight/30 px-3 py-2 text-sm text-fg">«{report.note}»</p>
                ) : (
                  <p className="text-sm text-muted">Sin nota.</p>
                )}
                <p className="text-sm font-semibold text-fg">{report.prompt}</p>
                <p className="text-sm text-fg/80">
                  Opciones: {report.options.map((o, i) => (i === report.correct_index ? `${o} ✓` : o)).join(" · ")}
                </p>
                {report.fact && <p className="text-sm text-muted">Dato curioso: {report.fact}</p>}
              </li>
            ))}
          </ul>
        )}
      </Section>
    </div>
  );
}
