"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { InfoDialog } from "@/components/ui/info-dialog";
import {
  addDaysTo,
  daysLabel,
  doneCount,
  formatTimeLeft,
  joinDayNames,
  joinLabels,
  missedDays,
  shieldDayLabel,
} from "@/lib/challenges/weekly/format";
import type { WeekState } from "@/lib/challenges/weekly/types";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";
import { getMyWeek, listShieldDays } from "./weekly-api";
import {
  WEEKLY_CHANGED_EVENT,
  announceWeeklyCheck,
  announceWeeklyPending,
} from "./weekly-events";
import { WeekDays } from "./week-days";
import type { SetFrames } from "@/lib/cards/frame";
import { useCardSetFrames } from "@/lib/hooks/use-card-set-frames";
import { WeeklyGoalCard } from "./weekly-goal-card";

type View = { name: "loading" } | { name: "error"; message: string } | { name: "ready"; state: WeekState };

// Cada cuánto se vuelve a pedir la semana mientras «Tu premio está en camino» (la entrega
// falló y la base la reintenta sola cada vez que se pide la semana).
const RETRY_MS = 20 * 1000;

function ShieldIcon() {
  return (
    <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 3l7 3v5.5c0 4.2-2.9 7.7-7 9.5-4.1-1.8-7-5.3-7-9.5V6l7-3z" />
    </svg>
  );
}

// La subpestaña Semanal: la racha, los siete días, los escudos, la carta de la semana como
// meta y cuánto falta. Todo es automático: la entrega la hace la base cuando el jugador completa
// la semana, y los escudos se usan solos sobre los días perdidos al pedir la semana. Aquí solo
// se muestra.
export function WeeklyChallenge({
  cardTemplate,
  setFrames,
  genres,
  traits,
}: {
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genres: Genre[];
  traits: Trait[];
}) {
  const [view, setView] = useState<View>({ name: "loading" });
  const [shieldInfo, setShieldInfo] = useState(false);
  // Los días que un escudo cubrió (de esta semana y de la pasada), para el aviso de los escudos.
  const [shieldDays, setShieldDays] = useState<string[]>([]);
  // Hasta cuándo dura la semana, en milisegundos del navegador: la cuenta regresiva sigue sola.
  const [deadline, setDeadline] = useState<number | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const loadingRef = useRef(false);

  const genresById = useMemo(() => new Map(genres.map((g) => [g.id, g])), [genres]);
  const traitsById = useMemo(() => new Map(traits.map((t) => [t.id, t])), [traits]);

  const load = useCallback(async () => {
    if (loadingRef.current) return;
    loadingRef.current = true;
    const result = await getMyWeek();
    loadingRef.current = false;
    if (result.error !== null) {
      setView((current) =>
        current.name === "ready" ? current : { name: "error", message: "No se pudo cargar la semana. Intenta de nuevo." },
      );
      return;
    }
    setView({ name: "ready", state: result.data });
    setDeadline(Date.now() + result.data.seconds_left * 1000);
    announceWeeklyPending(result.data.pending_reveals.length > 0);
    // Una entrega sin revelar (por ejemplo, la semana se completó con la pantalla cerrada):
    // la animación aparece sola.
    if (result.data.pending_reveals.length > 0) announceWeeklyCheck();
  }, []);

  useEffect(() => {
    void load();
    const onChanged = () => void load();
    window.addEventListener(WEEKLY_CHANGED_EVENT, onChanged);
    return () => window.removeEventListener(WEEKLY_CHANGED_EVENT, onChanged);
  }, [load]);

  // La cuenta regresiva avanza cada medio minuto; al llegar a cero se vuelve a pedir la semana
  // (empezó otra).
  useEffect(() => {
    const id = window.setInterval(() => setNow(Date.now()), 30 * 1000);
    return () => window.clearInterval(id);
  }, []);
  const secondsLeft = deadline === null ? null : Math.max(0, (deadline - now) / 1000);
  useEffect(() => {
    if (secondsLeft !== null && secondsLeft <= 0) void load();
  }, [secondsLeft, load]);

  const state = view.name === "ready" ? view.state : null;
  const goalCardId = state?.card?.card_id;
  const cardSetFor = useCardSetFrames(setFrames, goalCardId ? [goalCardId] : []);
  const deliveryPending = state?.delivery_pending ?? false;
  useEffect(() => {
    if (!deliveryPending) return;
    const id = window.setInterval(() => void load(), RETRY_MS);
    return () => window.clearInterval(id);
  }, [deliveryPending, load]);

  if (view.name === "loading") {
    return (
      <div className="flex flex-col gap-4" aria-busy="true">
        <div className="h-24 animate-pulse rounded-xl bg-line motion-reduce:animate-none" />
        <div className="h-16 animate-pulse rounded-xl bg-line motion-reduce:animate-none" />
        <p className="sr-only">Cargando la semana…</p>
      </div>
    );
  }

  if (view.name === "error") {
    return (
      <div className="flex flex-col items-start gap-3 rounded-xl border border-line bg-surface p-4">
        <p className="text-sm text-fg">{view.message}</p>
        <button
          type="button"
          onClick={() => {
            setView({ name: "loading" });
            void load();
          }}
          className="min-h-11 rounded-xl bg-primary px-4 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90"
        >
          Reintentar
        </button>
      </div>
    );
  }

  const s = view.state;
  const missed = missedDays(s.days);
  const card = s.card;
  const genre = card?.genre_id ? (genresById.get(card.genre_id) ?? null) : null;
  const trait = card?.trait_id ? (traitsById.get(card.trait_id) ?? null) : null;

  return (
    <div className="flex flex-col gap-6 pb-2">
      {/* Racha y escudos */}
      <section aria-labelledby="racha" className="flex flex-col gap-4 rounded-2xl border border-line bg-surface p-4 sm:p-5">
        <div className="flex items-end justify-between gap-3">
          <div className="flex flex-col">
            <h2 id="racha" className="text-sm font-semibold uppercase tracking-wide text-muted">
              Tu racha
            </h2>
            <p className="text-5xl font-black leading-none text-fg tabular-nums">{daysLabel(s.streak)}</p>
            <p className="mt-1 text-xs text-muted">Mejor racha: {daysLabel(s.best_streak)}</p>
          </div>
          {/* Los escudos: tocarlos explica cómo funcionan (y qué día cubrió uno). */}
          <button
            type="button"
            onClick={() => {
              setShieldInfo(true);
              void listShieldDays(addDaysTo(s.week_start, -7)).then(setShieldDays);
            }}
            aria-haspopup="dialog"
            aria-label={`Escudos de racha: ${s.shields} de ${s.shields_max}. Toca para ver cómo funcionan.`}
            className="flex min-h-11 touch-manipulation items-center gap-1.5 rounded-xl border-2 border-line-strong bg-page px-3 py-2 text-accent transition-colors hover:border-accent"
          >
            <ShieldIcon />
            <span className="text-sm font-bold text-fg tabular-nums" aria-hidden="true">
              {s.shields} / {s.shields_max}
            </span>
          </button>
        </div>

        <WeekDays days={s.days} />

        <p className="text-sm text-fg">
          {doneCount(s.days)} de 7 días.{" "}
          {secondsLeft !== null && (
            <span className="text-muted">La semana termina en {formatTimeLeft(secondsLeft)}.</span>
          )}
        </p>

        {s.claimed && (
          <p className="rounded-xl bg-accent-solid px-4 py-3 text-sm font-semibold text-on-primary" role="status">
            ¡Completaste la semana! Ya recibiste la carta.
          </p>
        )}
        {s.delivery_pending && (
          <p className="rounded-xl border border-accent bg-surface px-4 py-3 text-sm font-semibold text-accent" role="status">
            Tu premio está en camino. Aparece aquí en unos segundos.
          </p>
        )}
      </section>

      {/* La carta de la semana */}
      <section aria-labelledby="carta-semana" className="flex flex-col items-center gap-4 rounded-2xl border border-line bg-surface p-4 sm:p-5">
        <h2 id="carta-semana" className="self-start text-lg">
          La carta de la semana
        </h2>
        {card ? (
          <>
            <WeeklyGoalCard card={card} cardTemplate={cardTemplate} cardSet={cardSetFor(card.card_id)} genre={genre} trait={trait} />
            <div className="flex w-full flex-col items-center gap-1 text-center">
              <p className="text-sm text-fg">
                Completa los 7 días y es tuya
                {s.bonus_credits > 0 && (
                  <>
                    , con un bono de{" "}
                    <span className="inline-flex items-center align-middle font-bold">
                      <CoinAmount amount={s.bonus_credits} />
                    </span>
                  </>
                )}
                .
              </p>
              {card.quantity > 0 && (
                <p className="text-xs text-muted">
                  Ya tienes {card.quantity} {card.quantity === 1 ? "copia" : "copias"}: recibirías una más.
                </p>
              )}
            </div>
          </>
        ) : (
          <p className="text-sm text-muted">Esta semana todavía no tiene carta. Vuelve más tarde.</p>
        )}
      </section>

      {shieldInfo && (
        <InfoDialog title="Escudos de racha" onClose={() => setShieldInfo(false)}>
          <p style={{ margin: 0 }}>
            Un escudo cubre un día perdido y mantiene tu racha. Se usa solo: si pierdes un día y tienes uno, no
            tienes que hacer nada.
          </p>
          <p style={{ margin: "12px 0 0", fontWeight: 700 }}>
            Tienes {s.shields} de {s.shields_max} {s.shields_max === 1 ? "escudo" : "escudos"}.
          </p>
          {shieldDays.length > 0 && (
            <p style={{ margin: "12px 0 0" }}>
              {shieldDays.length === 1
                ? `Un escudo cubrió el ${shieldDayLabel(shieldDays[0], s.week_start)}.`
                : `Los escudos cubrieron estos días: ${joinLabels(shieldDays.map((d) => shieldDayLabel(d, s.week_start)))}.`}
            </p>
          )}
          {missed.length > 0 && (
            <p style={{ margin: "12px 0 0" }}>
              {missed.length === 1 ? "Día perdido" : "Días perdidos"}: {joinDayNames(missed)}
              {s.shields === 0 ? ". No te quedan escudos para cubrirlos." : "."}
            </p>
          )}
        </InfoDialog>
      )}
    </div>
  );
}
