// Dónde aparece cada aviso (punto rojo o contador): pestaña, sección, tarjeta del Home, menú de celular y avatar.
// Puro, para poder probarlo entero.
import type { NavSection, SectionId, TabId } from "./sections.ts";

export type Notices = {
  sobres: boolean; // hay sobres automáticos listos
  diario: boolean; // el reto de hoy sin completar
  semanal: boolean; // la carta de la semana sin revelar
  temporada: boolean; // novedades de la temporada
  ofertas: number; // ofertas de intercambio pendientes
  regalos: number; // regalos sin abrir en el Buzón
};

export const NO_NOTICES: Notices = { sobres: false, diario: false, semanal: false, temporada: false, ofertas: 0, regalos: 0 };

// Cada valor es el texto que oye un lector de pantalla; si no está la clave, no hay punto.
export type NoticePlacement = {
  tabs: Partial<Record<TabId, string>>;
  // La sección y su tarjeta del Home muestran el mismo punto.
  sections: Partial<Record<SectionId, string>>;
  menu: string | null; // el botón del menú de celular
  avatar: string | null; // el avatar (su contenido con avisos es el Buzón)
  // Las pestañas y entradas que además llevan número.
  counts: { intercambios: number; buzon: number };
};

export function offersText(n: number): string {
  return n === 1 ? "1 oferta pendiente" : `${n} ofertas pendientes`;
}

export function giftsText(n: number): string {
  return n === 1 ? "1 regalo sin abrir" : `${n} regalos sin abrir`;
}

function tabTexts(n: Notices): Partial<Record<TabId, string>> {
  return {
    ...(n.sobres ? { sobres: "Tienes sobres listos para abrir" } : {}),
    ...(n.diario ? { diario: "Tienes el reto de hoy sin completar" } : {}),
    ...(n.semanal ? { semanal: "Tienes la carta de la semana por revelar" } : {}),
    ...(n.temporada ? { temporada: "Tienes novedades de la temporada" } : {}),
    ...(n.ofertas > 0 ? { intercambios: offersText(n.ofertas) } : {}),
  };
}

export function placeNotices(notices: Notices, sections: NavSection[]): NoticePlacement {
  const texts = tabTexts(notices);
  const tabs: NoticePlacement["tabs"] = {};
  const bySection: NoticePlacement["sections"] = {};

  for (const section of sections) {
    const own = section.tabs.flatMap((tab) => {
      const text = texts[tab.id];
      if (!text) return [];
      tabs[tab.id] = text;
      return [text];
    });
    if (own.length > 0) bySection[section.id] = own.join(". ");
  }

  const inMenu = sections.flatMap((s) => bySection[s.id] ?? []);
  return {
    tabs,
    sections: bySection,
    menu: inMenu.length > 0 ? inMenu.join(". ") : null,
    avatar: notices.regalos > 0 ? giftsText(notices.regalos) : null,
    counts: { intercambios: tabs.intercambios ? notices.ofertas : 0, buzon: notices.regalos },
  };
}
