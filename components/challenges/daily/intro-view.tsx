"use client";

import type { ReactNode } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import type { DailyInfo } from "@/lib/challenges/daily/types";

// La pantalla de entrada: cuántas preguntas hay hoy y cómo funciona. El reloj de la
// primera pregunta NO corre hasta que se presiona «Empezar».
export function IntroView({
  questionCount,
  info,
  busy,
  onStart,
}: {
  questionCount: number;
  info: DailyInfo | null;
  busy: boolean;
  onStart: () => void;
}) {
  const timed = info === null || info.secondsPerQuestion > 0;
  const items: ReactNode[] = [];
  if (info) {
    items.push(
      info.secondsPerQuestion > 0
        ? `Tienes ${info.secondsPerQuestion} segundos por pregunta (un poco más si trae una frase).`
        : "Sin límite de tiempo: responde con calma.",
    );
    if (info.coinsPerCorrect > 0) {
      items.push(
        <>
          Cada acierto vale <CoinAmount amount={info.coinsPerCorrect} className="align-middle font-black" />
          {info.perfectBonus > 0 ? (
            <>
              , y si aciertas todas ganas <CoinAmount amount={info.perfectBonus} className="align-middle font-black" /> más.
            </>
          ) : (
            "."
          )}{" "}
          Las monedas se suman cuando terminas la ronda: si la dejas a medias y no vuelves hoy, no se pagan.
        </>,
      );
    }
  }
  if (timed) {
    items.push(
      "El tiempo de cada pregunta empieza cuando la ves. Si cierras la página con una pregunta abierta, el tiempo sigue corriendo.",
    );
  }

  return (
    <section aria-labelledby="reto-de-hoy" className="flex flex-col gap-5">
      <div className="flex flex-col gap-1">
        <h2 id="reto-de-hoy" tabIndex={-1} className="text-2xl outline-none sm:text-3xl">
          El reto de hoy
        </h2>
        <p className="text-base font-light text-muted">
          {questionCount === 1 ? "1 pregunta" : `${questionCount} preguntas`} sobre el podcast, una por pantalla.
        </p>
      </div>

      <ul className="flex flex-col gap-3 text-base text-fg">
        {items.map((item, index) => (
          <li key={index} className="flex items-center gap-3">
            <span aria-hidden="true" className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-accent/10 text-sm font-black text-accent">
              {index + 1}
            </span>
            <span>{item}</span>
          </li>
        ))}
      </ul>

      <button
        type="button"
        onClick={onStart}
        disabled={busy}
        className="min-h-12 touch-manipulation rounded-xl bg-primary px-6 text-base font-black uppercase text-on-primary transition-opacity disabled:opacity-60"
      >
        {busy ? "Un momento…" : "Empezar"}
      </button>
    </section>
  );
}
