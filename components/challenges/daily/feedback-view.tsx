"use client";

import { CoinAmount } from "@/components/coins/coin-amount";
import { ProgressDots, dotStates } from "./progress-dots";
import { ReportQuestion } from "./report-question";

// Lo que se muestra después de resolver una pregunta (acertada, fallada o por tiempo).
export type Feedback = {
  day: string;
  position: number;
  total: number;
  prompt: string;
  options: string[];
  choice: number | null;
  correctIndex: number;
  isCorrect: boolean;
  timedOut: boolean;
  fact: string | null;
  // Monedas de esta pregunta; null si no se sabe (se recargó la página).
  coinsEarned: number | null;
  // true si era la última pregunta.
  completed: boolean;
  // true si con esta pregunta se completó la ronda con todas acertadas (las monedas
  // incluyen el bono).
  perfect?: boolean;
};

const LETTERS = ["A", "B", "C", "D", "E", "F"];

function Check() {
  return (
    <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M5 12.5l4.5 4.5L19 7.5" />
    </svg>
  );
}

function Cross() {
  return (
    <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" aria-hidden="true">
      <path d="M6 6l12 12M18 6L6 18" />
    </svg>
  );
}

export function FeedbackView({
  feedback,
  results,
  busy,
  onNext,
}: {
  feedback: Feedback;
  results: Record<number, boolean>;
  busy: boolean;
  onNext: () => void;
}) {
  const verdict = feedback.isCorrect ? "correct" : feedback.timedOut ? "timeout" : "wrong";

  return (
    <section aria-labelledby="resultado-pregunta" className="flex flex-col gap-5">
      <div className="flex items-center justify-between gap-3">
        <p className="text-sm font-semibold text-muted">
          Pregunta {feedback.position} de {feedback.total}
        </p>
        <ProgressDots states={dotStates(feedback.total, results, null)} />
      </div>

      <div
        id="resultado-pregunta"
        tabIndex={-1}
        role="status"
        className={`flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl px-4 py-3 text-lg font-black uppercase outline-none ${
          verdict === "correct" ? "bg-acierto text-on-acierto" : "bg-danger text-on-primary"
        }`}
      >
        {verdict === "correct" ? <Check /> : <Cross />}
        <span>{verdict === "correct" ? "¡Correcto!" : verdict === "timeout" ? "Se acabó el tiempo" : "Incorrecto"}</span>
        {verdict === "correct" && feedback.coinsEarned !== null && feedback.coinsEarned > 0 && (
          <CoinAmount amount={feedback.coinsEarned} showSign className="ml-auto text-lg font-black" />
        )}
      </div>

      {feedback.perfect && (
        <p className="-mt-2 text-center text-sm font-bold text-fg">
          ¡Ronda perfecta! Las monedas incluyen el bono por acertar todas.
        </p>
      )}

      <p className="text-lg font-bold leading-snug text-fg">{feedback.prompt}</p>

      <ul className="flex flex-col gap-2">
        {feedback.options.map((option, index) => {
          const isCorrect = index === feedback.correctIndex;
          const isChosenWrong = index === feedback.choice && !isCorrect;
          return (
            <li
              key={index}
              className={`flex min-h-12 items-center gap-3 rounded-xl border-2 px-4 py-2.5 text-base ${
                isCorrect
                  ? "border-acierto bg-acierto/10 font-bold text-fg"
                  : isChosenWrong
                    ? "border-danger bg-danger/10 font-semibold text-fg"
                    : "border-line bg-surface text-fg/60"
              }`}
            >
              <span
                aria-hidden="true"
                className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-sm font-black ${
                  isCorrect ? "bg-acierto text-on-acierto" : isChosenWrong ? "bg-danger text-on-primary" : "bg-line text-fg/60"
                }`}
              >
                {isCorrect ? <Check /> : isChosenWrong ? <Cross /> : (LETTERS[index] ?? index + 1)}
              </span>
              <span className="min-w-0 flex-1 break-words">{option}</span>
              {isCorrect && <span className="sr-only">(respuesta correcta)</span>}
              {isChosenWrong && <span className="sr-only">(tu respuesta)</span>}
            </li>
          );
        })}
      </ul>

      {feedback.fact && (
        <div className="rounded-xl border border-line bg-page px-4 py-3">
          <p className="text-xs font-bold uppercase tracking-wide text-accent">Dato curioso</p>
          <p className="mt-1 text-base text-fg">{feedback.fact}</p>
        </div>
      )}

      <div className="flex flex-col gap-3">
        <button
          type="button"
          onClick={onNext}
          disabled={busy}
          className="min-h-12 touch-manipulation rounded-xl bg-primary px-6 text-base font-black uppercase text-on-primary transition-opacity disabled:opacity-60"
        >
          {busy ? "Un momento…" : feedback.completed ? "Ver mi resultado" : "Siguiente"}
        </button>
        {!feedback.completed && (
          <p className="text-center text-xs text-muted">El tiempo de la siguiente pregunta empieza cuando la veas.</p>
        )}
        <ReportQuestion key={`${feedback.day}-${feedback.position}`} day={feedback.day} position={feedback.position} />
      </div>
    </section>
  );
}
