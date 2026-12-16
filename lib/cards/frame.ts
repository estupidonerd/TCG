// Qué marco lleva una carta. Regla pura, sin React ni Supabase: la usan por igual la app del jugador, la
// impresión y las vistas previas del admin.

export const FRAME_MODES = ["generic", "color", "own", "none"] as const;
export type FrameMode = (typeof FRAME_MODES)[number];

// Lo que aporta el género de la carta (genres.frame_recolor / genres.frame_color_hex).
export type GenreFrame = {
  frame_recolor: boolean;
  frame_color_hex: string | null;
};

// Lo que aporta la expansión de la carta (card_sets.frame_*).
export type SetFrame = {
  frame_mode: FrameMode;
  frame_color_hex: string | null;
  frame_url: string | null;
  // Color de los íconos, el Poder y el Puntaje en las cartas de la expansión. null = el del género.
  icon_color_hex: string | null;
  // Solo en el cliente: todavía se está averiguando de qué expansión es la carta.
  pending?: boolean;
};

export type CardFrame =
  | { kind: "none" }
  // Imagen propia de la expansión, tal cual.
  | { kind: "own"; url: string }
  // Marco genérico del juego; con color se recolorea, con null se dibuja tal cual.
  | { kind: "generic"; url: string; color: string | null };

const HEX = /^#[0-9a-fA-F]{6}$/;

export function validHex(value: unknown): string | null {
  return typeof value === "string" && HEX.test(value) ? value : null;
}

// Los campos llegan opcionales a propósito: una fila leída antes de correr la migración (o después del
// rollback) no los trae, y en ese caso el resultado tiene que ser el marco de siempre.
export function resolveCardFrame(
  template: { marco_url: string | null } | null | undefined,
  genre: Partial<GenreFrame> | null | undefined,
  cardSet: Partial<SetFrame> | null | undefined,
): CardFrame {
  const mode = cardSet?.frame_mode;

  if (mode === "none") return { kind: "none" };
  if (mode === "own" && cardSet?.frame_url) return { kind: "own", url: cardSet.frame_url };

  const url = template?.marco_url;
  if (!url) return { kind: "none" };

  if (mode === "color") {
    const color = validHex(cardSet?.frame_color_hex);
    if (color) return { kind: "generic", url, color };
  }

  // 'generic', y también a donde caen 'own' sin imagen y 'color' sin color.
  return { kind: "generic", url, color: genre?.frame_recolor === true ? validHex(genre.frame_color_hex) : null };
}

// De qué color van el ícono de género, el de rasgo, el Poder y el Puntaje: el del género de la carta, salvo
// que su expansión esté en 'color', 'own' o 'none' y además tenga un color de íconos.
export function resolveIconColor(
  genre: { color_hex: string | null } | null | undefined,
  cardSet: Partial<SetFrame> | null | undefined,
): string | null {
  if (cardSet?.pending) return null;
  if (cardSet?.frame_mode === "color" || cardSet?.frame_mode === "own" || cardSet?.frame_mode === "none") {
    const color = validHex(cardSet.icon_color_hex);
    if (color) return color;
  }
  return genre?.color_hex ?? null;
}

// Expansiones que se salen del marco de siempre, por id. Una expansión en modo 'generic' no entra: para la
// regla de arriba es lo mismo que no tener expansión, y así un mapa vacío significa «no hay nada que buscar».
export type SetFrames = Record<string, SetFrame>;

export function indexSetFrames(rows: unknown): SetFrames {
  const frames: SetFrames = {};
  if (!Array.isArray(rows)) return frames;
  for (const row of rows as (Partial<SetFrame> & { id?: unknown })[]) {
    const mode = row?.frame_mode;
    if (typeof row?.id !== "string" || (mode !== "color" && mode !== "own" && mode !== "none")) continue;
    frames[row.id] = {
      frame_mode: mode,
      frame_color_hex: row.frame_color_hex ?? null,
      frame_url: row.frame_url ?? null,
      icon_color_hex: row.icon_color_hex ?? null,
    };
  }
  return frames;
}

export function setFrameFor(frames: SetFrames, setId: string | null | undefined): SetFrame | null {
  return (setId && frames[setId]) || null;
}
