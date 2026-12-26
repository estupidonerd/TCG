// Sobres automáticos (20261113000000_auto_packs): lo que devuelve get_my_pack_schedules y los textos de la sección
// «Tus sobres». Puro (sin React ni red) para poder probarlo.
import type { PackSkin } from "../supabase/types";

export type PackSchedule = {
  id: string;
  pack_type_name: string;
  // La imagen propia del tipo de sobre (nula = la genérica, que resuelve usePackImage).
  pack_image_url: string | null;
  skin: PackSkin;
  stored_count: number;
  cadence: "monthly" | "every_days";
  day_of_month: number | null;
  every_days: number | null;
  // Nulos si la programación está pausada o su regla apagada: no hay próximo sobre.
  next_due_at: string | null;
  next_due_day: string | null;
  days_left: number | null;
};

// «Elegir 1 de 3»: lo único que sabe el navegador de una oferta. Cuál es el bueno no sale de la base.
export type PackOffer = { id: string; pack_image_url: string | null; skin: PackSkin };

// Lo que devuelve get_pack_offer: {"offer": null} si ese sobre se abre como siempre.
export function readPackOffer(data: unknown): PackOffer | null {
  const offer = (data as { offer?: PackOffer | null } | null)?.offer;
  return offer && typeof offer.id === "string" ? offer : null;
}

export function hasReadyPack(schedules: PackSchedule[] | null | undefined): boolean {
  return (schedules ?? []).some((s) => s.stored_count > 0);
}

export function readyPacksText(count: number): string {
  return count === 1 ? "Tienes 1 sobre listo" : `Tienes ${count} sobres listos`;
}

// El día llega ya calculado en la zona horaria del juego («2027-01-15»): se escribe tal cual, sin convertirlo a la
// zona del navegador.
function dayLabel(day: string): string {
  const [year, month, date] = day.split("-").map(Number);
  return new Intl.DateTimeFormat("es-CO", { day: "numeric", month: "long", timeZone: "UTC" }).format(
    new Date(Date.UTC(year, month - 1, date)),
  );
}

export function nextPackText(schedule: Pick<PackSchedule, "cadence" | "next_due_day" | "days_left">): string | null {
  const { cadence, next_due_day: day, days_left: left } = schedule;
  if (!day || left === null) return null;
  if (cadence === "monthly") return `Tu próximo sobre llega el ${dayLabel(day)}`;
  if (left <= 0) return "Tu próximo sobre llega hoy";
  if (left === 1) return "Tu próximo sobre llega mañana";
  return `Tu próximo sobre llega en ${left} días`;
}

// La única línea de fecha de «Tus sobres»: la más cercana entre todas las programaciones (tengan o no sobres listos),
// escrita según la cadencia de esa. Las pausadas no tienen fecha.
export function nearestNextText(schedules: PackSchedule[]): string | null {
  const dated = schedules
    .filter((s) => s.next_due_at !== null)
    .sort((a, b) => Date.parse(a.next_due_at as string) - Date.parse(b.next_due_at as string));
  return dated.length > 0 ? nextPackText(dated[0]) : null;
}
