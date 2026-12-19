"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Image from "next/image";
import { PackOpening } from "@/components/canjear/pack-opening";
import { CardShield } from "@/components/cards/card-shield";
import type { SetFrames } from "@/lib/cards/frame";
import { useCardSetFrames } from "@/lib/hooks/use-card-set-frames";
import { CoinAmount } from "@/components/coins/coin-amount";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useWallet } from "@/components/providers/wallet-provider";
import {
  FAIL_NOTE,
  addCopy,
  cardsLabel,
  forgeButton,
  forgeErrorText,
  freeCopies,
  pruneSelection,
  removeCopy,
  selectionToInputs,
  selectionTotal,
  type Selection,
} from "@/lib/forge/format";
import type { ForgeCard, ForgePreview, ForgeResult } from "@/lib/forge/types";
import type { CardTemplate, Genre, TradeDefault, Trait } from "@/lib/supabase/types";
import { forgeCards, getForgePreview, getMyForgeCards } from "./forge-api";
import { ForgeCardTile } from "./forge-card-tile";
import { ForgeMeter, VariantPossible } from "./forge-meter";

type CardsState = { name: "loading" } | { name: "error"; message: string } | { name: "ready"; cards: ForgeCard[] };

const DEFAULT_MIN = 3;
const DEFAULT_MAX = 6;

// La subpestaña Forja: las copias que sobran, la bandeja con lo puesto, un medidor cualitativo y el
// botón de forjar. Todo se decide en la base: aquí solo se elige y se muestra el resultado.
export function ForgeChallenge({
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

  const [cardsState, setCardsState] = useState<CardsState>({ name: "loading" });
  const [selection, setSelection] = useState<Selection>(new Map());
  const [preview, setPreview] = useState<ForgePreview | null>(null);
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<ForgeResult | null>(null);
  const previewRequest = useRef(0);

  const genresById = useMemo(() => new Map(genres.map((g) => [g.id, g])), [genres]);
  const traitsById = useMemo(() => new Map(traits.map((t) => [t.id, t])), [traits]);

  const loadCards = useCallback(async () => {
    const res = await getMyForgeCards();
    if (res.error !== null) {
      setCardsState((current) =>
        current.name === "ready" ? current : { name: "error", message: "No se pudieron cargar tus cartas. Intenta de nuevo." },
      );
      return;
    }
    setCardsState({ name: "ready", cards: res.data });
    // Si cambió lo que sobra, la selección se ajusta a lo que hay.
    setSelection((current) => pruneSelection(current, res.data));
  }, []);

  useEffect(() => {
    void loadCards();
  }, [loadCards]);

  // Pide el medidor. Si llegan dos respuestas, solo vale la de la última pregunta.
  const refreshPreview = useCallback(async (inputs: { card_id: string; quantity: number }[]) => {
    const request = ++previewRequest.current;
    const res = await getForgePreview(inputs);
    if (request !== previewRequest.current) return;
    if (res.error === null) {
      setPreview(res.data);
      setError(null);
    } else {
      setError(forgeErrorText(res.error));
    }
  }, []);

  // El medidor se pide (con una pequeña espera) cada vez que cambia lo puesto.
  const inputsKey = JSON.stringify(selectionToInputs(selection));
  useEffect(() => {
    const inputs = JSON.parse(inputsKey) as { card_id: string; quantity: number }[];
    const id = window.setTimeout(() => void refreshPreview(inputs), 200);
    return () => window.clearTimeout(id);
  }, [inputsKey, refreshPreview]);

  const cards = useMemo(() => (cardsState.name === "ready" ? cardsState.cards : []), [cardsState]);
  const min = preview?.min ?? DEFAULT_MIN;
  const max = preview?.max ?? DEFAULT_MAX;
  const total = selectionTotal(selection);
  const button = forgeButton(preview, total, min, max);
  const cardsById = useMemo(() => new Map(cards.map((c) => [c.card_id, c])), [cards]);
  const cardSetFor = useCardSetFrames(setFrames, cards.map((c) => c.card_id));
  const placed = Array.from(selection.entries())
    .map(([cardId, qty]) => ({ card: cardsById.get(cardId), qty }))
    .filter((x): x is { card: ForgeCard; qty: number } => Boolean(x.card));

  async function forge() {
    setAsking(false);
    setBusy(true);
    setError(null);
    const res = await forgeCards(selectionToInputs(selection));
    setBusy(false);
    if (res.error !== null) {
      setError(forgeErrorText(res.error));
      void loadCards();
      void refreshPreview(selectionToInputs(selection));
      return;
    }
    setResult(res.data);
    setSelection(new Map());
    // Las cartas pueden haber cambiado y, si falló, hay monedas de consuelo nuevas.
    void loadCards();
    void walletRefreshRef.current();
  }

  function closeResult() {
    setResult(null);
    // Se vuelve a pedir el medidor: la forja gratis de hoy ya se usó.
    void refreshPreview([]);
  }

  // --- Resultado ---
  if (result && result.outcome !== "fail" && result.card) {
    return (
      <div
        className="fixed inset-0 z-50 overflow-y-auto bg-marca-noche"
        role="dialog"
        aria-modal="true"
        aria-label="Resultado de la forja"
      >
        <PackOpening
          cards={[result.card]}
          cardBackUrl={cardBackUrl}
          cardTemplate={cardTemplate}
          setFrames={setFrames}
          genresById={genresById}
          traitsById={traitsById}
          packImageUrl={null}
          tradeDefault={tradeDefault}
          message={result.outcome === "variant" ? "¡La forja dio una variante!" : "¡La forja funcionó!"}
          caption="Resultado de la forja"
          resetLabel="Volver a la forja"
          onReset={closeResult}
        />
      </div>
    );
  }
  if (result) {
    return (
      <section
        aria-labelledby="forja-fallo"
        className="mx-auto flex max-w-md flex-col items-center gap-4 rounded-2xl border border-line bg-surface p-6 text-center"
      >
        <h2 id="forja-fallo" className="text-2xl">
          La forja falló
        </h2>
        <p className="text-sm text-fg">Perdiste las cartas que pusiste.</p>
        {result.coins_returned > 0 ? (
          <p className="flex flex-wrap items-center justify-center gap-2 text-sm text-fg">
            De consuelo recibes
            <span className="inline-flex items-center text-base font-bold">
              <CoinAmount amount={result.coins_returned} showSign />
            </span>
          </p>
        ) : (
          <p className="text-sm text-muted">Esta vez no hubo consuelo.</p>
        )}
        <button
          type="button"
          onClick={closeResult}
          className="min-h-11 touch-manipulation rounded-xl bg-primary px-6 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90"
        >
          Seguir forjando
        </button>
      </section>
    );
  }

  if (cardsState.name === "loading") {
    return (
      <div className="flex flex-col gap-4" aria-busy="true">
        <div className="h-28 animate-pulse rounded-xl bg-line motion-reduce:animate-none" />
        <div className="h-40 animate-pulse rounded-xl bg-line motion-reduce:animate-none" />
        <p className="sr-only">Cargando tus cartas…</p>
      </div>
    );
  }
  if (cardsState.name === "error") {
    return (
      <div className="flex flex-col items-start gap-3 rounded-xl border border-line bg-surface p-4">
        <p className="text-sm text-fg">{cardsState.message}</p>
        <button
          type="button"
          onClick={() => {
            setCardsState({ name: "loading" });
            void loadCards();
          }}
          className="min-h-11 rounded-xl bg-primary px-4 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90"
        >
          Reintentar
        </button>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-6 pb-2">
      {/* Con un mat equipado, la descripción se une a la caja del título (clases mat-header y mat-join-bottom). */}
      <p className="mat-header mat-join-bottom text-sm text-muted">
        Pon entre {min} y {max} copias repetidas y la forja las transforma. Siempre conservas al menos una copia de
        cada carta; las legendarias, las de un mazo y las que tienes en un intercambio pendiente no se pueden forjar.
      </p>

      {/* Lo puesto, el medidor y el botón */}
      <section aria-labelledby="forja-bandeja" className="flex flex-col gap-4 rounded-2xl border border-line bg-surface p-4 sm:p-5">
        <div className="flex items-baseline justify-between gap-2">
          <h2 id="forja-bandeja" className="text-lg">
            En la forja
          </h2>
          <p className={`text-sm font-semibold ${total >= min && total <= max ? "text-fg" : "text-muted"}`}>
            {cardsLabel(total)} de {min} a {max}
          </p>
        </div>

        {placed.length === 0 ? (
          <p className="rounded-xl border border-dashed border-line-strong px-3 py-6 text-center text-sm text-muted">
            Toca una carta de abajo para ponerla aquí.
          </p>
        ) : (
          <ul className="flex flex-col gap-2">
            {placed.map(({ card, qty }) => (
              <li key={card.card_id} className="flex items-center gap-3 rounded-xl border border-line px-2 py-1.5">
                <div className="relative h-12 w-9 shrink-0 overflow-hidden rounded border border-line bg-gray-200">
                  {card.image_front_url && (
                    <>
                      <Image src={card.image_front_url} alt="" fill sizes="40px" className="card-no-save object-cover" draggable={false} onContextMenu={(event) => event.preventDefault()} />
                      <CardShield />
                    </>
                  )}
                </div>
                <span className="min-w-0 flex-1 truncate text-sm font-semibold text-fg">
                  {card.name}
                  <span className="ml-1.5 font-normal text-muted">x{qty}</span>
                </span>
                <button
                  type="button"
                  onClick={() => setSelection((current) => removeCopy(current, card.card_id))}
                  aria-label={`Quitar una copia de ${card.name}`}
                  className="flex h-11 w-11 shrink-0 touch-manipulation items-center justify-center rounded-xl border-2 border-line-strong bg-surface text-lg font-bold text-fg transition-colors hover:border-accent hover:text-accent"
                >
                  −
                </button>
              </li>
            ))}
          </ul>
        )}
        {placed.length > 0 && (
          <button
            type="button"
            onClick={() => setSelection(new Map())}
            className="self-start text-sm font-semibold text-muted underline-offset-2 hover:text-fg hover:underline"
          >
            Quitar todo
          </button>
        )}

        <div className="flex flex-col gap-3 border-t border-line pt-4">
          <ForgeMeter title="Posibilidades de rara" level={preview?.rare_level ?? "bajas"} />
          <ForgeMeter title="Posibilidades de épica" level={preview?.epic_level ?? "bajas"} />
          {preview?.has_variant && total > 0 && <VariantPossible />}
          <p className="text-sm text-fg">{FAIL_NOTE}</p>
        </div>

        {error && (
          <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
            {error}
          </p>
        )}

        {button.kind === "blocked" ? (
          <p role="status" className="rounded-xl border border-accent px-4 py-3 text-sm font-semibold text-accent">
            {button.label}
          </p>
        ) : (
          <div className="flex flex-col gap-1.5">
            <button
              type="button"
              onClick={() => setAsking(true)}
              disabled={button.disabled || busy}
              className="min-h-12 touch-manipulation rounded-xl bg-primary px-6 text-base font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
            >
              {busy ? "Forjando…" : button.label}
            </button>
            {button.hint && <p className="text-xs text-muted">{button.hint}</p>}
          </div>
        )}
      </section>

      {/* Las cartas que se pueden forjar */}
      <section aria-labelledby="forja-cartas" className="flex flex-col gap-3">
        <h2 id="forja-cartas" className="text-lg">
          Tus cartas para forjar
        </h2>
        {cards.length === 0 ? (
          <p className="rounded-xl border border-line bg-surface px-4 py-6 text-center text-sm text-muted">
            No tienes copias de sobra para forjar. Solo se pueden forjar copias repetidas: siempre conservas una de cada
            carta.
          </p>
        ) : (
          <div className="grid grid-cols-3 gap-x-3 gap-y-4 sm:grid-cols-4 md:grid-cols-5">
            {cards.map((card) => (
              <ForgeCardTile
                key={card.card_id}
                card={card}
                free={freeCopies(selection, card)}
                placed={selection.get(card.card_id) ?? 0}
                full={total >= max}
                cardTemplate={cardTemplate}
                cardSet={cardSetFor(card.card_id)}
                genre={card.genre_id ? (genresById.get(card.genre_id) ?? null) : null}
                trait={card.trait_id ? (traitsById.get(card.trait_id) ?? null) : null}
                onAdd={() => setSelection((current) => addCopy(current, card, max))}
              />
            ))}
          </div>
        )}
      </section>

      {asking && (
        <ConfirmDialog
          message={`Vas a forjar ${cardsLabel(total)}. ${FAIL_NOTE} ¿Seguimos?`}
          confirmLabel="Forjar"
          cancelLabel="Cancelar"
          onConfirm={() => void forge()}
          onCancel={() => setAsking(false)}
        />
      )}
    </div>
  );
}
