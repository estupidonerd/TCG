// La sección «Personalizar» de Ajustes: qué está elegido, si hay algo por guardar y cómo se ve. Todo puro para poder
// probarlo (el componente solo dibuja y llama a equip_cosmetics).
import type { MyCosmetics, PlayerCosmetic } from "./types.ts";

export type Selection = { skinId: string | null; backId: string | null };

export function selectionFrom(my: Pick<MyCosmetics, "equipped">): Selection {
  return { skinId: my.equipped.skin?.id ?? null, backId: my.equipped.back?.id ?? null };
}

export function isDirty(a: Selection, b: Selection): boolean {
  return a.skinId !== b.skinId || a.backId !== b.backId;
}

// Lo que se ve en la vista previa con lo elegido (todavía sin guardar). Elegir una skin sin mat deja la vista sin mat,
// y al revés; elegir Base quita todo.
export function previewOf(selection: Selection, owned: PlayerCosmetic[]) {
  const skin = owned.find((c) => c.id === selection.skinId && c.kind === "skin") ?? null;
  const back = owned.find((c) => c.id === selection.backId && c.kind === "back") ?? null;
  return { coverUrl: skin?.cover_url ?? null, matUrl: skin?.mat_url ?? null, backUrl: back?.back_url ?? null };
}

// La imagen chica de un cosmético en su selector.
export function thumbOf(c: PlayerCosmetic): string | null {
  return c.preview_url ?? c.back_url ?? c.cover_url ?? c.mat_url ?? null;
}

const PASS_THROUGH = [
  "Los cosméticos están apagados por ahora.",
  "No tienes esa skin.",
  "No tienes ese dorso.",
  "Ese cosmético no es una skin.",
  "Ese cosmético no es un dorso.",
  "Necesitas iniciar sesión.",
];

export function equipErrorText(message: string | null | undefined): string {
  const text = message ?? "";
  return PASS_THROUGH.find((p) => text.includes(p)) ?? "No se pudo guardar. Intenta de nuevo.";
}
