"use client";

import { useMemo, useState } from "react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { SaveContactButton } from "@/components/trades/save-contact-button";
import { BlockUserButton } from "@/components/trades/block-user-button";
import { NewTradeButton } from "@/components/trades/new-trade-button";
import { TradeAcceptAnimation } from "@/components/trades/trade-accept-animation";
import { tradePartyLabel } from "@/lib/utils/profile-label";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { EmptyState } from "@/components/ui/empty-state";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { CardShield } from "@/components/cards/card-shield";
import { VariantMark } from "@/components/cards/variant-mark";
import { SecretMark } from "@/components/cards/secret-mark";
import { FeaturedMedalMark } from "@/components/medals/featured-medal";
import type { CardTemplate, TradeStatus } from "@/lib/supabase/types";
import type { TradeItemWithCard, TradeWithDetails } from "./page";

type Tab = "recibidas" | "enviadas" | "historial";

const STATUS_STYLE: Record<TradeStatus, string> = {
  pendiente: "border-highlight bg-highlight/20 text-fg",
  aceptado: "border-green-400 bg-green-100 text-green-700",
  rechazado: "border-danger/40 bg-danger/10 text-danger",
  cancelado: "border-neutral-line bg-neutral-bg text-neutral-fg",
  expirado: "border-neutral-line bg-neutral-bg text-neutral-fg",
};

const STATUS_LABEL: Record<TradeStatus, string> = {
  pendiente: "Pendiente",
  aceptado: "Aceptado",
  rechazado: "Rechazado",
  cancelado: "Cancelado",
  expirado: "Vencido",
};

function formatDate(iso: string | null) {
  if (!iso) return "";
  return new Date(iso).toLocaleDateString("es-CO", { day: "numeric", month: "short" });
}

export function TradeInbox({
  trades: initialTrades,
  cardTemplate,
}: {
  trades: TradeWithDetails[];
  cardTemplate: CardTemplate | null;
}) {
  const router = useRouter();
  const [trades, setTrades] = useState(initialTrades);
  const [tab, setTab] = useState<Tab>("recibidas");
  const [pendingAction, setPendingAction] = useState<string | null>(null);
  const [errorByTrade, setErrorByTrade] = useState<Record<string, string>>({});
  const [animatingTrade, setAnimatingTrade] = useState<TradeWithDetails | null>(null);
  const [clearingHistory, setClearingHistory] = useState(false);
  const [showClearConfirm, setShowClearConfirm] = useState(false);

  const pendingReceived = useMemo(
    () => trades.filter((t) => t.myRole === "receiver" && t.status === "pendiente"),
    [trades],
  );
  const pendingSent = useMemo(
    () => trades.filter((t) => t.myRole === "sender" && t.status === "pendiente"),
    [trades],
  );
  const history = useMemo(() => trades.filter((t) => t.status !== "pendiente"), [trades]);

  const shown = tab === "recibidas" ? pendingReceived : tab === "enviadas" ? pendingSent : history;

  const setTradeStatus = (tradeId: string, status: TradeStatus) => {
    setTrades((prev) =>
      prev.map((t) => (t.id === tradeId ? { ...t, status, resolved_at: new Date().toISOString() } : t)),
    );
  };

  const handleAccept = async (trade: TradeWithDetails) => {
    setPendingAction(trade.id);
    setErrorByTrade((prev) => ({ ...prev, [trade.id]: "" }));
    const supabase = createClient();
    const { error } = await supabase.rpc("accept_trade", { p_trade_id: trade.id });
    setPendingAction(null);

    if (error) {
      setErrorByTrade((prev) => ({ ...prev, [trade.id]: error.message }));
      return;
    }

    setTradeStatus(trade.id, "aceptado");
    setAnimatingTrade(trade);
  };

  const handleReject = async (tradeId: string) => {
    setPendingAction(tradeId);
    const supabase = createClient();
    const { error } = await supabase.rpc("reject_trade", { p_trade_id: tradeId });
    setPendingAction(null);
    if (error) {
      setErrorByTrade((prev) => ({ ...prev, [tradeId]: error.message }));
      return;
    }
    setTradeStatus(tradeId, "rechazado");
  };

  const handleCancel = async (tradeId: string) => {
    setPendingAction(tradeId);
    const supabase = createClient();
    const { error } = await supabase.rpc("cancel_trade", { p_trade_id: tradeId });
    setPendingAction(null);
    if (error) {
      setErrorByTrade((prev) => ({ ...prev, [tradeId]: error.message }));
      return;
    }
    setTradeStatus(tradeId, "cancelado");
  };

  const handleClearHistory = async () => {
    setShowClearConfirm(false);
    setClearingHistory(true);
    const supabase = createClient();
    const { error } = await supabase.rpc("clear_trade_history");
    setClearingHistory(false);
    if (!error) {
      setTrades((prev) => prev.filter((t) => t.status === "pendiente"));
    }
  };

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      {/* Con un mat equipado, una sola caja envuelve el título, el + y las pestañas, y en el historial también «Borrar historial» (clase mat-header). */}
      <div className="mat-header flex flex-col gap-6">
      <div className="flex items-center justify-between gap-3">
        <h1 className="text-3xl sm:text-4xl">Intercambios</h1>
        <NewTradeButton />
      </div>

      <div className="flex gap-2 overflow-x-auto">
        <TabButton active={tab === "recibidas"} onClick={() => setTab("recibidas")}>
          Recibidas {pendingReceived.length > 0 && `(${pendingReceived.length})`}
        </TabButton>
        <TabButton active={tab === "enviadas"} onClick={() => setTab("enviadas")}>
          Enviadas {pendingSent.length > 0 && `(${pendingSent.length})`}
        </TabButton>
        <TabButton active={tab === "historial"} onClick={() => setTab("historial")}>
          Historial
        </TabButton>
      </div>

      {tab === "historial" && history.length > 0 && (
        <button
          type="button"
          onClick={() => setShowClearConfirm(true)}
          disabled={clearingHistory}
          className="touch-manipulation self-start text-xs font-semibold text-fg/50 underline decoration-dotted hover:text-primary disabled:opacity-50"
        >
          {clearingHistory ? "Borrando…" : "Borrar historial"}
        </button>
      )}
      </div>

      {shown.length === 0 && (
        <EmptyState
          icon="🤝"
          message={
            tab === "recibidas"
              ? "No tienes ofertas pendientes por recibir."
              : tab === "enviadas"
                ? "No tienes ofertas pendientes por enviar."
                : "Todavía no hay intercambios resueltos."
          }
        />
      )}

      <ul className="flex flex-col gap-4">
        {shown.map((trade) => (
          <li key={trade.id} className="rounded-xl border border-line bg-surface p-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex min-w-0 max-w-full items-center gap-2">
                <div className="flex min-w-0 items-center gap-1.5">
                  <p className="truncate font-semibold text-fg">{tradePartyLabel(trade.otherParty, trade.otherPartyDeleted)}</p>
                  <FeaturedMedalMark medal={trade.otherParty?.featured_medal} />
                </div>
                <span
                  className={`shrink-0 rounded-full border px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide ${STATUS_STYLE[trade.status]}`}
                >
                  {STATUS_LABEL[trade.status]}
                </span>
              </div>
              {trade.otherParty && (
                <div className="flex items-center gap-2">
                  <SaveContactButton profile={trade.otherParty} alreadySaved={trade.otherPartyIsContact} />
                  <BlockUserButton
                    profile={trade.otherParty}
                    onBlocked={() => router.refresh()}
                  />
                </div>
              )}
            </div>

            {trade.message && (
              <p className="mt-2 rounded-lg bg-page px-3 py-2 text-sm italic text-fg/80">
                &quot;{trade.message}&quot;
              </p>
            )}

            <div className="mt-3 grid grid-cols-2 gap-4">
              <ItemsColumn
                title={trade.myRole === "sender" ? "Tú ofreces" : `${tradePartyLabel(trade.otherParty, trade.otherPartyDeleted)} ofrece`}
                items={trade.senderItems}
                cardTemplate={cardTemplate}
              />
              <ItemsColumn
                title={trade.myRole === "sender" ? `Le pides a ${tradePartyLabel(trade.otherParty, trade.otherPartyDeleted)}` : "Te piden"}
                items={trade.receiverItems}
                cardTemplate={cardTemplate}
              />
            </div>

            <div className="mt-3 flex items-center justify-between gap-2">
              <p className="text-xs text-muted">
                {trade.status === "pendiente"
                  ? `Vence el ${formatDate(trade.expires_at)}`
                  : `Resuelto el ${formatDate(trade.resolved_at)}`}
              </p>

              {trade.status === "pendiente" && (
                <div className="flex gap-2">
                  {trade.myRole === "receiver" ? (
                    <>
                      <button
                        type="button"
                        onClick={() => handleReject(trade.id)}
                        disabled={pendingAction === trade.id}
                        className="touch-manipulation rounded-full border border-danger/40 px-3 py-2 text-xs font-bold text-danger disabled:opacity-50"
                      >
                        Rechazar
                      </button>
                      <button
                        type="button"
                        onClick={() => handleAccept(trade)}
                        disabled={pendingAction === trade.id}
                        className="touch-manipulation rounded-full bg-primary px-3 py-2 text-xs font-bold text-on-primary-soft disabled:opacity-50"
                      >
                        Aceptar
                      </button>
                    </>
                  ) : (
                    <button
                      type="button"
                      onClick={() => handleCancel(trade.id)}
                      disabled={pendingAction === trade.id}
                      className="touch-manipulation rounded-full border border-line-strong px-3 py-2 text-xs font-semibold text-muted disabled:opacity-50"
                    >
                      Cancelar oferta
                    </button>
                  )}
                </div>
              )}
            </div>

            {errorByTrade[trade.id] && (
              <p className="mt-2 text-xs font-semibold text-danger">{errorByTrade[trade.id]}</p>
            )}
          </li>
        ))}
      </ul>

      {animatingTrade && (
        <TradeAcceptAnimation
          offered={animatingTrade.senderItems.map(crossingCardFromItem)}
          requested={animatingTrade.receiverItems.map(crossingCardFromItem)}
          cardTemplate={cardTemplate}
          onComplete={() => {
            setAnimatingTrade(null);
            router.refresh();
          }}
        />
      )}

      {showClearConfirm && (
        <ConfirmDialog
          message="Esto borra tu historial de intercambios resueltos (no afecta las ofertas pendientes ni lo que ve la otra parte). ¿Confirmas?"
          confirmLabel="Borrar historial"
          destructive
          onConfirm={handleClearHistory}
          onCancel={() => setShowClearConfirm(false)}
        />
      )}
    </div>
  );
}

function TabButton({
  active,
  onClick,
  children,
}: {
  active: boolean;
  onClick: () => void;
  children: React.ReactNode;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`touch-manipulation whitespace-nowrap rounded-full px-4 py-2 text-sm font-semibold transition-colors ${
        active ? "bg-accent-solid text-on-primary" : "bg-fg/5 text-muted"
      }`}
    >
      {children}
    </button>
  );
}

function crossingCardFromItem(item: TradeItemWithCard) {
  return {
    id: item.id,
    name: item.card?.name ?? "Carta",
    image_front_url: item.card?.image_front_url ?? null,
    power: item.card?.power ?? null,
    score: item.card?.score ?? null,
    use_card_name_as_display: item.card?.use_card_name_as_display ?? true,
    display_line_1: item.card?.display_line_1 ?? null,
    display_line_2: item.card?.display_line_2 ?? null,
    display_line_3: item.card?.display_line_3 ?? null,
    apply_art_template: item.card?.apply_art_template ?? true,
    name_shadow_intensity: item.card?.name_shadow_intensity ?? 50,
    name_font_size: item.card?.name_font_size ?? 10,
    name_line_height: item.card?.name_line_height ?? 110,
    cardSet: item.card?.cardSet ?? null,
    genre: item.card?.genre ?? null,
    trait: item.card?.trait ?? null,
  };
}

function ItemsColumn({
  title,
  items,
  cardTemplate,
}: {
  title: string;
  items: TradeItemWithCard[];
  cardTemplate: CardTemplate | null;
}) {
  return (
    <div className="min-w-0">
      <p className="mb-1.5 truncate text-xs font-bold uppercase tracking-wide text-fg/50">
        {title}
      </p>
      {items.length === 0 ? (
        <p className="text-xs text-muted">Nada</p>
      ) : (
        <ul className="flex flex-col gap-1.5">
          {items.map((item) => (
            <li key={item.id} className="flex items-center gap-1.5">
              <div className="relative h-9 w-7 shrink-0 overflow-hidden rounded border border-line bg-placeholder">
                {item.card?.image_front_url && (
                  <>
                    <Image
                      src={item.card.image_front_url}
                      alt=""
                      fill
                      sizes="30px"
                      className="card-no-save object-cover"
                      draggable={false}
                      onContextMenu={(event) => event.preventDefault()}
                    />
                    <CardShield />
                    <CardArtOverlay
                      variant="coleccion"
                      template={cardTemplate}
                      cardSet={item.card.cardSet}
                      applyArtTemplate={item.card.apply_art_template}
                      name={item.card.name}
                      useCardNameAsDisplay={item.card.use_card_name_as_display}
                      displayLine1={item.card.display_line_1}
                      displayLine2={item.card.display_line_2}
                      displayLine3={item.card.display_line_3}
                      nameShadowIntensity={item.card.name_shadow_intensity}
                      nameFontSize={item.card.name_font_size}
                      nameLineHeight={item.card.name_line_height}
                      power={item.card.power}
                      score={item.card.score}
                      genre={item.card.genre}
                      trait={item.card.trait}
                    />
                  </>
                )}
              </div>
              <span className="flex min-w-0 items-center gap-1 text-xs text-fg">
                <span className="truncate">
                  {item.card?.name ?? "Carta"}
                  {item.quantity > 1 && ` x${item.quantity}`}
                </span>
                {item.card?.isVariant && <VariantMark />}
                {item.card?.isSecret && !item.card?.isVariant && <SecretMark />}
              </span>            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
