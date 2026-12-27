"use client";

import Link from "next/link";
import { useMemo, useState } from "react";
import { MyPacks, type ClaimedPack } from "@/components/canjear/my-packs";
import { PackOpening } from "@/components/canjear/pack-opening";
import { PickPack } from "@/components/canjear/pick-pack";
import type { PackOffer } from "@/lib/packs/auto";
import { PATHS } from "@/lib/nav/routes";
import type { SetFrames } from "@/lib/cards/frame";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";

// «Mis sobres»: los sobres automáticos listos para abrir (incluidos los de «Elegir 1 de 3») y la fecha del próximo.
export function SobresView({
  cardBackUrl,
  cardTemplate,
  setFrames,
  genres,
  traits,
}: {
  cardBackUrl: string | null;
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genres: Genre[];
  traits: Trait[];
}) {
  const genresById = useMemo(() => new Map(genres.map((g) => [g.id, g])), [genres]);
  const traitsById = useMemo(() => new Map(traits.map((t) => [t.id, t])), [traits]);
  const [result, setResult] = useState<ClaimedPack | null>(null);
  // «Elegir 1 de 3»: la oferta que se está mostrando y el aviso si al final no se pudo elegir.
  const [offer, setOffer] = useState<PackOffer | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  if (result) {
    return (
      <PackOpening
        cards={result.cards}
        cardBackUrl={cardBackUrl}
        cardTemplate={cardTemplate}
        setFrames={setFrames}
        genresById={genresById}
        traitsById={traitsById}
        packImageUrl={result.pack_image_url}
        skin={result.skin}
        tradeDefault={result.trade_default}
        resetLabel="Volver a tus sobres"
        onReset={() => setResult(null)}
      />
    );
  }

  if (offer) {
    return (
      <PickPack
        offer={offer}
        onChosen={(pack) => {
          setOffer(null);
          setResult(pack);
        }}
        onClose={(message) => {
          setOffer(null);
          setNotice(message ?? null);
        }}
      />
    );
  }

  return (
    <div className="flex min-h-[70svh] flex-col items-center justify-center gap-8 px-6 py-12">
      <MyPacks
        notice={notice}
        onOpened={(pack) => {
          setNotice(null);
          setResult(pack);
        }}
        onOffer={(next) => {
          setNotice(null);
          setOffer(next);
        }}
        empty={
          <div className="mat-header flex w-full max-w-md flex-col items-center gap-4 text-center">
            <h1 className="text-3xl sm:text-4xl">Tus sobres</h1>
            <p className="text-sm text-fg/70">Por ahora no tienes sobres por abrir.</p>
            <Link
              href={PATHS.canjear}
              className="inline-flex min-h-11 touch-manipulation items-center rounded-xl bg-primary px-6 py-3 text-sm font-bold text-on-primary transition-opacity hover:opacity-90"
            >
              Canjear un código
            </Link>
          </div>
        }
      />
    </div>
  );
}
