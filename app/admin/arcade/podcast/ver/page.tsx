import { ADMIN } from "@/lib/admin/routes";
import Form from "next/form";
import Link from "next/link";
import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { fetchAllPages } from "@/lib/supabase/fetch-all-pages";
import { CardLinkButton } from "./card-link-button";
import { QuoteToggle } from "./quote-toggle";

export const metadata = { title: "Podcast · Ver y buscar" };

const PAGE_SIZE = 25;
const norm = (s: string) => s.trim().replace(/\s+/g, " ").toLowerCase();

type Episode = {
  id: string;
  episode_number: number | null;
  work_title: string;
  air_date: string | null;
  season_label: string | null;
  juan_score: number | null;
  diego_score: number | null;
  podcast_score: number | null;
  genre: string | null;
  trait: string | null;
  card_id: string | null;
};
type Quote = {
  id: string;
  episode_id: string;
  speaker: "juan" | "diego";
  quote_text: string;
  active: boolean;
  work_unspecified: boolean;
};
type CardRow = { id: string; name: string };

const score = (v: number | null) => (v === null ? "—" : String(v).replace(".", ","));
const dateFormat = new Intl.DateTimeFormat("es-CO", { timeZone: "UTC", year: "numeric", month: "short", day: "numeric" });

export default async function PodcastViewPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; pagina?: string }>;
}) {
  // Repite el guard del layout: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const params = await searchParams;
  const q = (params.q ?? "").trim().slice(0, 100);
  const page = Math.max(1, Math.floor(Number(params.pagina) || 1));
  const from = (page - 1) * PAGE_SIZE;

  const admin = createAdminClient();
  let query = admin
    .from("podcast_episodes")
    .select(
      "id, episode_number, work_title, air_date, season_label, juan_score, diego_score, podcast_score, genre, trait, card_id",
      { count: "exact" },
    )
    .order("air_date", { ascending: false, nullsFirst: false })
    .order("work_title")
    .range(from, from + PAGE_SIZE - 1);
  if (q) query = query.ilike("work_title", `%${q.replace(/[\\%_]/g, "\\$&")}%`);

  const { data: episodeData, count, error } = await query;
  if (error) {
    return (
      <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
        No se pudieron leer las obras. ¿Ya corriste la migración 20261008000000_podcast_data.sql en este
        proyecto?
      </p>
    );
  }
  const episodes = (episodeData ?? []) as Episode[];
  const total = count ?? 0;
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));

  const ids = episodes.map((e) => e.id);
  // Las filas con número de episodio, para saber qué episodios hablan de varias obras (misma
  // temporada y mismo número).
  const numbered = await fetchAllPages<{ id: string; season_label: string | null; episode_number: number; work_title: string }>(
    (a, b) =>
      admin
        .from("podcast_episodes")
        .select("id, season_label, episode_number, work_title")
        .not("episode_number", "is", null)
        .order("id")
        .range(a, b),
  );
  const worksByEpisode = new Map<string, { id: string; title: string }[]>();
  for (const row of numbered) {
    const key = `${norm(row.season_label ?? "")}|${row.episode_number}`;
    worksByEpisode.set(key, [...(worksByEpisode.get(key) ?? []), { id: row.id, title: row.work_title }]);
  }

  const [quotes, cards] = await Promise.all([
    ids.length === 0
      ? Promise.resolve([] as Quote[])
      : admin
          .from("podcast_quotes")
          .select("id, episode_id, speaker, quote_text, active, work_unspecified")
          .in("episode_id", ids)
          .order("created_at")
          .order("id")
          .then(({ data }) => (data ?? []) as Quote[]),
    episodes.length === 0
      ? Promise.resolve([] as CardRow[])
      : fetchAllPages<CardRow>((a, b) => admin.from("cards").select("id, name").order("id").range(a, b)),
  ]);

  const quotesByEpisode = new Map<string, Quote[]>();
  for (const quote of quotes) {
    const list = quotesByEpisode.get(quote.episode_id) ?? [];
    list.push(quote);
    quotesByEpisode.set(quote.episode_id, list);
  }
  const cardsByName = new Map<string, CardRow[]>();
  const cardById = new Map<string, CardRow>();
  for (const card of cards) {
    cardById.set(card.id, card);
    const key = norm(card.name);
    cardsByName.set(key, [...(cardsByName.get(key) ?? []), card]);
  }

  const href = (p: number) => `${ADMIN.podcastVer}?${new URLSearchParams({ ...(q ? { q } : {}), ...(p > 1 ? { pagina: String(p) } : {}) }).toString()}`;

  return (
    <div className="flex flex-col gap-4">
      {/* Form de Next.js: busca sin recargar la página (el menú, el resumen y el lugar donde estás se quedan). */}
      <Form action={ADMIN.podcastVer} scroll={false} className="flex flex-wrap gap-2">
        <label className="flex-1">
          <span className="sr-only">Buscar obra</span>
          <input
            type="search"
            name="q"
            // key: al «Quitar búsqueda» el campo se vacía (si no, conservaría lo escrito).
            key={q}
            defaultValue={q}
            maxLength={100}
            placeholder="Buscar por obra…"
            className="min-h-11 w-full min-w-48 rounded border border-line-strong bg-surface px-3 text-sm text-fg focus:border-accent focus:outline-none"
          />
        </label>
        <button
          type="submit"
          className="min-h-11 rounded bg-primary px-4 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90"
        >
          Buscar
        </button>
        {q && (
          <Link
            href={ADMIN.podcastVer}
            scroll={false}
            className="flex min-h-11 items-center rounded border border-line-strong bg-surface px-4 text-sm font-semibold text-fg hover:border-accent hover:text-accent"
          >
            Quitar búsqueda
          </Link>
        )}
      </Form>

      <p role="status" className="text-sm text-muted">
        {total === 0
          ? q
            ? `Ninguna obra coincide con «${q}».`
            : "Todavía no hay obras. Importa un CSV en la primera pestaña."
          : `${total.toLocaleString("es-CO")} ${total === 1 ? "obra" : "obras"}${q ? ` con «${q}»` : ""} · página ${page} de ${pages}`}
      </p>

      <ul className="flex flex-col gap-2">
        {episodes.map((episode) => {
          const list = quotesByEpisode.get(episode.id) ?? [];
          const activeCount = list.filter((x) => x.active).length;
          const linked = episode.card_id ? cardById.get(episode.card_id) : null;
          const matches = cardsByName.get(norm(episode.work_title)) ?? [];
          // Otras obras del mismo episodio (misma temporada y número).
          const others =
            episode.episode_number === null
              ? []
              : (worksByEpisode.get(`${norm(episode.season_label ?? "")}|${episode.episode_number}`) ?? []).filter(
                  (w) => w.id !== episode.id,
                );
          return (
            <li key={episode.id} className="rounded-lg border border-line bg-surface">
              <details className="group">
                <summary className="flex min-h-14 cursor-pointer list-none items-center justify-between gap-3 px-3 py-2 [&::-webkit-details-marker]:hidden">
                  <span className="flex min-w-0 flex-col gap-1">
                  <span className="flex flex-wrap items-baseline gap-x-2">
                    {episode.episode_number !== null && (
                      <span className="text-xs font-bold text-accent">
                        {episode.season_label ? `${episode.season_label} · ` : ""}#{episode.episode_number}
                      </span>
                    )}
                    <span className="font-bold text-fg">{episode.work_title}</span>
                    {others.length > 0 && (
                      <span className="rounded-full bg-accent/10 px-2 py-0.5 text-xs font-semibold text-accent">
                        Episodio con {others.length + 1} obras
                      </span>
                    )}
                    {episode.air_date && (
                      <span className="text-xs text-muted">
                        {dateFormat.format(new Date(`${episode.air_date.slice(0, 10)}T00:00:00Z`))}
                      </span>
                    )}
                  </span>
                  <span className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-muted">
                    <span>
                      {list.length === 0
                        ? "Sin frases"
                        : `${list.length} ${list.length === 1 ? "frase" : "frases"} (${activeCount} ${activeCount === 1 ? "activa" : "activas"})`}
                    </span>
                    <span>
                      Juan {score(episode.juan_score)} · Diego {score(episode.diego_score)} · Podcast{" "}
                      {score(episode.podcast_score)}
                    </span>
                    <span
                      className={`rounded-full px-2 py-0.5 font-semibold ${
                        linked ? "bg-accent/10 text-accent" : matches.length === 1 ? "bg-highlight/40 text-fg" : "bg-line text-muted"
                      }`}
                    >
                      {linked
                        ? `Vinculada a la carta «${linked.name}»`
                        : matches.length === 1
                          ? `Coincide con la carta «${matches[0].name}»`
                          : matches.length > 1
                            ? `${matches.length} cartas con ese nombre`
                            : "Sin carta con ese nombre"}
                    </span>
                  </span>
                  </span>
                  <svg
                    aria-hidden="true"
                    viewBox="0 0 12 12"
                    className="h-3 w-3 shrink-0 text-muted transition-transform group-open:rotate-180 motion-reduce:transition-none"
                  >
                    <path d="M2 4l4 4 4-4" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
                  </svg>
                </summary>

                <div className="flex flex-col gap-3 border-t border-line px-3 py-3">
                  {others.length > 0 && (
                    <p className="text-sm text-fg">
                      <span className="font-semibold">Otras obras de este episodio:</span>{" "}
                      {others.map((w) => w.title).join(", ")}.
                    </p>
                  )}
                  <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-sm min-[640px]:grid-cols-4">
                    {[
                      ["Temporada", episode.season_label],
                      ["Género", episode.genre],
                      ["Rasgo", episode.trait],
                    ].map(([label, value]) => (
                      <div key={label}>
                        <dt className="text-xs text-muted">{label}</dt>
                        <dd className="text-fg">{value || "—"}</dd>
                      </div>
                    ))}
                  </dl>

                  {(linked || matches.length === 1) && (
                    <div className="flex flex-wrap items-center gap-2 text-sm text-muted">
                      <span>
                        {linked
                          ? "El vínculo es solo informativo."
                          : "Coincide por nombre, pero todavía no está vinculada."}
                      </span>
                      <CardLinkButton episodeId={episode.id} mode={linked ? "unlink" : "link"} />
                    </div>
                  )}

                  {list.length === 0 ? (
                    <p className="text-sm text-muted">Esta obra no tiene frases todavía.</p>
                  ) : (
                    <ul className="flex flex-col divide-y divide-line">
                      {list.map((quote) => (
                        <li key={quote.id} className="flex items-start justify-between gap-3 py-2">
                          <div className="flex min-w-0 flex-col gap-0.5">
                            <span className="flex flex-wrap items-center gap-x-2 gap-y-1">
                              <span className="text-xs font-bold uppercase text-accent">
                                {quote.speaker === "juan" ? "Juan" : "Diego"}
                              </span>
                              {quote.work_unspecified && (
                                <span
                                  title="La frase no decía a qué obra del episodio pertenece: se enlazó a la primera. El reto no la usa para preguntar «¿de qué obra es?»."
                                  className="rounded-full bg-highlight/40 px-2 py-0.5 text-xs font-semibold text-fg"
                                >
                                  Obra sin precisar
                                </span>
                              )}
                            </span>
                            <span
                              className={`whitespace-pre-line break-words text-sm ${quote.active ? "text-fg" : "text-muted line-through"}`}
                            >
                              {quote.quote_text}
                            </span>
                          </div>
                          <QuoteToggle id={quote.id} active={quote.active} label={quote.quote_text.slice(0, 40)} />
                        </li>
                      ))}
                    </ul>
                  )}
                </div>
              </details>
            </li>
          );
        })}
      </ul>

      {pages > 1 && (
        <nav aria-label="Páginas" className="flex items-center justify-between gap-3">
          {page > 1 ? (
            <Link
              href={href(page - 1)}
              className="flex min-h-11 items-center rounded border border-line-strong bg-surface px-4 text-sm font-semibold text-fg hover:border-accent hover:text-accent"
            >
              ← Anterior
            </Link>
          ) : (
            <span />
          )}
          {page < pages && (
            <Link
              href={href(page + 1)}
              className="flex min-h-11 items-center rounded border border-line-strong bg-surface px-4 text-sm font-semibold text-fg hover:border-accent hover:text-accent"
            >
              Siguiente →
            </Link>
          )}
        </nav>
      )}
    </div>
  );
}
