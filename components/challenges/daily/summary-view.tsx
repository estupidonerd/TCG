"use client";

import { useState } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { buildShareText, formatDay, shareSquares } from "@/lib/challenges/daily/share";
import type { DailyState } from "@/lib/challenges/daily/types";
import { arcadePath } from "@/lib/challenges/routes";
import { ReportQuestion } from "./report-question";

const SQUARE_TONES = { correct: "bg-acierto", wrong: "bg-danger" };

// El resultado del día: aciertos, monedas, cuadritos para compartir y el repaso de
// cada pregunta. El texto de compartir no lleva preguntas ni respuestas.
export function SummaryView({ state }: { state: DailyState }) {
  const answered = state.answered ?? [];
  const total = state.question_count ?? answered.length;
  const correct = state.correct_count ?? answered.filter((a) => a.is_correct).length;
  const [shareNote, setShareNote] = useState<string | null>(null);

  async function share() {
    const text = buildShareText({
      day: state.day,
      answered,
      total,
      url: `${window.location.origin}${arcadePath("diario")}`,
    });
    try {
      // La hoja de compartir del sistema solo en pantallas táctiles (celular y tableta);
      // en un computador se copia directo, que es lo que se espera ahí.
      const touch = window.matchMedia("(pointer: coarse)").matches;
      if (touch && typeof navigator.share === "function") {
        await navigator.share({ text });
        return;
      }
      await navigator.clipboard.writeText(text);
      setShareNote("Copiado. Ya puedes pegarlo donde quieras.");
    } catch (error) {
      // Cerrar la hoja de compartir no es un error.
      if (error instanceof DOMException && error.name === "AbortError") return;
      setShareNote("No se pudo copiar. Inténtalo de nuevo.");
    }
  }

  return (
    <section aria-labelledby="resumen-reto" className="flex flex-col gap-6">
      <div className="flex flex-col items-center gap-3 text-center">
        <h2 id="resumen-reto" tabIndex={-1} className="text-2xl outline-none sm:text-3xl">
          {state.perfect ? "¡Ronda perfecta!" : "Reto de hoy completado"}
        </h2>
        <p className="text-sm font-light text-muted">{formatDay(state.day)}</p>
        <p className="text-6xl font-black tabular-nums text-fg">
          {correct}
          <span className="text-3xl text-muted"> / {total}</span>
        </p>
        <p className="sr-only">
          Acertaste {correct} de {total} preguntas.
        </p>
        <div role="img" aria-label={`Resultado por pregunta: ${shareSquares(answered, total)}`} className="flex gap-1.5">
          {Array.from({ length: total }, (_, i) => {
            const item = answered.find((a) => a.position === i + 1);
            return (
              <span
                key={i}
                className={`h-6 w-6 rounded-md ${item?.is_correct ? SQUARE_TONES.correct : SQUARE_TONES.wrong}`}
                aria-hidden="true"
              />
            );
          })}
        </div>
        <div className="flex flex-wrap items-center justify-center gap-2 text-base font-bold text-fg">
          <span>Ganaste</span>
          <CoinAmount amount={state.coins_awarded ?? 0} className="rounded-full bg-highlight px-3 py-1 text-lg font-black text-marca-noche" />
          {state.perfect && <span className="text-sm font-semibold text-muted">(con el bono de ronda perfecta)</span>}
        </div>
      </div>

      <div className="flex flex-col items-center gap-2">
        <button
          type="button"
          onClick={share}
          className="min-h-12 w-full max-w-xs touch-manipulation rounded-xl bg-primary px-6 text-base font-black uppercase text-on-primary sm:w-auto"
        >
          Compartir resultado
        </button>
        <p role="status" className="min-h-5 text-sm text-muted">
          {shareNote}
        </p>
      </div>

      <div className="flex flex-col gap-3">
        <h3 className="text-base">Repaso</h3>
        <ul className="flex flex-col gap-2">
          {answered.map((item) => (
            <li key={item.position} className="rounded-xl border border-line bg-surface">
              <details className="group">
                <summary className="flex min-h-14 cursor-pointer list-none items-center gap-3 px-4 py-3 [&::-webkit-details-marker]:hidden">
                  <span
                    aria-hidden="true"
                    className={`flex h-7 w-7 shrink-0 items-center justify-center rounded-md text-sm font-black ${
                      item.is_correct ? "bg-acierto text-on-acierto" : "bg-danger text-on-primary"
                    }`}
                  >
                    {item.position}
                  </span>
                  <span className="min-w-0 flex-1 text-sm font-normal text-fg">
                    <span className="sr-only">{item.is_correct ? "Acertada. " : item.timed_out ? "Sin tiempo. " : "Fallada. "}</span>
                    {item.prompt}
                  </span>
                  <span aria-hidden="true" className="text-muted transition-transform group-open:rotate-180 motion-reduce:transition-none">
                    ▾
                  </span>
                </summary>
                <div className="flex flex-col gap-3 border-t border-line px-4 py-3 text-sm">
                  <p className="text-fg">
                    <span className="font-bold">Respuesta: </span>
                    {item.options[item.correct_index]}
                  </p>
                  {!item.is_correct && (
                    <p className="text-muted">
                      {item.timed_out || item.choice === null ? "Se acabó el tiempo." : `Tú respondiste: ${item.options[item.choice]}`}
                    </p>
                  )}
                  {item.fact && <p className="text-fg">{item.fact}</p>}
                  <ReportQuestion day={state.day} position={item.position} />
                </div>
              </details>
            </li>
          ))}
        </ul>
      </div>

      <p className="text-center text-sm text-muted">Vuelve mañana: habrá un reto nuevo.</p>
    </section>
  );
}
