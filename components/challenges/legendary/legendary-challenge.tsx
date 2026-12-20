"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { PackOpening } from "@/components/canjear/pack-opening";
import { ExtrasReceived } from "@/components/cosmetics/extras-received";
import type { SetFrames } from "@/lib/cards/frame";
import { useCardSetFrames } from "@/lib/hooks/use-card-set-frames";
import { CoinAmount, formatCoins } from "@/components/coins/coin-amount";
import { useWallet } from "@/components/providers/wallet-provider";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { InfoDialog } from "@/components/ui/info-dialog";
import { confirmText, shopErrorText } from "@/lib/shop/format";
import {
  NO_LEGENDARY_TEXT,
  OWNED_TEXT,
  ownedCopiesNote,
  SAVE_NOTE,
  countdownText,
  legendaryButton,
  legendaryErrorText,
  progressPercent,
} from "@/lib/shop/legendary";
import type { LegendaryState, ShopPurchase } from "@/lib/shop/types";
import type { CardTemplate, Genre, TradeDefault, Trait } from "@/lib/supabase/types";
import { buyLegendary, getMyLegendary } from "./legendary-api";
import { LegendaryCard } from "./legendary-card";

// La subpestaña Ciclo: la carta del ciclo, lo que lleva el jugador frente al precio, la cuenta
// regresiva y el botón de comprar. Todo lo decide la base (el ciclo, el estado, el cobro); aquí solo
// se muestra y se confirma.
export function LegendaryChallenge({
  initial,
  cardTemplate,
  setFrames,
  genres,
  traits,
  cardBackUrl,
  tradeDefault,
}: {
  initial: LegendaryState;
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genres: Genre[];
  traits: Trait[];
  cardBackUrl: string | null;
  tradeDefault: TradeDefault;
}) {
  const wallet = useWallet();
  const walletRefreshRef = useRef(wallet.refresh);
  useEffect(() => {
    walletRefreshRef.current = wallet.refresh;
  });

  const [data, setData] = useState<LegendaryState>(initial);
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [purchase, setPurchase] = useState<ShopPurchase | null>(null);

  const genresById = useMemo(() => new Map(genres.map((g) => [g.id, g])), [genres]);
  const traitsById = useMemo(() => new Map(traits.map((t) => [t.id, t])), [traits]);

  const reload = useCallback(async () => {
    const res = await getMyLegendary();
    if (res.error === null) setData(res.data);
  }, []);

  // La cuenta regresiva: la base dice cuántos segundos faltan (con la hora del juego) y aquí solo
  // se cuenta hacia atrás desde ese momento. Al llegar a 0 se vuelve a pedir: empieza el ciclo siguiente.
  const [left, setLeft] = useState(initial.seconds_left);
  const deadline = useRef(Date.now() + initial.seconds_left * 1000);
  useEffect(() => {
    deadline.current = Date.now() + data.seconds_left * 1000;
    setLeft(data.seconds_left);
  }, [data]);
  useEffect(() => {
    const id = window.setInterval(() => {
      const remaining = Math.max(0, Math.round((deadline.current - Date.now()) / 1000));
      setLeft(remaining);
      if (remaining === 0) {
        deadline.current = Date.now() + 5000;
        void reload();
      }
    }, 1000);
    return () => window.clearInterval(id);
  }, [reload]);

  async function buy() {
    setAsking(false);
    if (!data.item_id) return;
    setBusy(true);
    setError(null);
    const res = await buyLegendary(data.item_id);
    setBusy(false);
    if (res.error !== null) {
      setError(legendaryErrorText(res.error) ?? shopErrorText(res.error));
      void reload();
      return;
    }
    setPurchase(res.data);
    void reload();
    void walletRefreshRef.current();
  }

  const card = data.card;
  const cardSetFor = useCardSetFrames(setFrames, card ? [card.card_id] : []);
  const button = legendaryButton(data.status);
  const price = data.price ?? 0;
  const percent = progressPercent(data.balance, price);
  const hasCard = data.status !== "sin_legendaria" && card !== null;

  return (
    <div className="mat-header mat-join-bottom mat-keep-gap flex flex-col items-center gap-6 pb-2">
      {!hasCard ? (
        <section
          aria-labelledby="legendaria-vacia"
          className="flex w-full max-w-md flex-col items-center gap-3 rounded-2xl border border-line bg-surface p-6 text-center"
        >
          <h2 id="legendaria-vacia" className="text-xl">
            Ciclo {data.cycle_number}
          </h2>
          <p className="text-sm text-fg">{NO_LEGENDARY_TEXT}</p>
          <p className="flex flex-wrap items-center justify-center gap-2 text-sm text-muted">
            Tienes
            <span className="inline-flex items-center text-base font-bold text-fg">
              <CoinAmount amount={data.balance} />
            </span>
          </p>
          <p className="text-xs text-muted">El ciclo termina en {countdownText(left)} (miércoles, 23:59 hora de Colombia).</p>
        </section>
      ) : (
        <>
          <LegendaryCard
            card={card}
            cardTemplate={cardTemplate}
            cardSet={cardSetFor(card.card_id)}
            genre={card.genre_id ? (genresById.get(card.genre_id) ?? null) : null}
            trait={card.trait_id ? (traitsById.get(card.trait_id) ?? null) : null}
          />
          <div className="flex w-full max-w-md flex-col gap-4">
            <div className="text-center">
              <p className="text-xs font-bold uppercase tracking-widest text-muted">Legendaria del ciclo {data.cycle_number}</p>
              <h2 className="text-2xl font-black uppercase text-fg">{card.name}</h2>
            </div>

            {data.status !== "ya_la_compraste" && (
              <div className="flex flex-col gap-2 rounded-2xl border border-line bg-surface p-4">
                <p className="flex flex-wrap items-baseline justify-between gap-x-2 text-sm text-fg">
                  <span className="inline-flex items-center gap-1.5">
                    Llevas
                    <span className="text-base font-bold">
                      <CoinAmount amount={data.balance} />
                    </span>
                  </span>
                  <span className="inline-flex items-center gap-1.5">
                    de
                    <span className="text-base font-bold">
                      <CoinAmount amount={price} />
                    </span>
                  </span>
                </p>
                <div
                  role="progressbar"
                  aria-label="Lo que llevas frente al precio"
                  aria-valuemin={0}
                  aria-valuemax={100}
                  aria-valuenow={percent}
                  aria-valuetext={`${formatCoins(data.balance)} de ${formatCoins(price)} monedas`}
                  className="h-3 w-full overflow-hidden rounded-full bg-line"
                >
                  <div className="h-full rounded-full bg-highlight transition-[width] motion-reduce:transition-none" style={{ width: `${percent}%` }} />
                </div>
                {data.status === "saldo_insuficiente" ? (
                  <p className="flex flex-wrap items-center gap-1.5 text-sm text-muted">
                    Te faltan
                    <span className="inline-flex items-center font-bold text-fg">
                      <CoinAmount amount={data.missing ?? 0} />
                    </span>
                  </p>
                ) : (
                  <p className="text-sm text-muted">Ya te alcanza.</p>
                )}
              </div>
            )}

            {data.status !== "ya_la_compraste" && ownedCopiesNote(card.quantity) && (
              <p role="note" className="rounded-xl border border-line bg-surface px-4 py-2 text-center text-sm text-fg">
                {ownedCopiesNote(card.quantity)}
              </p>
            )}

            {data.status === "ya_la_compraste" ? (
              <p role="status" className="rounded-xl border border-accent px-4 py-3 text-center text-base font-bold text-accent">
                {OWNED_TEXT}
              </p>
            ) : (
              <button
                type="button"
                onClick={() => setAsking(true)}
                disabled={button.disabled || busy}
                className="min-h-12 touch-manipulation rounded-xl bg-primary px-6 text-base font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
              >
                {busy ? "Comprando…" : button.label}
              </button>
            )}

            <p className="text-center text-sm text-fg">
              El ciclo termina en <strong>{countdownText(left)}</strong> (miércoles, 23:59 hora de Colombia).
            </p>
            {data.status !== "ya_la_compraste" && <p className="text-center text-xs text-muted">{SAVE_NOTE}</p>}
          </div>
        </>
      )}

      {asking && card && (
        <ConfirmDialog
          message={confirmText({ title: card.name }, formatCoins(price))}
          confirmLabel="Comprar"
          cancelLabel="Cancelar"
          onConfirm={() => void buy()}
          onCancel={() => setAsking(false)}
        />
      )}

      {error && (
        <InfoDialog title="No se pudo comprar" closeLabel="Entendido" onClose={() => setError(null)}>
          <p style={{ margin: "12px 0 0", fontSize: "14px", color: "var(--fg)" }}>{error}</p>
        </InfoDialog>
      )}

      {purchase && "card" in purchase.delivery && (
        <div className="fixed inset-0 z-50 overflow-y-auto bg-marca-noche" role="dialog" aria-modal="true" aria-label="Tu legendaria">
          <PackOpening
            key={purchase.purchase_id}
            cards={[purchase.delivery.card]}
            cardBackUrl={cardBackUrl}
            cardTemplate={cardTemplate}
            setFrames={setFrames}
            genresById={genresById}
            traitsById={traitsById}
            packImageUrl={purchase.delivery.pack_image_url ?? null}
            skin={purchase.delivery.skin ?? "normal"}
            tradeDefault={tradeDefault}
            message="¡Ya es tuya!"
            caption={`Legendaria del ciclo ${data.cycle_number}`}
            resetLabel="Volver a la legendaria"
            onReset={() => setPurchase(null)}
            extra={<ExtrasReceived extras={purchase.delivery.extras ?? []} />}
          />
        </div>
      )}
    </div>
  );
}
