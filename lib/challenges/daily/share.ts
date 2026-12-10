// Texto para compartir el resultado del reto diario: solo cuadritos verdes y rojos,
// sin ningún texto de pregunta ni respuesta (sin spoilers).

export type ShareAnswer = { position: number; is_correct: boolean };

export function shareSquares(answered: ShareAnswer[], total: number): string {
  const byPosition = new Map(answered.map((a) => [a.position, a.is_correct]));
  let squares = "";
  for (let position = 1; position <= total; position++) {
    // Una pregunta sin resolver no debería llegar acá; si llega, cuenta como fallada.
    squares += byPosition.get(position) === true ? "🟩" : "🟥";
  }
  return squares;
}

// «10 de diciembre de 2026» a partir de un aaaa-mm-dd, sin pasar por la zona
// horaria del aparato (el día del juego es el que manda).
export function formatDay(day: string): string {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(day);
  if (!match) return day;
  const date = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  return new Intl.DateTimeFormat("es-CO", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(date);
}

export function buildShareText({
  day,
  answered,
  total,
  url,
}: {
  day: string;
  answered: ShareAnswer[];
  total: number;
  url: string;
}): string {
  const correct = answered.filter((a) => a.is_correct).length;
  return [
    `Estúpido Nerd TCG · Reto diario`,
    `${formatDay(day)} · ${correct}/${total}`,
    shareSquares(answered, total),
    url,
  ].join("\n");
}
