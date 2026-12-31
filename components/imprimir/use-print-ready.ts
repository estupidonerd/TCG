"use client";

import { useEffect, useRef, useState } from "react";
import { imageLoaded } from "@/lib/print/image-loaded";
import { tintImage } from "@/lib/print/tint-image";
import { tintJobs, tintKey, type Tinted } from "@/lib/print/tint-jobs";
import type { PrintAssets } from "@/app/imprimir/actions";

// Deja la hoja lista antes de dejar imprimirla: tiñe el marco y los íconos y espera a que carguen todas las imágenes
// de la hoja. Si algo falla, no hay hoja: nunca se imprime una carta sin marco, sin íconos o sin arte.
export type PrintReady =
  | { status: "preparando"; tinted: Tinted | null }
  | { status: "lista"; tinted: Tinted }
  | { status: "error"; tinted: null; message: string };

const PREPARING: PrintReady = { status: "preparando", tinted: null };

const TINT_FAILED =
  "No pudimos leer la imagen del marco o de un ícono para colorearla, así que no hay hoja para imprimir. Vuelve a intentarlo; si sigue igual, escríbenos.";
const IMAGE_FAILED =
  "No cargó una imagen de la hoja (el arte, el marco o el dorso), así que no se puede imprimir. Revisa tu conexión y vuelve a intentarlo.";

export function usePrintReady(assets: PrintAssets | null, mode: "carta" | "postal", attempt: number) {
  const sheetRef = useRef<HTMLDivElement>(null);
  const [state, setState] = useState<PrintReady>(PREPARING);

  // 1. Revisar que cada carta tenga arte y teñir lo que haga falta (la postal no lleva marco ni íconos).
  useEffect(() => {
    setState(PREPARING);
    if (!assets) return;
    const sinArte = assets.cards.find((card) => !card.frontUrl);
    if (sinArte) {
      setState({ status: "error", tinted: null, message: `«${sinArte.name}» no tiene imagen para imprimir. Quítala de la selección.` });
      return;
    }
    let cancelled = false;
    const jobs = mode === "carta" ? tintJobs(assets.cards, assets.cardTemplate) : [];
    Promise.all(jobs.map(async (job) => [tintKey(job.url, job.color), await tintImage(job.url, job.color)] as const)).then(
      (entries) => {
        if (!cancelled) setState({ status: "preparando", tinted: Object.fromEntries(entries) });
      },
      () => {
        if (!cancelled) setState({ status: "error", tinted: null, message: TINT_FAILED });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [assets, mode, attempt]);

  // 2. Con la hoja ya dibujada (todavía sin poder imprimirse), esperar a todas sus imágenes y a la fuente.
  useEffect(() => {
    if (state.status !== "preparando" || !state.tinted || !sheetRef.current) return;
    let cancelled = false;
    const images = Array.from(sheetRef.current.querySelectorAll("img"));
    const tinted = state.tinted;
    Promise.all([...images.map(imageLoaded), document.fonts.ready]).then(
      () => {
        if (!cancelled) setState({ status: "lista", tinted });
      },
      () => {
        if (!cancelled) setState({ status: "error", tinted: null, message: IMAGE_FAILED });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [state]);

  return { ready: state, sheetRef };
}
