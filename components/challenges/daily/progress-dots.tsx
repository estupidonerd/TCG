// Un punto por pregunta: acertada (verde), fallada (rojo), la actual (borde violeta)
// o pendiente. El estado va también en el texto para lector de pantalla.
export type DotState = "correct" | "wrong" | "current" | "pending";

const LABELS: Record<DotState, string> = {
  correct: "acertada",
  wrong: "fallada",
  current: "actual",
  pending: "pendiente",
};

export function ProgressDots({ states }: { states: DotState[] }) {
  return (
    <ol className="flex items-center gap-2" aria-label="Progreso del reto">
      {states.map((state, index) => (
        <li
          key={index}
          className={`h-3 w-3 rounded-full border-2 transition-colors motion-reduce:transition-none ${
            state === "correct"
              ? "border-acierto bg-acierto"
              : state === "wrong"
                ? "border-danger bg-danger"
                : state === "current"
                  ? "border-accent bg-accent/20"
                  : "border-line-strong bg-transparent"
          }`}
        >
          <span className="sr-only">
            Pregunta {index + 1}: {LABELS[state]}
          </span>
        </li>
      ))}
    </ol>
  );
}

export function dotStates(total: number, results: Record<number, boolean>, current: number | null): DotState[] {
  return Array.from({ length: total }, (_, i) => {
    const position = i + 1;
    if (position in results) return results[position] ? "correct" : "wrong";
    return position === current ? "current" : "pending";
  });
}
