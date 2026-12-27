"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { PATHS } from "@/lib/nav/routes";
import { PackOpening } from "@/components/canjear/pack-opening";
import type { SetFrames } from "@/lib/cards/frame";
import { CoinAmount, formatCoins } from "@/components/coins/coin-amount";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { InfoDialog } from "@/components/ui/info-dialog";
import { useWallet } from "@/components/providers/wallet-provider";
import { FILTER_LABELS, availableFilters, confirmText, filterItems, shopErrorText, type ShopFilter } from "@/lib/shop/format";
import type { ShopData, ShopItem, ShopPurchase } from "@/lib/shop/types";
import type { CardTemplate, Genre, TradeDefault, Trait } from "@/lib/supabase/types";
import { buyShopItem, getShop } from "./shop-api";
import { CodeTile } from "./code-tile";
import { LegendaryTile } from "./legendary-tile";
import { ShopItemCard } from "./shop-item-card";

type State = { name: "loading" } | { name: "error" } | { name: "ready"; data: ShopData };

const ITEM_NAMES: Record<string, string> = { shield: "escudos de racha" };

// La subpestaña Tienda: lo que se vende, agrupado por tipo. La compra la decide y cobra la base en
// una sola transacción; aquí solo se confirma, se pide y se muestra la entrega.
export function ShopChallenge({
  cardTemplate,
  setFrames,
  genres,
  traits,
  cardBackUrl,
  tradeDefault,
}: {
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

  const [state, setState] = useState<State>({ name: "loading" });
  const [asking, setAsking] = useState<ShopItem | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [purchase, setPurchase] = useState<ShopPurchase | null>(null);
  const [filter, setFilter] = useState<ShopFilter>("all");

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

  if (state.name === "loading") {
    return (
      <div className="flex flex-col gap-4" aria-busy="true">
        <div className="h-10 animate-pulse rounded-xl bg-line motion-reduce:animate-none" />
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3 lg:grid-cols-4">
          <div className="h-64 animate-pulse rounded-2xl bg-line motion-reduce:animate-none" />
          <div className="h-64 animate-pulse rounded-2xl bg-line motion-reduce:animate-none" />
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

  const items = state.data.items;
  const filters = availableFilters(items);
  // Si el filtro elegido ya no tiene artículos, se vuelve a «Todo».
  const activeFilter = filter === "all" || filters.includes(filter) ? filter : "all";
  const shown = filterItems(items, activeFilter);
  // La ficha de la legendaria del ciclo va primera, en «Todo» y en «Cartas»; solo lleva a su subpestaña.
  // Después de ella, la ficha «¿Tienes un código?» (solo en «Todo»): lleva a Canjear.
  const showCode = activeFilter === "all";
  const showLegendary = state.data.legendary !== null && (activeFilter === "all" || activeFilter === "random_card");
  const delivery = purchase?.delivery ?? null;
  const cardsDelivery = delivery && ("cards" in delivery || "card" in delivery) ? delivery : null;
  const itemDelivery = delivery && "item_key" in delivery ? delivery : null;
  const cosmeticDelivery = delivery && "cosmetic" in delivery ? delivery.cosmetic : null;

  const chip = (value: ShopFilter, label: string) => (
    <button
      key={value}
      type="button"
      onClick={() => setFilter(value)}
      aria-pressed={activeFilter === value}
      className={`min-h-11 shrink-0 touch-manipulation rounded-full border px-4 text-sm font-semibold transition-colors ${
        activeFilter === value
          ? "border-fg bg-fg text-page"
          : "border-line-strong bg-surface text-fg hover:border-accent hover:text-accent"
      }`}
    >
      {label}
    </button>
  );

  return (
    <div className="flex flex-col gap-5 pb-2">
      {/* Con un mat equipado, una sola caja envuelve el saldo y los filtros (clase mat-header). */}
      <div className="mat-header mat-join-bottom flex flex-col gap-5">
      <p className="flex flex-wrap items-center gap-2 text-sm text-muted">
        Tienes
        <span className="inline-flex items-center text-base font-bold text-fg">
          <CoinAmount amount={state.data.balance} />
        </span>
      </p>

      {(filters.length > 1 || (state.data.legendary !== null && filters.length > 0)) && (
        <div role="group" aria-label="Filtrar la tienda" className="mat-unbleed -mx-4 flex gap-2 overflow-x-auto px-4 pb-1 sm:mx-0 sm:flex-wrap sm:px-0">
          {chip("all", "Todo")}
          {filters.map((f) => chip(f, FILTER_LABELS[f]))}
        </div>
      )}
      </div>

      {items.length === 0 && !showLegendary && !showCode ? (
        <p className="rounded-xl border border-line bg-surface px-4 py-8 text-center text-sm text-muted">
          La tienda está vacía por ahora. Vuelve pronto.
        </p>
      ) : (
        <ul className="grid grid-cols-2 gap-3 md:grid-cols-3 md:gap-4 lg:grid-cols-4">
          {showLegendary && state.data.legendary && <LegendaryTile legendary={state.data.legendary} />}
          {showCode && <CodeTile />}
          {shown.map((item) => (
            <ShopItemCard key={item.id} item={item} busy={busyId !== null} onBuy={() => setAsking(item)} />
          ))}
        </ul>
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

      {error && (
        <InfoDialog title="No se pudo comprar" closeLabel="Entendido" onClose={() => setError(null)}>
          <p style={{ margin: "12px 0 0", fontSize: "14px", color: "var(--fg)" }}>{error}</p>
        </InfoDialog>
      )}

      {itemDelivery && purchase && (
        <InfoDialog title="¡Listo!" closeLabel="Volver a la tienda" onClose={closePurchase}>
          <p style={{ margin: "12px 0 0", fontSize: "14px", color: "var(--fg)" }}>
            Recibiste {itemDelivery.quantity}{" "}
            {itemDelivery.name ? `× ${itemDelivery.name}` : (ITEM_NAMES[itemDelivery.item_key] ?? "objetos")}.
            {itemDelivery.max !== null
              ? ` Ahora tienes ${itemDelivery.inventory} de ${itemDelivery.max}.`
              : ` Ahora tienes ${itemDelivery.inventory}.`}
          </p>
        </InfoDialog>
      )}

      {cosmeticDelivery && purchase && (
        <InfoDialog title="¡Listo!" closeLabel="Volver a la tienda" onClose={closePurchase}>
          {cosmeticDelivery.preview_url && (
            // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics
            <img
              src={cosmeticDelivery.preview_url}
              alt=""
              style={{ margin: "12px auto 0", display: "block", maxHeight: "160px", maxWidth: "100%", objectFit: "contain" }}
              draggable={false}
            />
          )}
          <p style={{ margin: "12px 0 0", fontSize: "14px", color: "var(--fg)" }}>
            Recibiste {cosmeticDelivery.kind === "skin" ? "la skin" : "el dorso"} <strong>{cosmeticDelivery.name}</strong>. Puedes
            elegirlo en{" "}
            <Link href={PATHS.estilos} style={{ color: "var(--accent)", fontWeight: 600, textDecoration: "underline" }}>
              Taller · Estilos
            </Link>
            .
          </p>
        </InfoDialog>
      )}

      {cardsDelivery && purchase && (
        <div className="fixed inset-0 z-50 overflow-y-auto bg-marca-noche" role="dialog" aria-modal="true" aria-label="Tu compra">
          <PackOpening
            key={purchase.purchase_id}
            cards={"cards" in cardsDelivery ? cardsDelivery.cards : [cardsDelivery.card]}
            cardBackUrl={cardBackUrl}
            cardTemplate={cardTemplate}
            setFrames={setFrames}
            genresById={genresById}
            traitsById={traitsById}
            packImageUrl={"cards" in cardsDelivery ? cardsDelivery.pack_image_url : null}
            skin={"cards" in cardsDelivery ? cardsDelivery.skin : "normal"}
            tradeDefault={"cards" in cardsDelivery ? cardsDelivery.trade_default : tradeDefault}
            message={"cards" in cardsDelivery ? `¡Compraste ${purchase.title}!` : "¡Tu carta misteriosa!"}
            caption="Compra de la tienda"
            resetLabel="Volver a la tienda"
            onReset={closePurchase}
          />
        </div>
      )}
    </div>
  );
}
