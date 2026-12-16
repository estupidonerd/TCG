"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { PackOpening } from "@/components/canjear/pack-opening";
import { indexSetFrames, type SetFrames } from "@/lib/cards/frame";
import { CoinAmount } from "@/components/coins/coin-amount";
import { useUser } from "@/components/providers/user-provider";
import { useWallet } from "@/components/providers/wallet-provider";
import { createClient } from "@/lib/supabase/client";
import { weekRangeLabel } from "@/lib/challenges/weekly/format";
import type { PendingReveal } from "@/lib/challenges/weekly/types";
import type { CardTemplate, Genre, GameSettings, Trait, TradeDefault } from "@/lib/supabase/types";
import { countPendingReveals, getMyWeek, markWeeklyRevealSeen } from "./weekly-api";
import {
  WEEKLY_CHECK_EVENT,
  announceWeeklyChanged,
  announceWeeklyPending,
} from "./weekly-events";

type Extras = {
  cardBackUrl: string | null;
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genresById: Map<string, Genre>;
  traitsById: Map<string, Trait>;
  tradeDefault: TradeDefault;
};

// La animación de revelar la entrega de la semana (una carta de siempre más el bono de
// monedas). Vive en el diseño de Arcade: aparece en cualquier pestaña de Arcade cuando hay una
// entrega sin ver: la que acaba de ganar el jugador, o la de una semana que completó con la
// pantalla cerrada. Al cerrarla se marca como vista y no se repite.
export function WeeklyRevealGate() {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const wallet = useWallet();
  const walletRefreshRef = useRef(wallet.refresh);
  useEffect(() => {
    walletRefreshRef.current = wallet.refresh;
  });

  const [reveals, setReveals] = useState<PendingReveal[]>([]);
  const [extras, setExtras] = useState<Extras | null>(null);
  const [closing, setClosing] = useState(false);
  const checkingRef = useRef(false);

  const loadExtras = useCallback(async (uid: string): Promise<Extras> => {
    const supabase = createClient();
    const [genres, traits, sets, settings, profile] = await Promise.all([
      supabase.from("genres").select("*"),
      supabase.from("traits").select("*"),
      supabase.from("card_sets").select("*"),
      supabase.from("game_settings").select("card_template, card_back_screen_url").eq("id", true).single(),
      supabase.from("profiles").select("trade_default").eq("id", uid).single(),
    ]);
    const s = settings.data as Pick<GameSettings, "card_template" | "card_back_screen_url"> | null;
    return {
      cardBackUrl: s?.card_back_screen_url ?? null,
      cardTemplate: (s?.card_template as CardTemplate | null) ?? null,
      setFrames: indexSetFrames(sets.data),
      genresById: new Map(((genres.data ?? []) as Genre[]).map((g) => [g.id, g])),
      traitsById: new Map(((traits.data ?? []) as Trait[]).map((t) => [t.id, t])),
      tradeDefault: ((profile.data?.trade_default as TradeDefault | undefined) ?? "publicas") as TradeDefault,
    };
  }, []);

  const check = useCallback(async () => {
    if (!userId || checkingRef.current) return;
    checkingRef.current = true;
    try {
      // Lectura barata primero; la semana completa (con la carta) solo si hay algo que ver.
      const pending = await countPendingReveals();
      announceWeeklyPending(pending > 0);
      if (pending === 0) {
        setReveals([]);
        return;
      }
      const week = await getMyWeek();
      if (week.error !== null) return;
      const list = week.data.pending_reveals;
      if (list.length === 0) return;
      const loaded = await loadExtras(userId);
      setExtras(loaded);
      setReveals(list);
    } finally {
      checkingRef.current = false;
    }
  }, [userId, loadExtras]);

  useEffect(() => {
    void check();
    const onCheck = () => void check();
    window.addEventListener(WEEKLY_CHECK_EVENT, onCheck);
    return () => window.removeEventListener(WEEKLY_CHECK_EVENT, onCheck);
  }, [check]);

  const current = reveals[0] ?? null;

  const finish = useCallback(async () => {
    if (!current || closing) return;
    setClosing(true);
    await markWeeklyRevealSeen(current.week_start);
    setClosing(false);
    const rest = reveals.slice(1);
    setReveals(rest);
    if (rest.length === 0) announceWeeklyPending(false);
    // Las monedas del bono ya están en el saldo: se actualiza el del encabezado.
    void walletRefreshRef.current();
    announceWeeklyChanged();
  }, [current, closing, reveals]);

  if (!current || !extras) return null;

  return (
    <div className="fixed inset-0 z-50 overflow-y-auto bg-marca-noche" role="dialog" aria-modal="true" aria-label={`Carta de la semana del ${weekRangeLabel(current.week_start)}`}>
      <PackOpening
        // key: cada entrega arranca la animación desde el sobre cerrado.
        key={current.week_start}
        cards={[current.card]}
        cardBackUrl={extras.cardBackUrl}
        cardTemplate={extras.cardTemplate}
        setFrames={extras.setFrames}
        genresById={extras.genresById}
        traitsById={extras.traitsById}
        packImageUrl={null}
        tradeDefault={extras.tradeDefault}
        message="¡Completaste la semana!"
        caption={`Carta de la semana del ${weekRangeLabel(current.week_start)}${
          reveals.length > 1 ? ` (${reveals.length} por ver)` : ""
        }`}
        extra={
          current.credits_granted > 0 ? (
            <p className="flex items-center justify-center gap-2 text-marca-claro">
              <span className="text-xs font-bold uppercase tracking-widest text-marca-claro/70">Bono de la semana</span>
              <span className="text-base font-bold">
                <CoinAmount amount={current.credits_granted} showSign />
              </span>
            </p>
          ) : null
        }
        resetLabel="Continuar"
        onReset={() => void finish()}
      />
    </div>
  );
}
