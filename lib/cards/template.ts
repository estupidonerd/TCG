// Plantilla de la carta: dónde van los íconos de Género y Rasgo, el Poder y el Puntaje.
// Regla pura, sin React ni Supabase: la usan por igual la app del jugador, la impresión,
// el formulario del admin y las pruebas.
//
// Cada uno de esos 4 elementos se ubica por su CENTRO con x e y de -100 a 100: 0,0 es el centro
// de la carta, x positivo a la derecha, y positivo hacia arriba y +-100 son los bordes (la escala
// es por eje: 100 en x es medio ancho y 100 en y es media altura).
//
// El formato anterior guardaba, por elemento, offset_x/offset_y desde una esquina (género arriba-
// izquierda, rasgo abajo-derecha, poder arriba-derecha, puntaje abajo-izquierda). No hay migración:
// normalizeCardTemplate convierte ese formato al leerlo, con los tamaños de la misma plantilla, y
// al guardar se escribe el formato nuevo.

import type { CardTemplate, CardTemplateCenter } from "../supabase/types.ts";

// La carta es 5:7: 1% del alto mide 1,4 veces lo que mide 1% del ancho.
export const CARD_RATIO = 1.4;

export const COORD_MIN = -100;
export const COORD_MAX = 100;

export type PositionKey = "icono_genero" | "icono_rasgo" | "poder" | "score";
export const POSITION_KEYS: readonly PositionKey[] = ["icono_genero", "icono_rasgo", "poder", "score"];

// Lo que puede venir de la base: el formato nuevo (x, y), el viejo (offset_x, offset_y), o nada.
type PositionInput = { x?: unknown; y?: unknown; offset_x?: unknown; offset_y?: unknown } | null;

export type CardTemplateInput = {
  marco_url?: string | null;
  zona_nombre?: Partial<CardTemplate["zona_nombre"]> | null;
  "tamaño_iconos"?: number;
  "tamaño_poder"?: number;
  "tamaño_score"?: number;
  "altura_poder_score"?: number;
  icono_genero?: PositionInput;
  icono_rasgo?: PositionInput;
  poder?: PositionInput;
  score?: PositionInput;
  credito?: Partial<CardTemplate["credito"]> | null;
};

// Valores por defecto de lo que no es posición (los de siempre) y, en el formato viejo, de los
// offsets (4, 4 en los cuatro). Los centros por defecto salen de convertir esos offsets.
const DEFAULT_SIZES = {
  "tamaño_iconos": 12,
  "tamaño_poder": 9,
  "tamaño_score": 9,
  "altura_poder_score": 100,
};
const DEFAULT_LEGACY_OFFSET = 4;

const isNum = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);

// Tamaños con los que se convierte un offset viejo (todos de la misma plantilla).
export type ConversionSizes = {
  // Lado del ícono, en % del ancho de la carta.
  icono: number;
  // Tamaño del número (Poder o Puntaje), en cqw = % del ancho de la carta. Con line-height 1 es
  // también su alto antes de estirarlo.
  texto: number;
  // Estiramiento vertical de Poder y Puntaje: 1 = normal.
  altura: number;
};

// Convierte el offset viejo (ox, oy: % del ancho / % del alto desde la esquina de anclaje) al
// centro nuevo. Las fórmulas están en unidades de ancho: la carta mide 100 de ancho y 140 de alto.
export function legacyToCenter(
  key: PositionKey,
  ox: number,
  oy: number,
  sizes: ConversionSizes,
): CardTemplateCenter {
  const { icono: s, texto: t, altura: k } = sizes;
  switch (key) {
    case "icono_genero":
      return { x: 2 * ox + s - 100, y: 100 - 2 * oy - s / CARD_RATIO };
    case "icono_rasgo":
      return { x: 100 - 2 * ox - s, y: -100 + 2 * oy + s / CARD_RATIO };
    case "poder":
      return { x: 100 - 2 * ox, y: 100 - 2 * oy - (k * t) / CARD_RATIO };
    case "score":
      return { x: 2 * ox - 100, y: -100 + 2 * oy + (k * t) / CARD_RATIO };
  }
}

function readPosition(
  key: PositionKey,
  raw: PositionInput | undefined,
  sizes: ConversionSizes,
): CardTemplateCenter {
  if (raw && isNum(raw.x) && isNum(raw.y)) return { x: raw.x, y: raw.y };
  if (raw && isNum(raw.offset_x) && isNum(raw.offset_y)) {
    return legacyToCenter(key, raw.offset_x, raw.offset_y, sizes);
  }
  return legacyToCenter(key, DEFAULT_LEGACY_OFFSET, DEFAULT_LEGACY_OFFSET, sizes);
}

const numOr = (v: unknown, fallback: number): number => (isNum(v) ? v : fallback);

// Plantilla completa y con el formato nuevo a partir de lo que haya guardado (formato nuevo, viejo,
// mezcla o nada). Lo que falta toma su valor por defecto, campo por campo.
export function normalizeCardTemplate(raw: CardTemplateInput | null | undefined): CardTemplate {
  const r = raw ?? {};
  const sizes = {
    "tamaño_iconos": numOr(r["tamaño_iconos"], DEFAULT_SIZES["tamaño_iconos"]),
    "tamaño_poder": numOr(r["tamaño_poder"], DEFAULT_SIZES["tamaño_poder"]),
    "tamaño_score": numOr(r["tamaño_score"], DEFAULT_SIZES["tamaño_score"]),
    "altura_poder_score": numOr(r["altura_poder_score"], DEFAULT_SIZES["altura_poder_score"]),
  };
  const altura = sizes["altura_poder_score"] / 100;
  const z = r.zona_nombre ?? {};
  const c = r.credito ?? {};

  return {
    marco_url: r.marco_url ?? null,
    zona_nombre: {
      x: numOr(z.x, 10),
      y: numOr(z.y, 4),
      ancho: numOr(z.ancho, 80),
      alto: numOr(z.alto, 14),
      angulo: numOr(z.angulo, 0),
    },
    ...sizes,
    icono_genero: readPosition("icono_genero", r.icono_genero, { icono: sizes["tamaño_iconos"], texto: 0, altura: 1 }),
    icono_rasgo: readPosition("icono_rasgo", r.icono_rasgo, { icono: sizes["tamaño_iconos"], texto: 0, altura: 1 }),
    poder: readPosition("poder", r.poder, { icono: 0, texto: sizes["tamaño_poder"], altura }),
    score: readPosition("score", r.score, { icono: 0, texto: sizes["tamaño_score"], altura }),
    credito: {
      offset_y: numOr(c.offset_y, 2),
      "tamaño": numOr(c["tamaño"], 4),
    },
  };
}

// Plantilla de una instalación nueva: lo que sale de leer una plantilla vacía.
export const DEFAULT_CARD_TEMPLATE: CardTemplate = normalizeCardTemplate(null);

// left/top (en %) del punto donde va el CENTRO del elemento. Quien lo dibuja le suma
// transform: translate(-50%, -50%) para que ese punto sea su centro.
export function centerPosition(pos: CardTemplateCenter): { left: string; top: string } {
  return { left: `${50 + pos.x / 2}%`, top: `${50 - pos.y / 2}%` };
}

// Lee una coordenada del formulario: número finito entre -100 y 100, guardado con 4 decimales.
export function parseCoord(value: unknown, name: string): number {
  if (typeof value !== "string" || value.trim() === "") {
    throw new Error(`${name}: tiene que ser un número.`);
  }
  const n = Number(value);
  if (!Number.isFinite(n)) throw new Error(`${name}: tiene que ser un número.`);
  if (n < COORD_MIN || n > COORD_MAX) {
    throw new Error(`${name}: tiene que estar entre ${COORD_MIN} y ${COORD_MAX}.`);
  }
  const rounded = Math.round(n * 10000) / 10000;
  return Object.is(rounded, -0) ? 0 : rounded;
}
