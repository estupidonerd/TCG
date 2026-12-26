"use client";

import { useMemo, useState, type FormEvent } from "react";
import { createClient } from "@/lib/supabase/client";
import { CodeInput } from "@/components/canjear/code-input";
import { PackOpening } from "@/components/canjear/pack-opening";
import { MyPacks } from "@/components/canjear/my-packs";
import { PickPack } from "@/components/canjear/pick-pack";
import type { PackOffer } from "@/lib/packs/auto";
import type { SetFrames } from "@/lib/cards/frame";
import type { CardTemplate, Genre, RedeemResult, Trait } from "@/lib/supabase/types";

export function RedeemForm({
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
  const [code, setCode] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // Lo que se está abriendo: un código canjeado o un sobre automático (misma apertura, otro texto para volver).
  const [result, setResult] = useState<(Omit<RedeemResult, "redemption_id"> & { automatic?: boolean }) | null>(null);

  // «Elegir 1 de 3»: la oferta que se está mostrando y el aviso si al final no se pudo elegir.
  const [offer, setOffer] = useState<PackOffer | null>(null);
  const [packNotice, setPackNotice] = useState<string | null>(null);

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);

    if (code.replace(/-/g, "").length !== 12) {
      setError("Ingresa los 12 caracteres del código.");
      return;
    }

    setLoading(true);
    const supabase = createClient();
    const { data, error: rpcError } = await supabase.rpc("redeem_code", {
      p_code: code,
    });
    setLoading(false);

    if (rpcError) {
      setError(rpcError.message);
      return;
    }

    setResult(data as RedeemResult);
  };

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
        resetLabel={result.automatic ? "Volver a tus sobres" : undefined}
        onReset={() => {
          setResult(null);
          setCode("");
          setError(null);
        }}
      />
    );
  }

  if (offer) {
    return (
      <PickPack
        offer={offer}
        onChosen={(pack) => {
          setOffer(null);
          setResult({ ...pack, automatic: true });
        }}
        onClose={(message) => {
          setOffer(null);
          setPackNotice(message ?? null);
        }}
      />
    );
  }

  const isComplete = code.replace(/-/g, "").length === 12;

  return (
    <div className="flex min-h-svh flex-col items-center justify-center gap-8 px-6 py-12">
      <MyPacks
        notice={packNotice}
        onOpened={(pack) => {
          setPackNotice(null);
          setResult({ ...pack, automatic: true });
        }}
        onOffer={(next) => {
          setPackNotice(null);
          setOffer(next);
        }}
      />
      {/* Con un mat equipado, una sola caja envuelve el título, el código y el botón (clase mat-header). */}
      <div className="mat-header flex w-full max-w-md flex-col items-center gap-8">
      <h1 className="text-3xl sm:text-4xl">Canjear código</h1>

      <form
        onSubmit={handleSubmit}
        className="flex w-full max-w-sm flex-col items-center gap-4"
      >
        {error && (
          <p className="w-full rounded border border-danger/40 bg-danger/10 px-3 py-2 text-center text-sm text-danger">
            {error}
          </p>
        )}

        <CodeInput value={code} onChange={setCode} disabled={loading} />

        <button
          type="submit"
          disabled={loading || !isComplete}
          className="w-full touch-manipulation rounded-xl bg-primary px-6 py-4 text-lg font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-40"
        >
          {loading ? "Canjeando…" : "Canjear código"}
        </button>
      </form>
      </div>
    </div>
  );
}
