"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { PackOpening } from "@/components/canjear/pack-opening";
import { CoinAmount, formatCoins } from "@/components/coins/coin-amount";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useWallet } from "@/components/providers/wallet-provider";
import { confirmText, groupItems, shopErrorText } from "@/lib/shop/format";
import type { ShopData, ShopItem, ShopPurchase } from "@/lib/shop/types";
import type { CardTemplate, Genre, TradeDefault, Trait } from "@/lib/supabase/types";
import { buyShopItem, getShop } from "./shop-api";
import { ShopItemCard } from "./shop-item-card";

type State = { name: "loading" } | { name: "error" } | { name: "ready"; data: ShopData };

const ITEM_NAMES: Record<string, string> = { shield: "escudos de racha", forge_token: "fichas de forja extra" };

// La subpestaña Tienda: lo que se vende, agrupado por tipo. La compra la decide y cobra la base en
// una sola transacción; aquí solo se confirma, se pide y se muestra la entrega.
export function ShopChallenge({
  cardTemplate,
  genres,
  traits,
  cardBackUrl,
  tradeDefault,
}: {
  cardTemplate: CardTemplate | null;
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

  const [state, setState] = useState<State>({ name: "loading" });
  const [asking, setAsking] = useState<ShopItem | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [purchase, setPurchase] = useState<ShopPurchase | null>(null);

  const genresById = useMemo(() => new Map(genres.map((g) => [g.id, g])), [genres]);
  const traitsById = useMemo(() => new Map(traits.map((t) => [t.id, t])), [traits]);

  const load = useCallback(async () => {
    const res = await getShop();
    if (res.error !== null) {
      setState((current) => (current.name === "ready" ? current : { name: "error" }));
      return;
    }
    setState({ name: "ready", data: res.data });
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  async function buy(item: ShopItem) {
    setAsking(null);
    setBusyId(item.id);
    setError(null);
    const res = await buyShopItem(item.id);
    setBusyId(null);
    if (res.error !== null) {
      setError(shopErrorText(res.error));
      // Lo que cambió (agotado, límite, saldo) se vuelve a leer.
      void load();
      return;
    }
    setPurchase(res.data);
    void load();
    void walletRefreshRef.current();
  }

  function closePurchase() {
    setPurchase(null);
  }

  // --- Entrega ---
  if (purchase) {
    const d = purchase.delivery;
    if ("cards" in d || "card" in d) {
      const cards = "cards" in d ? d.cards : [d.card];
      const isPack = "cards" in d;
      return (
        <div className="fixed inset-0 z-50 overflow-y-auto bg-marca-noche" role="dialog" aria-modal="true" aria-label="Tu compra">
          <PackOpening
            key={purchase.purchase_id}
            cards={cards}
            cardBackUrl={cardBackUrl}
            cardTemplate={cardTemplate}
            genresById={genresById}
            traitsById={traitsById}
            packImageUrl={isPack ? d.pack_image_url : null}
            skin={isPack ? d.skin : "normal"}
            tradeDefault={isPack ? d.trade_default : tradeDefault}
            message={isPack ? `¡Compraste «${purchase.title}»!` : "¡Tu carta misteriosa!"}
            caption="Compra de la tienda"
            resetLabel="Volver a la tienda"
            onReset={closePurchase}
          />
        </div>
      );
    }
    return (
      <section
        aria-labelledby="tienda-listo"
        className="mx-auto flex max-w-md flex-col items-center gap-4 rounded-2xl border border-line bg-surface p-6 text-center"
      >
        <h2 id="tienda-listo" className="text-2xl">
          ¡Listo!
        </h2>
        <p className="text-sm text-fg">
          Recibiste {d.quantity === 1 ? "1" : d.quantity} {ITEM_NAMES[d.item_key] ?? "objetos"}.
          {d.max !== null ? ` Ahora tienes ${d.inventory} de ${d.max}.` : ` Ahora tienes ${d.inventory}.`}
        </p>
        <p className="flex flex-wrap items-center justify-center gap-2 text-sm text-muted">
          Te quedan
          <span className="inline-flex items-center text-base font-bold text-fg">
            <CoinAmount amount={purchase.balance} />
          </span>
        </p>
        <button
          type="button"
          onClick={closePurchase}
          className="min-h-11 touch-manipulation rounded-xl bg-primary px-6 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90"
        >
          Volver a la tienda
        </button>
      </section>
    );
  }

  if (state.name === "loading") {
    return (
      <div className="flex flex-col gap-4" aria-busy="true">
        <div className="h-10 animate-pulse rounded-xl bg-line motion-reduce:animate-none" />
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
          <div className="h-56 animate-pulse rounded-2xl bg-line motion-reduce:animate-none" />
          <div className="h-56 animate-pulse rounded-2xl bg-line motion-reduce:animate-none" />
        </div>
        <p className="sr-only">Cargando la tienda…</p>
      </div>
    );
  }
  if (state.name === "error") {
    return (
      <div className="flex flex-col items-start gap-3 rounded-xl border border-line bg-surface p-4">
        <p className="text-sm text-fg">No se pudo cargar la tienda. Intenta de nuevo.</p>
        <button
          type="button"
          onClick={() => {
            setState({ name: "loading" });
            void load();
          }}
          className="min-h-11 rounded-xl bg-primary px-4 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90"
        >
          Reintentar
        </button>
      </div>
    );
  }

  const groups = groupItems(state.data.items);

  return (
    <div className="flex flex-col gap-6 pb-2">
      <p className="flex flex-wrap items-center gap-2 text-sm text-muted">
        Tienes
        <span className="inline-flex items-center text-base font-bold text-fg">
          <CoinAmount amount={state.data.balance} />
        </span>
      </p>

      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}

      {groups.length === 0 ? (
        <p className="rounded-xl border border-line bg-surface px-4 py-8 text-center text-sm text-muted">
          La tienda está vacía por ahora. Vuelve pronto.
        </p>
      ) : (
        groups.map((group) => (
          <section key={group.kind} aria-labelledby={`tienda-${group.kind}`} className="flex flex-col gap-3">
            <h2 id={`tienda-${group.kind}`} className="text-lg">
              {group.label}
            </h2>
            <ul className="grid grid-cols-2 gap-3 md:grid-cols-3">
              {group.items.map((item) => (
                <ShopItemCard key={item.id} item={item} busy={busyId !== null} onBuy={() => setAsking(item)} />
              ))}
            </ul>
          </section>
        ))
      )}

      {asking && (
        <ConfirmDialog
          message={confirmText(asking, formatCoins(asking.price))}
          confirmLabel="Comprar"
          cancelLabel="Cancelar"
          onConfirm={() => void buy(asking)}
          onCancel={() => setAsking(null)}
        />
      )}
    </div>
  );
}
