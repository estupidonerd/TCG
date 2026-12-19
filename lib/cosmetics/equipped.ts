// De lo que devuelve get_my_cosmetics() a lo que pintan las pantallas, y dónde NO se pinta el mat. Todo puro para
// poder probarlo.
import { NO_COSMETICS, type EquippedCosmetics, type MyCosmetics } from "./types.ts";

// Sin datos (sin sesión, la consulta falló o los cosméticos están apagados) todo es Base: lo oficial de siempre.
export function equippedFrom(my: MyCosmetics | null | undefined): EquippedCosmetics {
  if (!my || !my.enabled) return NO_COSMETICS;
  return {
    coverUrl: my.equipped.skin?.cover_url ?? null,
    matUrl: my.equipped.skin?.mat_url ?? null,
    backUrl: my.equipped.back?.back_url ?? null,
  };
}

// El mat es solo de las pantallas del jugador: nunca en /admin ni en /imprimir.
const NO_MAT_PREFIXES = ["/admin", "/imprimir"];

export function isMatExcluded(pathname: string | null | undefined): boolean {
  if (!pathname) return false;
  return NO_MAT_PREFIXES.some((p) => pathname === p || pathname.startsWith(`${p}/`));
}

// ¿Hay algo que personalizar? (la sección «Personalizar» de Ajustes solo sale con algo que elegir).
export function hasAnythingToPersonalize(my: MyCosmetics | null | undefined): boolean {
  return !!my && my.enabled && (my.has_skin || my.has_back);
}
