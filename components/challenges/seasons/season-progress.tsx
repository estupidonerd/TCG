import { CoinAmount } from "@/components/coins/coin-amount";
import {
  PACE_MARK_PERCENT,
  bandBadgeText,
  bandReasonText,
  barFillPercent,
  nextBandText,
  paceGap,
} from "@/lib/seasons/format";
import type { SeasonProgress } from "@/lib/seasons/types";

type Me = NonNullable<SeasonProgress["me"]>;

// «Llevas X» con el ícono de la moneda, en grande.
export function TotalNumber({ total }: { total: number }) {
  return (
    <p className="flex flex-wrap items-baseline justify-center gap-x-2 text-fg">
      <span className="text-lg font-semibold">Llevas</span>
      <span className="text-5xl font-black leading-none sm:text-6xl">
        <CoinAmount amount={total} />
      </span>
    </p>
  );
}

// La barra del ritmo perfecto (o de la temporada perfecta, si ya tiene fecha de fin). Va dentro del recuadro blanco de la
// pantalla (junto con la franja y el premio), sin recuadro propio. La marca del ritmo perfecto
// queda al 80 % y el 20 % de la derecha siempre libre: la barra nunca se llena.
export function PaceBar({ me, mode }: { me: Me; mode: "ritmo" | "temporada" }) {
  const season = mode === "temporada" && typeof me.max_total === "number";
  const reference = season ? (me.max_total as number) : me.max_to_date;
  const percent = barFillPercent(me.total, reference);
  const gap = paceGap(me.total, me.max_to_date);
  const markLabel = season ? "Temporada perfecta" : "Ritmo perfecto";

  return (
    <section aria-label={markLabel} className="flex flex-col gap-3">
      <div
        role="progressbar"
        aria-label={season ? "Tu avance frente a la temporada perfecta" : "Tu avance frente al ritmo perfecto"}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={Math.round(percent)}
        aria-valuetext={`${me.total} monedas; la marca de la ${markLabel.toLowerCase()} está al ${PACE_MARK_PERCENT}% de la barra`}
        className="relative h-4 w-full rounded-full bg-line"
      >
        <div className="h-full rounded-full bg-accent" style={{ width: `${percent}%` }} />
        {/* La marca del ritmo perfecto, siempre al 80 %. */}
        <span
          aria-hidden="true"
          className="absolute -top-1 h-6 w-0.5 rounded bg-primary"
          style={{ left: `${PACE_MARK_PERCENT}%` }}
        />
      </div>
      <div className="relative h-5">
        <span
          className="absolute -translate-x-1/2 whitespace-nowrap text-xs font-bold uppercase tracking-wide text-primary"
          style={{ left: `${PACE_MARK_PERCENT}%` }}
        >
          {markLabel}
        </span>
      </div>
      <p className="text-sm text-fg">
        Llevas{" "}
        <strong>
          <CoinAmount amount={me.total} />
        </strong>
        . El ritmo perfecto a hoy es{" "}
        <strong>
          <CoinAmount amount={me.max_to_date} />
        </strong>
        .{" "}
        {gap.direction === "igual" ? (
          <>Vas justo en el ritmo.</>
        ) : (
          <>
            Vas{" "}
            <strong>
              <CoinAmount amount={gap.amount} />
            </strong>{" "}
            por {gap.direction}.
          </>
        )}
      </p>
      {season && (
        <p className="text-sm text-muted">
          La temporada perfecta es{" "}
          <strong className="text-fg">
            <CoinAmount amount={me.max_total as number} />
          </strong>
          .
        </p>
      )}
    </section>
  );
}

// La franja del jugador (insignia y cercanía) o, si no hay, la razón.
export function BandBlock({ me }: { me: Me }) {
  const { threshold, reason, coins_to_next_band: toNext, next_band: nextBand } = me.band;
  if (threshold === null) {
    const message = bandReasonText(reason);
    if (!message) return null;
    return (
      <p role="status" className="text-center text-sm text-fg">
        {message}
      </p>
    );
  }
  return (
    <section aria-label="Tu franja" className="flex flex-col items-center gap-2 text-center">
      <span className="inline-flex items-center rounded-full bg-highlight px-4 py-1.5 text-base font-black uppercase text-marca-noche">
        {bandBadgeText(threshold)}
      </span>
      {toNext !== null && nextBand !== null && (
        <p className="flex flex-wrap items-center justify-center gap-x-1.5 text-sm text-fg">
          Te faltan
          <strong>
            <CoinAmount amount={toNext} />
          </strong>
          {nextBandText(nextBand)}
        </p>
      )}
    </section>
  );
}
