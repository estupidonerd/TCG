import { dayLetter, dayName, dayNumber, statusLabel } from "@/lib/challenges/weekly/format";
import type { WeekDay, WeekDayStatus } from "@/lib/challenges/weekly/types";

// Los siete círculos de la semana (jueves a miércoles). Cada estado tiene su ícono, su
// color y su texto para quien usa lector de pantalla; el de hoy late suave (y no se mueve
// si el aparato pide menos animación).
function Check() {
  return (
    <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M5 12.5l4.5 4.5L19 7.5" />
    </svg>
  );
}

function Shield() {
  return (
    <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 3l7 3v5.5c0 4.2-2.9 7.7-7 9.5-4.1-1.8-7-5.3-7-9.5V6l7-3z" />
      <path d="M9 12l2.2 2.2L15 10.4" />
    </svg>
  );
}

function Cross() {
  return (
    <svg viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" aria-hidden="true">
      <path d="M6 6l12 12M18 6L6 18" />
    </svg>
  );
}

const CIRCLE: Record<WeekDayStatus, string> = {
  completed: "bg-accent text-on-primary",
  covered: "border-2 border-accent bg-surface text-accent",
  today: "border-2 border-primary bg-surface text-primary motion-safe:animate-pulse",
  missed: "border-2 border-line-strong bg-page text-muted",
  future: "border-2 border-dashed border-line-strong bg-page text-muted",
};

export function WeekDays({ days }: { days: WeekDay[] }) {
  return (
    <ol className="grid grid-cols-7 gap-1.5" aria-label="Los siete días de la semana">
      {days.map((d) => (
        <li key={d.day} className="flex flex-col items-center gap-1">
          <span className="text-xs font-bold uppercase text-muted" aria-hidden="true">
            {dayLetter(d.day)}
          </span>
          <span
            className={`flex aspect-square w-full max-w-11 items-center justify-center rounded-full text-sm font-bold ${CIRCLE[d.status]}`}
          >
            {d.status === "completed" ? (
              <Check />
            ) : d.status === "covered" ? (
              <Shield />
            ) : d.status === "missed" ? (
              <Cross />
            ) : (
              dayNumber(d.day)
            )}
          </span>
          <span className="sr-only">
            {dayName(d.day)}: {statusLabel(d.status)}
          </span>
          <span className="text-xs text-muted" aria-hidden="true">
            {dayNumber(d.day)}
          </span>
        </li>
      ))}
    </ol>
  );
}
