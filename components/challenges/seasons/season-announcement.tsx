"use client";

import type { SetFrames } from "@/lib/cards/frame";
import { useCardSetFrames } from "@/lib/hooks/use-card-set-frames";
import { LegendaryCard } from "@/components/challenges/legendary/legendary-card";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";
import { winnerHeadline } from "@/lib/seasons/format";
import type { PreviousSeason } from "@/lib/seasons/types";
import { SeasonPrizeCard } from "./season-prize-card";
import { WinnersList } from "./season-winners";

// El anuncio de la temporada que acaba de cerrarse (durante season_announcement_days días), encima de los datos
// de la temporada siguiente: el texto del equipo y los ganadores. Si el jugador es uno de ellos, la tarjeta lleva
// borde dorado, un titular según lo que ganó (el premio o cartas) y se ve la carta que recibió, si la hubo. Si la
// temporada tenía un premio visible, se revela aquí igual que mientras estaba en curso.
export function SeasonAnnouncement({
  previous,
  cardTemplate,
  setFrames,
  genresById,
  traitsById,
  onPrizeSeen,
}: {
  previous: PreviousSeason;
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genresById: Map<string, Genre>;
  traitsById: Map<string, Trait>;
  onPrizeSeen: () => Promise<void> | void;
}) {
  const a = previous.announcement;
  const prizeCardId = a?.my_prize_card?.card_id;
  const cardSetFor = useCardSetFrames(setFrames, prizeCardId ? [prizeCardId] : []);
  if (!a) return null;
  const card = a.my_prize_card;
  const headline = winnerHeadline(previous.my_awards);
  const mine = headline !== null;
  return (
    <section
      aria-label={`Ganadores de ${previous.name}`}
      className={`flex flex-col gap-4 rounded-2xl border-2 bg-surface p-4 sm:p-5 ${mine ? "border-highlight" : "border-line"}`}
    >
      <div className="flex flex-col gap-1">
        <p className="text-xs font-bold uppercase tracking-widest text-muted">Se anunciaron los ganadores</p>
        <h2 className="text-2xl font-black uppercase text-fg">{previous.name}</h2>
        {a.text && <p className="whitespace-pre-line text-sm text-fg">{a.text}</p>}
      </div>
      {headline && (
        <p role="status" className="rounded-xl bg-highlight px-4 py-2 text-center text-base font-black uppercase text-marca-noche">
          {headline}
        </p>
      )}
      {mine && card && (
        <div className="flex flex-col items-center gap-2">
          <p className="text-sm font-semibold text-fg">Esta es la carta que recibiste</p>
          <div className="w-full max-w-[12rem]">
            <LegendaryCard
              card={card}
              cardTemplate={cardTemplate}
              cardSet={cardSetFor(card.card_id)}
              genre={card.genre_id ? (genresById.get(card.genre_id) ?? null) : null}
              trait={card.trait_id ? (traitsById.get(card.trait_id) ?? null) : null}
            />
          </div>
        </div>
      )}
      {a.prize && (
        <div className="flex flex-col gap-2">
          <p className="text-center text-sm font-semibold text-fg">El premio de la temporada</p>
          {/* Aquí lo ve cualquiera, haya ganado o no: no dice «tu premio». */}
          <SeasonPrizeCard prize={a.prize} onSeen={onPrizeSeen} hiddenLabel="Toca para revelar el premio" />
        </div>
      )}
      <WinnersList winners={a.winners} mine={mine} />
    </section>
  );
}
