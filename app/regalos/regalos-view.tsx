"use client";

import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { useGiftStatus } from "@/components/providers/gift-status-provider";
import { PackOpening } from "@/components/canjear/pack-opening";
import { PackSkinLayer, usePackShine } from "@/components/canjear/pack-skin";
import { usePackImage } from "@/components/canjear/use-pack-image";
import type { SetFrames } from "@/lib/cards/frame";
import { EmptyState } from "@/components/ui/empty-state";
import { formatColombiaDateTime } from "@/lib/utils/colombia-time";
import { RARITY_LABELS } from "@/lib/supabase/types";
import type {
  CardTemplate,
  Genre,
  GiftPending,
  GiftReveal,
  MyGifts,
  OpenGiftResult,
  RedeemedCard,
  Trait,
} from "@/lib/supabase/types";

// open_gift devuelve 'reveals'; si por alguna razón no viniera (la base con
// una versión anterior de la función), se arma una sola revelación con los
// campos de siempre, que están en el nivel superior.
function revealsOf(data: OpenGiftResult): GiftReveal[] {
  if (Array.isArray(data.reveals) && data.reveals.length > 0) return data.reveals;
  const legacy = data as unknown as {
    pack_type_name: string;
    pack_image_url: string | null;
    skin: GiftReveal["skin"];
    trade_default: GiftReveal["trade_default"];
    cards: RedeemedCard[];
  };
  return [{ kind: "fixed", ...legacy }];
}

export function RegalosView({
  gifts,
  loadError,
  cardBackUrl,
  cardTemplate,
  setFrames,
  genres,
  traits,
}: {
  gifts: MyGifts;
  loadError: string | null;
  cardBackUrl: string | null;
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genres: Genre[];
  traits: Trait[];
}) {
  const router = useRouter();
  const { refresh } = useGiftStatus();
  const genresById = useMemo(() => new Map(genres.map((g) => [g.id, g])), [genres]);
  const traitsById = useMemo(() => new Map(traits.map((t) => [t.id, t])), [traits]);
  const [openingId, setOpeningId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(loadError);
  const [result, setResult] = useState<OpenGiftResult | null>(null);
  // Qué revelación se está viendo, cuando el regalo trae varios sobres.
  const [step, setStep] = useState(0);

  const handleOpen = async (gift: GiftPending) => {
    if (openingId) return; // evita abrir dos veces con un doble toque
    setError(null);
    setOpeningId(gift.id);
    const supabase = createClient();
    const { data, error: rpcError } = await supabase.rpc("open_gift", { p_gift_id: gift.id });
    setOpeningId(null);

    if (rpcError) {
      setError(rpcError.message);
      // Si ya estaba abierto o anulado, la lista está desactualizada.
      router.refresh();
      refresh();
      return;
    }
    setStep(0);
    setResult(data as OpenGiftResult);
  };

  if (result) {
    // Las revelaciones se reproducen una tras otra con la animación de siempre.
    const reveals = revealsOf(result);
    const current = reveals[Math.min(step, reveals.length - 1)];
    const isLast = step >= reveals.length - 1;
    return (
      <PackOpening
        // key: cada revelación arranca la animación desde el sobre cerrado.
        key={step}
        cards={current.cards}
        cardBackUrl={cardBackUrl}
        cardTemplate={cardTemplate}
        setFrames={setFrames}
        genresById={genresById}
        traitsById={traitsById}
        packImageUrl={current.pack_image_url}
        skin={current.skin}
        tradeDefault={current.trade_default}
        message={step === 0 ? result.message : null}
        caption={reveals.length > 1 ? `Sobre ${step + 1} de ${reveals.length}` : null}
        showCollectionLink={isLast}
        resetLabel={isLast ? "Volver a mis regalos" : "Siguiente sobre"}
        onReset={() => {
          if (!isLast) {
            setStep(step + 1);
            return;
          }
          setResult(null);
          setStep(0);
          router.refresh();
          refresh();
        }}
      />
    );
  }

  const noGifts = gifts.pending.length === 0 && gifts.opened.length === 0;

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-6 px-4 py-8 sm:px-6">
      <h1 className="text-3xl sm:text-4xl">Regalos</h1>

      {error && (
        <p
          role="alert"
          className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger"
        >
          {error}
        </p>
      )}

      {noGifts && !loadError && <EmptyState icon="🎁" message="Aún no tienes regalos." />}

      {gifts.pending.length > 0 && (
        <section className="flex flex-col gap-3" aria-labelledby="regalos-pendientes">
          <h2 id="regalos-pendientes" className="text-xl">
            Sin abrir ({gifts.pending.length})
          </h2>
          <ul className="grid grid-cols-2 gap-4 sm:grid-cols-3">
            {gifts.pending.map((gift) => (
              <li key={gift.id} className="flex flex-col gap-2">
                <SealedGiftButton
                  gift={gift}
                  opening={openingId === gift.id}
                  disabled={openingId !== null}
                  onOpen={() => handleOpen(gift)}
                />
                {gift.message && (
                  <p className="text-sm font-light italic text-fg/80">“{gift.message}”</p>
                )}
                <p className="text-xs text-fg/50">{formatColombiaDateTime(gift.created_at)}</p>
              </li>
            ))}
          </ul>
        </section>
      )}

      {gifts.opened.length > 0 && (
        <section className="flex flex-col gap-3" aria-labelledby="regalos-abiertos">
          <h2 id="regalos-abiertos" className="text-xl">
            Regalos abiertos
          </h2>
          <ul className="flex flex-col gap-3">
            {gifts.opened.map((gift) => (
              <li key={gift.id} className="flex flex-col gap-2 rounded-lg border border-line bg-surface p-4">
                <p className="text-xs text-fg/50">{formatColombiaDateTime(gift.opened_at)}</p>
                {gift.message && (
                  <p className="text-sm font-light italic text-fg/80">“{gift.message}”</p>
                )}
                <ul className="flex flex-col gap-1 text-sm">
                  {(gift.packs ?? []).map((pack) => (
                    <li key={pack.pack_type_id} className="flex items-center justify-between gap-2">
                      <span className="font-semibold text-fg">
                        {pack.name}
                        {pack.quantity > 1 && (
                          <span className="font-normal text-muted"> ×{pack.quantity}</span>
                        )}
                      </span>
                      <span className="shrink-0 text-xs text-muted">
                        {pack.quantity === 1 ? "Sobre" : "Sobres"}
                      </span>
                    </li>
                  ))}
                  {gift.cards.map((card) => (
                    <li key={card.card_id} className="flex items-center justify-between gap-2">
                      <span className="font-semibold text-fg">
                        {card.name}
                        {card.quantity > 1 && (
                          <span className="font-normal text-muted"> ×{card.quantity}</span>
                        )}
                      </span>
                      <span className="shrink-0 text-xs text-muted">
                        {RARITY_LABELS[card.rarity]}
                      </span>
                    </li>
                  ))}
                </ul>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}

// Sobre cerrado de un regalo pendiente, con la piel de su tipo de sobre (la
// misma capa que usa el sobre de la animación de apertura).
function SealedGiftButton({
  gift,
  opening,
  disabled,
  onOpen,
}: {
  gift: GiftPending;
  opening: boolean;
  disabled: boolean;
  onOpen: () => void;
}) {
  const shine = usePackShine(gift.skin);
  // Sin imagen propia (cartas sueltas) usa la base de los ajustes, igual que la animación.
  const face = usePackImage(gift.pack_image_url);
  return (
    <button
      type="button"
      onClick={onOpen}
      onPointerEnter={shine.trigger}
      onFocus={shine.trigger}
      disabled={disabled}
      aria-label={`Abrir regalo${gift.message ? `: ${gift.message}` : ""}`}
      className={`relative flex aspect-[3/4] w-full touch-manipulation select-none flex-col items-center justify-end overflow-hidden rounded-2xl text-white shadow-md transition-transform active:scale-95 disabled:opacity-60 ${
        face.url ? "" : "bg-gradient-to-br from-marca-violeta to-marca-rojo"
      }`}
    >
      {face.url ? (
        // eslint-disable-next-line @next/next/no-img-element -- imagen remota del sobre, sin necesidad de next/image
        <img key={face.url} {...face.imgProps} alt="" className="absolute inset-0 h-full w-full object-cover" />
      ) : (
        // z-[1]: por encima de la piel, que sin imagen cubre todo el sobre.
        <span className="absolute inset-0 z-[1] flex items-center justify-center text-6xl" aria-hidden="true">
          🎁
        </span>
      )}
      <PackSkinLayer
        skin={gift.skin}
        hasImage={Boolean(face.url)}
        sweeping={shine.sweeping}
        onSweepEnd={shine.end}
      />
      <span className="relative w-full bg-marca-noche/60 px-2 py-2 text-center text-xs font-bold uppercase tracking-wide backdrop-blur-sm">
        {opening ? "Abriendo…" : "Toca para abrir"}
      </span>
    </button>
  );
}
