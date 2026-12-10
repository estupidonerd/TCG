"use client";

import { useCallback, useRef, useState } from "react";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import type { DailyQuestion } from "@/lib/challenges/daily/types";
import { ProgressDots, dotStates } from "./progress-dots";
import { useCountdown } from "./use-countdown";

const LETTERS = ["A", "B", "C", "D", "E", "F"];

// Una pregunta por pantalla. La barra de tiempo se dibuja con lo que quedaba cuando
// la base entregó la pregunta (seconds_left): recargar no reinicia el reloj, porque
// el reloj de verdad vive en la base. Al llegar a 0 se bloquean las opciones y se
// avisa a la pantalla, que le cuenta a la base que se acabó el tiempo.
export function QuestionView({
  question,
  deadline,
  results,
  busy,
  onChoose,
  onTimeUp,
}: {
  question: DailyQuestion;
  // Hora (Date.now()) en que se acaba el tiempo; null si no hay límite.
  deadline: number | null;
  results: Record<number, boolean>;
  // true mientras se espera la respuesta de la base.
  busy: boolean;
  onChoose: (index: number) => void;
  onTimeUp: () => void;
}) {
  const reduced = usePrefersReducedMotion();
  const [chosen, setChosen] = useState<number | null>(null);
  const expiredRef = useRef(false);
  const [expired, setExpired] = useState(false);

  const handleExpire = useCallback(() => {
    if (expiredRef.current) return;
    expiredRef.current = true;
    setExpired(true);
    onTimeUp();
  }, [onTimeUp]);

  const left = useCountdown(deadline, handleExpire);
  const total = question.seconds_total;
  const share = left === null || total <= 0 ? 1 : Math.min(1, Math.max(0, left / total));
  const low = left !== null && share <= 0.25;
  const locked = busy || expired || chosen !== null;

  return (
    <section aria-labelledby="pregunta-actual" className="flex flex-col gap-5">
      <div className="flex items-center justify-between gap-3">
        <p className="text-sm font-semibold text-muted">
          Pregunta {question.position} de {question.total}
        </p>
        <ProgressDots states={dotStates(question.total, results, question.position)} />
      </div>

      {left !== null && (
        <div className="flex items-center gap-3">
          <div
            role="progressbar"
            aria-label="Tiempo para responder"
            aria-valuemin={0}
            aria-valuemax={total}
            aria-valuenow={Math.ceil(left)}
            aria-valuetext={`${Math.ceil(left)} segundos`}
            className="h-2.5 flex-1 overflow-hidden rounded-full bg-line"
          >
            <div
              className={`h-full rounded-full ${low ? "bg-danger" : "bg-accent"} ${
                reduced ? "" : "transition-[width] duration-200 ease-linear"
              }`}
              style={{ width: `${(share * 100).toFixed(1)}%` }}
            />
          </div>
          <span
            className={`w-10 text-right text-sm font-bold tabular-nums ${low ? "text-danger" : "text-fg"}`}
            aria-hidden="true"
          >
            {Math.ceil(left)} s
          </span>
        </div>
      )}

      <p id="pregunta-actual" tabIndex={-1} className="text-xl font-bold leading-snug text-fg outline-none sm:text-2xl">
        {question.prompt}
      </p>

      <ul className="flex flex-col gap-3">
        {question.options.map((option, index) => (
          <li key={index}>
            <button
              type="button"
              disabled={locked}
              onClick={() => {
                if (locked) return;
                setChosen(index);
                onChoose(index);
              }}
              className={`flex min-h-14 w-full touch-manipulation items-center gap-3 rounded-xl border-2 px-4 py-3 text-left text-base font-semibold text-fg transition-colors motion-reduce:transition-none ${
                chosen === index
                  ? "border-accent bg-accent/10"
                  : "border-line-strong bg-surface hover:border-accent active:bg-accent/10"
              } disabled:cursor-default ${locked && chosen !== index ? "opacity-60" : ""}`}
            >
              <span
                aria-hidden="true"
                className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-line text-sm font-black text-fg"
              >
                {LETTERS[index] ?? index + 1}
              </span>
              <span className="min-w-0 flex-1 break-words">{option}</span>
            </button>
          </li>
        ))}
      </ul>

      {expired && (
        <p role="status" className="text-center text-sm font-bold text-danger">
          ¡Se acabó el tiempo!
        </p>
      )}
    </section>
  );
}
