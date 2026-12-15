"use client";

import Image from "next/image";
import { useState } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { pastBandText } from "@/lib/seasons/format";
import type { PastSeason, SeasonWinner } from "@/lib/seasons/types";
import { getSeasonWinners } from "./season-api";
import { WinnersList } from "./season-winners";

function PastRow({ season }: { season: PastSeason }) {
  const [winners, setWinners] = useState<SeasonWinner[] | null>(null);
  const [open, setOpen] = useState(false);
  const [loading, setLoading] = useState(false);

  async function toggle() {
    if (open) {
      setOpen(false);
      return;
    }
    setOpen(true);
    if (winners === null) {
      setLoading(true);
      setWinners((await getSeasonWinners(season.id)).winners);
      setLoading(false);
    }
  }

  return (
    <li className="flex flex-col gap-2 rounded-xl border border-line bg-surface p-3">
      <div className="flex items-center gap-3">
        {season.cover_url && (
          <div className="relative h-12 w-12 shrink-0 overflow-hidden rounded-lg border border-line">
            <Image src={season.cover_url} alt="" fill sizes="48px" className="object-cover" draggable={false} />
          </div>
        )}
        <div className="min-w-0 flex-1">
          <h3 className="break-words text-base font-black uppercase leading-tight text-fg">{season.name}</h3>
          <p className="flex flex-wrap items-center gap-x-2 text-sm text-muted">
            <span className="font-bold text-fg">
              <CoinAmount amount={season.total} />
            </span>
            <span>·</span>
            <span>{pastBandText(season.band)}</span>
          </p>
        </div>
      </div>
      <button
        type="button"
        onClick={() => void toggle()}
        aria-expanded={open}
        className="min-h-11 self-start rounded-lg border border-line-strong bg-surface px-3 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent"
      >
        {open ? "Ocultar ganadores" : "Ver ganadores"}
      </button>
      {open && (loading ? <p className="text-sm text-muted">Cargando…</p> : <WinnersList winners={winners ?? []} empty="Esta temporada no tuvo ganadores anunciados." />)}
    </li>
  );
}

// Las temporadas ya cerradas: el total y la franja finales del jugador, y los ganadores si se anunciaron.
export function PastSeasons({ seasons }: { seasons: PastSeason[] }) {
  if (seasons.length === 0) return null;
  return (
    <section aria-labelledby="temporadas-pasadas" className="flex flex-col gap-3">
      <h2 id="temporadas-pasadas" className="text-lg">
        Temporadas pasadas
      </h2>
      <ul className="flex flex-col gap-2">
        {seasons.map((s) => (
          <PastRow key={s.id} season={s} />
        ))}
      </ul>
    </section>
  );
}
