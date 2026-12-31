// La sombra del nombre en la hoja de impresión. En pantalla es difuminada («0 1px 3px»), y esa, al guardar el PDF,
// sale como un rectángulo negro. Aquí se imita el halo con copias SIN difuminar en ocho direcciones y tres radios,
// cada vez más tenues: así el nombre se separa del arte igual que en pantalla.
const DIRECTIONS = [[1, 0], [0.71, 0.71], [0, 1], [-0.71, 0.71], [-1, 0], [-0.71, -0.71], [0, -1], [0.71, -0.71]] as const;

// [radio en % del ancho de la carta, qué parte de la intensidad de la sombra]
const RINGS = [[0.3, 0.2], [0.65, 0.1], [1, 0.055]] as const;

// Hacia abajo, como el 1px de la sombra de pantalla (en % del ancho de la carta).
const DROP = 0.35;

const round = (n: number) => Math.round(n * 1000) / 1000;

export function printNameShadow(alpha: number): string {
  if (!(alpha > 0)) return "none";
  return RINGS.flatMap(([radius, share]) =>
    DIRECTIONS.map(([x, y]) => `${round(x * radius)}cqw ${round(y * radius + DROP)}cqw 0 rgba(0,0,0,${round(alpha * share)})`),
  ).join(", ");
}
