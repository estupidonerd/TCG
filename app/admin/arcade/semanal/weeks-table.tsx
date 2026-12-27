"use client";

import { useMemo, useState, useTransition } from "react";
import { chosenByLabel } from "@/lib/challenges/weekly/admin";
import { formatDay } from "@/lib/challenges/daily/share";
import { RARITY_LABELS } from "@/lib/supabase/types";
import type { AdminWeek } from "@/lib/challenges/weekly/types";
import type { Rarity } from "@/lib/supabase/types";
import { setWeeklyCard } from "./actions";

export type PickableCard = { id: string; name: string; slug: string; rarity: Rarity };

const buttonClass =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";

// Una fila por semana (por su jueves): la carta, quién la eligió, las entregas y los controles.
// Una semana que ya tiene entregas queda cerrada: su carta no se cambia.
function WeekRow({ week, cards }: { week: AdminWeek; cards: PickableCard[] }) {
  const [query, setQuery] = useState("");
  const [picked, setPicked] = useState<PickableCard | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const matches = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (q.length < 2) return [];
    return cards.filter((c) => c.name.toLowerCase().includes(q) || c.slug.includes(q)).slice(0, 6);
  }, [cards, query]);

  const run = (cardId: string | null) => {
    if (pending) return;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await setWeeklyCard(week.week_start, cardId);
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setNotice(cardId === null ? "Elegida al azar." : "Carta fijada.");
        setPicked(null);
        setQuery("");
      } catch {
        setError("No se pudo completar. Intenta de nuevo.");
      }
    });
  };

  const locked = week.claims > 0;

  return (
    <li className="flex flex-col gap-3 rounded-lg border border-line bg-surface p-4">
      <div className="flex flex-col gap-1">
        <p className="text-sm font-bold text-fg">Semana del jueves {formatDay(week.week_start)}</p>
        <p className="flex flex-wrap items-center gap-2 text-xs text-muted">
          {week.is_current && (
            <span className="rounded-full bg-accent px-2 py-0.5 text-xs font-bold text-on-primary">En curso</span>
          )}
          <span>
            {week.claims} {week.claims === 1 ? "entrega" : "entregas"}
          </span>
        </p>
      </div>

      <div className="flex flex-col gap-0.5">
        <p className="text-base font-semibold text-fg">
          {week.card ? week.card.name : week.no_card_possible ? "—" : "Todavía sin carta guardada"}
          {week.card && (
            <span className="ml-2 text-xs font-normal text-muted">{RARITY_LABELS[week.card.rarity]}</span>
          )}
        </p>
        <p className={`text-sm ${week.no_card_possible ? "font-semibold text-danger" : "text-muted"}`}>
          {chosenByLabel(week.chosen_by, week.no_card_possible)}
          {week.no_card_possible && ": no hay ninguna carta común o rara visible"}
        </p>
      </div>

      {locked ? (
        <p className="text-sm text-muted">Esta semana ya tiene entregas: su carta no se puede cambiar.</p>
      ) : (
        <div className="flex flex-col gap-3">
          <div className="flex flex-col gap-2">
            <label className="flex flex-col gap-1">
              <span className="text-xs font-semibold uppercase tracking-wide text-muted">Buscar una carta</span>
              <input
                type="search"
                value={query}
                onChange={(e) => {
                  setQuery(e.target.value);
                  setPicked(null);
                }}
                placeholder="Escribe al menos 2 letras del nombre…"
                disabled={pending}
                className="w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none"
              />
            </label>
            {matches.length > 0 && (
              <ul className="flex flex-col gap-1">
                {matches.map((card) => (
                  <li key={card.id}>
                    <button
                      type="button"
                      onClick={() => setPicked(card)}
                      aria-pressed={picked?.id === card.id}
                      className={`flex min-h-11 w-full items-center justify-between gap-2 rounded border px-3 py-2 text-left text-sm ${
                        picked?.id === card.id
                          ? "border-accent bg-accent/10 font-bold text-fg"
                          : "border-line bg-surface text-fg hover:border-accent"
                      }`}
                    >
                      <span>{card.name}</span>
                      <span className="text-xs text-muted">{RARITY_LABELS[card.rarity]}</span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
            {query.trim().length >= 2 && matches.length === 0 && (
              <p className="text-sm text-muted">Ninguna carta coincide (las variantes y las ocultas no aparecen).</p>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" disabled={pending || !picked} onClick={() => picked && run(picked.id)} className={primaryButton}>
              {pending ? "Guardando…" : picked ? `Fijar «${picked.name}»` : "Fijar carta"}
            </button>
            <button type="button" disabled={pending} onClick={() => run(null)} className={buttonClass}>
              Elegir al azar
            </button>
          </div>
        </div>
      )}

      {notice && (
        <p role="status" className="text-sm text-fg">
          {notice}
        </p>
      )}
      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}
    </li>
  );
}

export function WeeksTable({ weeks, cards }: { weeks: AdminWeek[]; cards: PickableCard[] }) {
  return (
    <ul className="flex flex-col gap-3">
      {weeks.map((week) => (
        <WeekRow key={week.week_start} week={week} cards={cards} />
      ))}
    </ul>
  );
}
