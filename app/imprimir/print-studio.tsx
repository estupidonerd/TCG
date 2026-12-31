"use client";

import { useMemo, useState, useTransition } from "react";
import Image from "next/image";
import { getPrintAssets, type PrintAssets } from "./actions";
import { PrintSheet, PAGE_SIZES } from "@/components/imprimir/print-sheet";
import { PostalSheet } from "@/components/imprimir/postal-sheet";
import { usePrintReady } from "@/components/imprimir/use-print-ready";
import { EmptyState } from "@/components/ui/empty-state";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { CardShield } from "@/components/cards/card-shield";
import type { CardTemplate } from "@/lib/supabase/types";
import type { OwnedPrintableCard } from "./page";

type PageSizeKey = keyof typeof PAGE_SIZES;
type PrintMode = "carta" | "postal";

export function PrintStudio({
  ownedCards,
  initialSelectedSlug,
  cardTemplate,
}: {
  ownedCards: OwnedPrintableCard[];
  initialSelectedSlug: string | null;
  cardTemplate: CardTemplate | null;
}) {
  const initialSelected = useMemo(() => {
    const set = new Set<string>();
    if (initialSelectedSlug) {
      const match = ownedCards.find((c) => c.slug === initialSelectedSlug);
      if (match) set.add(match.id);
    }
    return set;
  }, [ownedCards, initialSelectedSlug]);

  const [selected, setSelected] = useState<Set<string>>(initialSelected);
  const [pageSize, setPageSize] = useState<PageSizeKey>("a4");
  const [printMode, setPrintMode] = useState<PrintMode>("carta");
  const [assets, setAssets] = useState<PrintAssets | null>(null);
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [attempt, setAttempt] = useState(0);
  const { ready, sheetRef } = usePrintReady(assets, printMode, attempt);

  const toggle = (id: string) => {
    setSelected((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
    setAssets(null);
  };

  const selectAll = () => {
    setSelected(new Set(ownedCards.map((c) => c.id)));
    setAssets(null);
  };
  const clearAll = () => {
    setSelected(new Set());
    setAssets(null);
  };

  const handleGenerate = () => {
    setError(null);
    startTransition(async () => {
      try {
        const result = await getPrintAssets(Array.from(selected));
        if (result.cards.length === 0) {
          setError("No se pudo generar la hoja: revisa tu selección.");
          return;
        }
        setAssets(result);
      } catch (err) {
        setError(err instanceof Error ? err.message : "Error inesperado.");
      }
    });
  };

  if (ownedCards.length === 0) {
    return (
      <div className="mx-auto max-w-xl text-center">
        <h1 className="text-3xl sm:text-4xl">Imprimir</h1>
        <EmptyState
          icon="🖨️"
          message="Todavía no tienes cartas en tu colección. Canjea un código para conseguir tu primer sobre."
        />
      </div>
    );
  }

  return (
    <div className="mx-auto flex max-w-5xl flex-col gap-6">
      <h1 className="text-3xl sm:text-4xl print:hidden">Imprimir</h1>

      {!assets && (
        <>
          <div className="flex flex-wrap items-center gap-3">
            <button
              type="button"
              onClick={selectAll}
              className="rounded-full border border-line-strong px-4 py-1.5 text-sm font-semibold hover:bg-fg/5"
            >
              Seleccionar todas
            </button>
            <button
              type="button"
              onClick={clearAll}
              className="rounded-full border border-line-strong px-4 py-1.5 text-sm font-semibold hover:bg-fg/5"
            >
              Ninguna
            </button>
            <span className="text-sm text-muted">
              {selected.size} {selected.size === 1 ? "seleccionada" : "seleccionadas"}
            </span>

            <label className="ml-auto flex items-center gap-2 text-sm font-semibold">
              Imprimir:
              <select
                value={printMode}
                onChange={(event) => setPrintMode(event.target.value as PrintMode)}
                className="rounded-lg border border-line-strong px-2 py-1.5"
              >
                <option value="carta">Imprimir carta</option>
                <option value="postal">Imprimir postal</option>
              </select>
            </label>

            <label className="flex items-center gap-2 text-sm font-semibold">
              Hoja:
              <select
                value={pageSize}
                onChange={(event) => setPageSize(event.target.value as PageSizeKey)}
                className="rounded-lg border border-line-strong px-2 py-1.5"
              >
                {Object.entries(PAGE_SIZES).map(([key, size]) => (
                  <option key={key} value={key}>
                    {size.label}
                  </option>
                ))}
              </select>
            </label>
          </div>

          <div className="grid grid-cols-3 gap-3 sm:grid-cols-4 md:grid-cols-6">
            {ownedCards.map((card) => {
              const isSelected = selected.has(card.id);
              return (
                <button
                  key={card.id}
                  type="button"
                  onClick={() => toggle(card.id)}
                  aria-pressed={isSelected}
                  className={`card-relief relative aspect-[5/7] overflow-hidden rounded-lg border-2 transition-colors ${
                    isSelected ? "border-accent" : "border-line"
                  }`}
                >
                  {card.image_front_url ? (
                    <>
                      <Image
                        src={card.image_front_url}
                        alt={card.name}
                        fill
                        sizes="150px"
                        className="card-no-save object-cover"
                        draggable={false}
                        onContextMenu={(event) => event.preventDefault()}
                      />
                      <CardShield />
                      <CardArtOverlay
                        variant="coleccion"
                        template={cardTemplate}
                        cardSet={card.cardSet}
                        applyArtTemplate={card.apply_art_template}
                        name={card.name}
                        useCardNameAsDisplay={card.use_card_name_as_display}
                        displayLine1={card.display_line_1}
                        displayLine2={card.display_line_2}
                        displayLine3={card.display_line_3}
                        nameShadowIntensity={card.name_shadow_intensity}
                        nameFontSize={card.name_font_size}
                        nameLineHeight={card.name_line_height}
                        power={card.power}
                        score={card.score}
                        genre={card.genre}
                        trait={card.trait}
                      />
                    </>
                  ) : (
                    <div className="flex h-full w-full items-center justify-center bg-gray-400 text-white">
                      ?
                    </div>
                  )}
                  {isSelected && (
                    <span className="absolute right-1 top-1 flex h-5 w-5 items-center justify-center rounded-full bg-accent-solid text-xs font-bold text-on-primary">
                      ✓
                    </span>
                  )}
                </button>
              );
            })}
          </div>

          {error && <p className="text-sm font-semibold text-danger">{error}</p>}

          <button
            type="button"
            onClick={handleGenerate}
            disabled={selected.size === 0 || pending}
            className="self-start rounded-xl bg-primary px-6 py-3 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:opacity-40"
          >
            {pending
              ? "Generando…"
              : `Generar hoja${selected.size > 1 ? "s" : ""} para imprimir`}
          </button>
        </>
      )}

      {assets && (
        <>
          <div className="flex flex-wrap items-center gap-3 print:hidden">
            <button
              type="button"
              onClick={() => setAssets(null)}
              className="rounded-full border border-line-strong px-4 py-1.5 text-sm font-semibold hover:bg-fg/5"
            >
              ← Cambiar selección
            </button>
            <button
              type="button"
              onClick={() => window.print()}
              disabled={ready.status !== "lista"}
              className="rounded-xl bg-primary px-6 py-3 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:opacity-40"
            >
              {ready.status === "preparando" ? "Preparando la hoja…" : "Imprimir"}
            </button>
          </div>

          {ready.status === "error" && (
            <div className="flex flex-wrap items-center gap-3 print:hidden" role="alert">
              <p className="text-sm font-semibold text-danger">{ready.message}</p>
              <button
                type="button"
                onClick={() => setAttempt((n) => n + 1)}
                className="rounded-full border border-line-strong px-4 py-1.5 text-sm font-semibold hover:bg-fg/5"
              >
                Reintentar
              </button>
            </div>
          )}

          <p className="text-sm text-fg/70 print:hidden">
            Imprime al 100% de tamaño (sin &quot;ajustar a página&quot;). Recorta cada bloque por
            las marcas de las esquinas, dobla por la línea punteada y pega con barra de
            pegamento.
          </p>

          {/* La vista previa sale siempre en claro, sea cual sea el tema: es el papel (el PDF ya sale en claro porque
              el tema oscuro solo rige en pantalla). */}
          {/* Mientras no esté lista, la hoja tampoco sale si se imprime desde el menú del navegador. */}
          <div ref={sheetRef} className={`theme-light${ready.status === "lista" ? "" : " print:hidden"}`}>
            {!ready.tinted ? null : printMode === "carta" ? (
              <PrintSheet
                tinted={ready.tinted}
                cards={assets.cards}
                backUrl={assets.backUrl}
                cardTemplate={assets.cardTemplate}
                pageSize={PAGE_SIZES[pageSize]}
              />
            ) : (
              <PostalSheet
                cards={assets.cards}
                backUrl={assets.postalBackUrl}
                cardTemplate={assets.cardTemplate}
                pageSize={PAGE_SIZES[pageSize]}
              />
            )}
          </div>
        </>
      )}
    </div>
  );
}
