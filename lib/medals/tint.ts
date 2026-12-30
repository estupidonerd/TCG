// El color de las medallas (1.3.C). La base guarda un TOKEN de la paleta (nunca el valor), así que un cambio de la paleta
// se ve en las medallas; solo el color personalizado guarda su hex.
//   El color de un título va en el FONDO (mezclado con --medal-tile, claro en los dos temas) y en el borde. En /medallas y en la
//   animación además tiñe el ícono; en los íconos pequeños no. «Sin tinte» y «Automático» no dan color: «Automático» es
//   solo para las marcas.
//   La marca va sobre la chapa oscura: en «Automático» o «Noche» es blanca, y un color que no llegue a 3 a 1 contra la
//   chapa (hoy, el violeta) se aclara mezclándolo con --marca-claro, como el violeta del modo oscuro.

export type MedalTint = { color_token?: string | null; color_hex?: string | null; intensity?: number | null };

// Espejo de las variables de app/globals.css (tint.test.ts comprueba que sigan iguales). Solo sirve para calcular el
// contraste: lo que se pinta sale de las variables CSS.
export const PALETTE = {
  violeta: "#8100cc",
  rojo: "#ff3333",
  amarillo: "#f2d80a",
  noche: "#000021",
  claro: "#eaeff4",
  acierto: "#00d664",
} as const;

const VARS: Record<string, string> = {
  violeta: "var(--marca-violeta)",
  rojo: "var(--marca-rojo)",
  amarillo: "var(--marca-amarillo)",
  acierto: "var(--acierto)",
};

const HEX_RE = /^#[0-9a-f]{6}$/i;
export const MARK_MIN_CONTRAST = 3;

// El color de un título, o null si no lleva: «Sin tinte», y «Automático», que es solo para las marcas.
export function titleColor(tint: MedalTint | null | undefined): string | null {
  const token = tint?.color_token;
  if (!token || token === "sin_tinte" || token === "auto") return null;
  if (token === "noche") return "var(--marca-noche)";
  if (token === "custom") return tint?.color_hex && HEX_RE.test(tint.color_hex) ? tint.color_hex : null;
  return VARS[token] ?? null;
}

// «Sin tinte» solo lo puede tener el título base («Sin título», y por tanto las medallas de un solo nivel): su ícono se
// dibuja como silueta plana del color del texto del tema, con la transparencia del archivo como molde.
export function isSilhouette(tint: MedalTint | null | undefined): boolean {
  return tint?.color_token === "sin_tinte";
}

export function tintIntensity(tint: MedalTint | null | undefined): number {
  const n = tint?.intensity;
  return typeof n === "number" && n >= 0 && n <= 100 ? n : 100;
}

// Cuánto color lleva el fondo con la intensidad en 100. La intensidad del título escala este porcentaje.
export const BACKGROUND_SHARE = 30;

// El fondo pastel y el borde de un ícono con título, o null si no lleva color (entonces se ve como sin título). El fondo
// se mezcla con --medal-tile, que es claro en los dos temas: los íconos (y el tinte «multiplicar») son para fondo claro.
export function titleFrame(tint: MedalTint | null | undefined): { backgroundColor: string; borderColor: string } | null {
  const color = titleColor(tint);
  if (!color) return null;
  const share = Math.round((BACKGROUND_SHARE * tintIntensity(tint)) / 100);
  return { backgroundColor: `color-mix(in oklab, ${color} ${share}%, var(--medal-tile))`, borderColor: color };
}

type Triple = [number, number, number];

const toLinear = (c: number) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
const fromLinear = (c: number) => (c <= 0.0031308 ? c * 12.92 : 1.055 * c ** (1 / 2.4) - 0.055);
const linearOf = (hex: string): Triple => [1, 3, 5].map((i) => toLinear(parseInt(hex.slice(i, i + 2), 16) / 255)) as Triple;
const luminance = ([r, g, b]: Triple) => 0.2126 * r + 0.7152 * g + 0.0722 * b;

function toOklab([r, g, b]: Triple): Triple {
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [
    0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
  ];
}

function fromOklab([L, a, b]: Triple): Triple {
  const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
  const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
  const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
  const clamp = (v: number) => Math.min(1, Math.max(0, v));
  return [
    clamp(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    clamp(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    clamp(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s),
  ];
}

// color-mix(in oklab, a p%, b), como lo calcula el navegador.
export function mixOklab(a: string, b: string, p: number): string {
  const x = toOklab(linearOf(a));
  const y = toOklab(linearOf(b));
  const mixed = x.map((v, i) => v * (p / 100) + y[i] * (1 - p / 100)) as Triple;
  return `#${fromOklab(mixed)
    .map((v) => Math.round(fromLinear(v) * 255).toString(16).padStart(2, "0"))
    .join("")}`;
}

export function contrast(a: string, b: string): number {
  const [hi, lo] = [luminance(linearOf(a)), luminance(linearOf(b))].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

// Qué parte del color original queda en la marca (100 = el color exacto). Empieza por la mezcla del violeta del modo
// oscuro (60 %) y sigue aclarando si aún no alcanza.
export function markShare(hex: string): number {
  if (contrast(hex, PALETTE.noche) >= MARK_MIN_CONTRAST) return 100;
  return [60, 50, 40, 30, 20, 10].find((p) => contrast(mixOklab(hex, PALETTE.claro, p), PALETTE.noche) >= MARK_MIN_CONTRAST) ?? 0;
}

// El color de la marca sobre la chapa oscura.
export function markColor(tint: MedalTint | null | undefined): string {
  const token = tint?.color_token;
  let hex: string | null = null;
  let css: string | null = null;
  if (token === "custom") {
    hex = tint?.color_hex && HEX_RE.test(tint.color_hex) ? tint.color_hex : null;
    css = hex;
  } else if (token && token in VARS) {
    hex = PALETTE[token as keyof typeof PALETTE];
    css = VARS[token];
  }
  if (!hex || !css) return "var(--marca-claro)";
  const share = markShare(hex);
  if (share === 100) return css;
  return `color-mix(in oklab, ${css} ${share}%, var(--marca-claro))`;
}

const ROMAN: [number, string][] = [
  [100, "C"], [90, "XC"], [50, "L"], [40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"],
];

// El nombre con el número pegado a la palabra anterior, para que un «II» no quede solo en otra línea.
export function medalNameText(name: string): string {
  return name.replace(/ ([IVXLC]+)$/, "\u00a0$1");
}

// El número de un nivel dentro de su grupo. El primero no lleva número.
export function levelNumber(group: number | null | undefined): string {
  if (!group || group < 2) return "";
  let rest = Math.min(Math.floor(group), 399);
  let out = "";
  for (const [value, symbol] of ROMAN) {
    while (rest >= value) {
      out += symbol;
      rest -= value;
    }
  }
  return out;
}
