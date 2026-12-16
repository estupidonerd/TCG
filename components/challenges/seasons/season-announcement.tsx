"use client";

import type { SetFrames } from "@/lib/cards/frame";
import { useCardSetFrames } from "@/lib/hooks/use-card-set-frames";
import { LegendaryCard } from "@/components/challenges/legendary/legendary-card";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";
import type { PreviousSeason } from "@/lib/seasons/types";
import { WinnersList } from "./season-winners";

// El anuncio de la temporada que acaba de cerrarse (durante season_announcement_days días), encima de los datos
// de la temporada siguiente: el texto del equipo y los ganadores. Si el jugador es uno de ellos, la tarjeta lleva
// borde dorado y se ve la carta que recibió, si la hubo.
export function SeasonAnnouncement({
  previous,
  cardTemplate,
  setFrames,
  genresById,
  traitsById,
}: {
  previous: PreviousSeason;
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genresById: Map<string, Genre>;
  traitsById: Map<string, Trait>;
}) {
  const a = previous.announcement;
  const prizeCardId = a?.my_prize_card?.card_id;
  const cardSetFor = useCardSetFrames(setFrames, prizeCardId ? [prizeCardId] : []);
  if (!a) return null;
  const card = a.my_prize_card;
  return (
    <section
      aria-label={`Ganadores de ${previous.name}`}
      className={`flex flex-col gap-4 rounded-2xl border-2 bg-surface p-4 sm:p-5 ${a.is_winner ? "border-highlight" : "border-line"}`}
    >
      <div className="flex flex-col gap-1">
        <p className="text-xs font-bold uppercase tracking-widest text-muted">Se anunciaron los ganadores</p>
        <h2 className="text-2xl font-black uppercase text-fg">{previous.name}</h2>
        {a.text && <p className="whitespace-pre-line text-sm text-fg">{a.text}</p>}
      </div>
      {a.is_winner && (
        <p role="status" className="rounded-xl bg-highlight px-4 py-2 text-center text-base font-black uppercase text-fg">
          ¡Estás entre los ganadores!
        </p>
      )}
      {a.is_winner && card && (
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
      <WinnersList winners={a.winners} mine={a.is_winner} />
    </section>
  );
}
