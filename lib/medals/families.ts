import type { PlayerMedal } from "./types";

// En /medallas cada familia es UNA ficha: el nivel más alto que el jugador tiene. Debajo va el historial, con una fila por
// TÍTULO: el nivel más alto que alcanzó dentro de cada uno, sin repetir el título de la ficha grande. Los niveles bajos
// siguen ganados, solo no se listan; la excepción es el que esté destacado, que se queda visible para poder quitarlo.
// Solo recibe medallas ganadas, así que nada de lo que no ganó puede aparecer.
export type MedalGroup = { key: string; top: PlayerMedal; earlier: PlayerMedal[] };

// Los niveles de un mismo título van seguidos: su posición en la familia menos su número dentro del grupo es la misma.
const titleKey = (m: PlayerMedal) => (m.level_order ?? 1) - (m.group_number ?? 1);

// Las fichas salen en el orden en que llega la primera medalla de cada familia (la base las manda de la más nueva a la
// más vieja). Una medalla sin familia es su propia ficha.
export function groupByFamily(medals: PlayerMedal[]): MedalGroup[] {
  const groups = new Map<string, PlayerMedal[]>();
  for (const medal of medals) {
    const key = medal.family_id ?? medal.id;
    const list = groups.get(key);
    if (list) list.push(medal);
    else groups.set(key, [medal]);
  }
  return Array.from(groups, ([key, list]) => {
    const [top, ...rest] = [...list].sort((a, b) => (b.level_order ?? 1) - (a.level_order ?? 1));
    const listed = new Set([titleKey(top)]);
    const earlier = rest.filter((medal) => {
      const first = !listed.has(titleKey(medal));
      listed.add(titleKey(medal));
      return first || medal.is_featured;
    });
    return { key, top, earlier };
  });
}
