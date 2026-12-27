// Las cuatro secciones del jugador y sus pestañas, en su orden. De aquí salen la barra, el menú de celular, las
// subpestañas, las tarjetas del Home y los puntos rojos. Puro, para poder probarlo.
import { arcadePath, PATHS } from "./routes.ts";
import { CHALLENGE_TABS, type ChallengeSlot, type ChallengesConfig } from "../challenges/types.ts";

export type SectionId = "coleccion" | "arcade" | "mercado" | "taller";

export type TabId =
  | "cartas" | "sobres" | "mazos" | "imprimir"
  | "diario" | "semanal" | "ciclo" | "temporada"
  | "tienda" | "intercambios" | "amigos"
  | "forja" | "estilos";

// activeOn: prefijos de otras rutas donde la pestaña también cuenta como activa (crear un mazo, por ejemplo).
export type NavTab = { id: TabId; label: string; href: string; activeOn?: string[] };
// href: a dónde lleva tocar la sección (siempre su primera pestaña).
export type NavSection = { id: SectionId; label: string; href: string; tabs: NavTab[] };

// Las pestañas de Arcade que el admin enciende y apaga, con su identificador aquí.
const ARCADE_SLOTS: readonly { slot: ChallengeSlot; id: TabId }[] = [
  { slot: "daily", id: "diario" },
  { slot: "weekly", id: "semanal" },
  { slot: "cycle", id: "ciclo" },
  { slot: "season", id: "temporada" },
];

// Rutas que resaltan cada sección, aunque no sean de una pestaña concreta (el detalle de una carta, por ejemplo).
const SECTION_PREFIXES: Record<SectionId, string[]> = {
  coleccion: [PATHS.coleccion, PATHS.sobres, PATHS.mazos, PATHS.imprimir],
  arcade: [arcadePath()],
  mercado: ["/mercado", PATHS.intercambios, PATHS.amigos],
  taller: ["/taller"],
};

// Sin nombre (no se pudo leer la configuración) no se muestra nada de lo que configura el admin.
function isOn(config: ChallengesConfig, slot: ChallengeSlot): boolean {
  return config.label.trim() !== "" && config.enabled[slot];
}

export function arcadeTabs(config: ChallengesConfig): NavTab[] {
  return ARCADE_SLOTS.filter((t) => isOn(config, t.slot)).map((t) => {
    const tab = CHALLENGE_TABS.find((c) => c.slot === t.slot)!;
    return { id: t.id, label: tab.label, href: arcadePath(tab.path) };
  });
}

function section(id: SectionId, label: string, tabs: NavTab[]): NavSection[] {
  return tabs.length === 0 ? [] : [{ id, label, href: tabs[0].href, tabs }];
}

export function buildSections(config: ChallengesConfig): NavSection[] {
  return [
    ...section("coleccion", "Colección", [
      { id: "cartas", label: "Mis cartas", href: PATHS.coleccion },
      { id: "sobres", label: "Mis sobres", href: PATHS.sobres },
      { id: "mazos", label: "Mazos", href: PATHS.mazos, activeOn: [`${PATHS.mazos}/`] },
      { id: "imprimir", label: "Imprimir", href: PATHS.imprimir },
    ]),
    ...section("arcade", config.label.trim(), arcadeTabs(config)),
    ...section("mercado", "Mercado", [
      ...(isOn(config, "shop") ? [{ id: "tienda" as const, label: "Tienda", href: PATHS.tienda }] : []),
      { id: "intercambios", label: "Intercambios", href: PATHS.intercambios, activeOn: [`${PATHS.intercambios}/`] },
      { id: "amigos", label: "Amigos", href: PATHS.amigos },
    ]),
    ...section("taller", "Taller", [
      ...(isOn(config, "forge") ? [{ id: "forja" as const, label: "Forja", href: PATHS.forja }] : []),
      { id: "estilos", label: "Estilos", href: PATHS.estilos },
    ]),
  ];
}

// A dónde va quien abre una pestaña que el admin tiene apagada: la primera de la misma sección. Null = no hay a dónde
// (es un 404), como cuando no se pudo leer la configuración.
export function fallbackFor(slot: ChallengeSlot, config: ChallengesConfig): string | null {
  if (config.label.trim() === "") return null;
  if (slot === "shop") return PATHS.intercambios;
  if (slot === "forge") return PATHS.estilos;
  return arcadeTabs(config)[0]?.href ?? null;
}

export function isTabActive(tab: Pick<NavTab, "href" | "activeOn">, pathname: string): boolean {
  return pathname === tab.href || (tab.activeOn ?? []).some((prefix) => pathname.startsWith(prefix));
}

export function activeSectionId(pathname: string): SectionId | null {
  const ids = Object.keys(SECTION_PREFIXES) as SectionId[];
  return ids.find((id) => SECTION_PREFIXES[id].some((p) => pathname === p || pathname.startsWith(`${p}/`))) ?? null;
}
