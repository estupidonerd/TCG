"use client";

import Image from "next/image";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { countdownText } from "@/lib/shop/legendary";
import {
  CARDS_PRIZE_TEXT,
  OPEN_SEASON_TEXT,
  PACE_DISCLAIMER_NOTE,
  awaitingAnnouncement,
  seasonPending,
} from "@/lib/seasons/format";
import type { PastSeason, SeasonProgress, SeasonWinner } from "@/lib/seasons/types";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";
import { PastSeasons } from "./past-seasons";
import type { SetFrames } from "@/lib/cards/frame";
import { SeasonAnnouncement } from "./season-announcement";
import { getSeasonProgress, getSeasonWinners, markSeasonEndSeen, markSeasonPrizeSeen } from "./season-api";
import { SeasonEndWindow } from "./season-end-window";
import { announceSeasonPending } from "./season-events";
import { SeasonPrizeCard } from "./season-prize-card";
import { BandBlock, PaceBar, TotalNumber } from "./season-progress";

// La subpestaña Temporada: la espera de los ganadores, el anuncio, los datos de la temporada en curso (total, ritmo,
// franja y premio) y las temporadas pasadas. Todo lo decide la base; aquí solo se muestra. Nunca llega nada de otros
// jugadores, salvo los ganadores ya anunciados.
export function SeasonChallenge({
  initial,
  past,
  cardTemplate,
  setFrames,
  genres,
  traits,
}: {
  initial: SeasonProgress;
  past: PastSeason[];
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genres: Genre[];
  traits: Trait[];
}) {
  const [data, setData] = useState<SeasonProgress>(initial);
  const genresById = useMemo(() => new Map(genres.map((g) => [g.id, g])), [genres]);
  const traitsById = useMemo(() => new Map(traits.map((t) => [t.id, t])), [traits]);

  const reload = useCallback(async () => {
    const res = await getSeasonProgress();
    if (res.error === null) {
      setData(res.data);
      announceSeasonPending(seasonPending(res.data));
    }
  }, []);

  // La cuenta regresiva: la base dice cuántos segundos faltan (con la hora del juego) y aquí se cuenta hacia atrás.
  const season = data.season;
  const [left, setLeft] = useState<number | null>(season?.seconds_left ?? null);
  const deadline = useRef<number | null>(null);
  useEffect(() => {
    deadline.current = season?.seconds_left != null ? Date.now() + season.seconds_left * 1000 : null;
    setLeft(season?.seconds_left ?? null);
  }, [season]);
  useEffect(() => {
    if (deadline.current === null) return;
    const id = window.setInterval(() => {
      if (deadline.current === null) return;
      const remaining = Math.max(0, Math.round((deadline.current - Date.now()) / 1000));
      setLeft(remaining);
      if (remaining === 0) {
        deadline.current = Date.now() + 5000;
        void reload();
      }
    }, 1000);
    return () => window.clearInterval(id);
  }, [season, reload]);

  // El premio: al revelarlo se avisa a la base y el punto rojo se apaga (salvo que quede otra cosa sin ver).
  const afterPrizeSeen = useCallback(async () => {
    const res = await getSeasonProgress();
    announceSeasonPending(res.error === null ? seasonPending(res.data) : false);
  }, []);
  const onPrizeSeen = useCallback(async () => {
    if (!data.season) return;
    await markSeasonPrizeSeen(data.season.id);
    setData((current) =>
      current.prize && current.prize.configured ? { ...current, prize: { ...current.prize, seen: true } } : current,
    );
    await afterPrizeSeen();
  }, [data.season, afterPrizeSeen]);
  // El de la temporada recién anunciada, dentro del bloque de ganadores.
  const onAnnouncedPrizeSeen = useCallback(async () => {
    if (!data.previous) return;
    await markSeasonPrizeSeen(data.previous.id);
    setData((current) => {
      const previous = current.previous;
      const announcement = previous?.announcement;
      if (!previous || !announcement?.prize) return current;
      return { ...current, previous: { ...previous, announcement: { ...announcement, prize: { ...announcement.prize, seen: true } } } };
    });
    await afterPrizeSeen();
  }, [data.previous, afterPrizeSeen]);

  // La ventana de fin de temporada: se abre sola, una vez, si le toca.
  const previous = data.previous;
  const [windowOpen, setWindowOpen] = useState(false);
  const [windowWinners, setWindowWinners] = useState<SeasonWinner[]>([]);
  const askedWindow = useRef<string | null>(null);
  useEffect(() => {
    if (!previous?.end_window || askedWindow.current === previous.id) return;
    askedWindow.current = previous.id;
    void (async () => {
      const { winners } = await getSeasonWinners(previous.id);
      // Los ganadores de la función (sirven aunque haya pasado la semana del anuncio); si no hay, los del anuncio.
      setWindowWinners(winners.length > 0 ? winners : (previous.announcement?.winners ?? []));
      setWindowOpen(true);
    })();
  }, [previous]);

  async function closeWindow() {
    setWindowOpen(false);
    if (previous) await markSeasonEndSeen(previous.id);
    await reload();
  }

  const waiting = awaitingAnnouncement(data);
  const me = data.me;

  return (
    <div className="mat-header mat-join-bottom mat-keep-gap flex flex-col gap-6 pb-2">
      {waiting && (
        <p role="status" className="rounded-2xl border-2 border-accent bg-surface px-4 py-4 text-center text-base font-semibold text-fg">
          La temporada <strong>{waiting.name}</strong> terminó. Pronto anunciamos los ganadores.
        </p>
      )}

      {previous?.announcement && (
        <SeasonAnnouncement
          previous={previous}
          cardTemplate={cardTemplate}
          setFrames={setFrames}
          genresById={genresById}
          traitsById={traitsById}
          onPrizeSeen={onAnnouncedPrizeSeen}
        />
      )}

      {season && me ? (
        <>
          <header className="flex flex-col items-center gap-3 text-center">
            {season.cover_url && (
              <div className="relative h-24 w-full max-w-md overflow-hidden rounded-2xl border border-line">
                <Image src={season.cover_url} alt="" fill sizes="(max-width: 640px) 90vw, 448px" className="object-cover" draggable={false} />
              </div>
            )}
            <h2 className="break-words text-3xl font-black uppercase leading-tight text-fg sm:text-4xl">{season.name}</h2>
            {season.ends_at === null ? (
              <p className="rounded-full border border-line-strong bg-surface px-4 py-1 text-sm font-bold uppercase tracking-wide text-fg">
                {OPEN_SEASON_TEXT}
              </p>
            ) : (
              <p className="text-sm text-fg">
                La temporada termina en <strong>{countdownText(left ?? 0)}</strong>.
              </p>
            )}
          </header>

          <TotalNumber total={me.total} />
          {/* Un solo recuadro blanco: la barra, la franja y los premios, sin separarlos. */}
          <div className="flex flex-col gap-5 rounded-2xl border border-line bg-surface p-4 sm:p-5">
            <PaceBar me={me} mode={season.mode} />
            <BandBlock me={me} />
            {season.cards_prize && <p className="text-center text-sm text-fg">{CARDS_PRIZE_TEXT}</p>}
            {data.prize && <SeasonPrizeCard prize={data.prize} onSeen={onPrizeSeen} />}
          </div>
          <p className="text-center text-xs text-muted">{PACE_DISCLAIMER_NOTE}</p>
        </>
      ) : (
        !previous?.announcement && (
          <p className="rounded-xl border border-line bg-surface px-4 py-8 text-center text-sm text-muted">
            Todavía no hay una temporada en curso. Vuelve pronto.
          </p>
        )
      )}

      <PastSeasons seasons={past} />

      {windowOpen && previous && (
        <SeasonEndWindow
          previous={previous}
          next={data.next}
          winners={windowWinners}
          onClose={() => void closeWindow()}
        />
      )}
    </div>
  );
}
