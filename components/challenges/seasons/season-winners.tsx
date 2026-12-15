import type { ReactNode } from "react";
import type { SeasonWinner } from "@/lib/seasons/types";

// La lista de ganadores ya anunciados: puesto y nombre guardado (nunca el total de nadie). Con borde dorado
// (nuestro amarillo) cuando el jugador es uno de ellos.
export function WinnersList({ winners, mine = false, empty }: { winners: SeasonWinner[]; mine?: boolean; empty?: ReactNode }) {
  if (winners.length === 0) return <p className="text-sm text-muted">{empty ?? "Esta temporada no tuvo ganadores."}</p>;
  return (
    <ol
      className={`flex flex-col gap-1.5 rounded-xl border-2 p-3 ${mine ? "border-highlight bg-highlight/10" : "border-line bg-surface"}`}
    >
      {winners.map((w) => (
        <li key={`${w.rank}-${w.display_name}`} className="flex items-baseline gap-3 text-sm text-fg">
          <span className="w-7 shrink-0 text-right font-black tabular-nums text-accent">{w.rank}</span>
          <span className="min-w-0 break-words font-semibold">{w.display_name}</span>
        </li>
      ))}
    </ol>
  );
}
