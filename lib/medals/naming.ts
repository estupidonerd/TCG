// La vista previa de los nombres de una familia en /admin/medallas. Es el espejo de medal_family_recompute (migración
// 20261115000000): quien manda es la base, que los recalcula al guardar. «[título] [familia] [número]»; dentro de cada
// grupo (desde un nivel que empieza un título hasta el siguiente que empieza otro) el primero va sin número.
import { levelNumber } from "./tint.ts";

export type DraftLevel = { key: string; value: number | null; starts_title_id: string | null; manual_name: string };
export type NamingTitle = { id: string; name: string; is_base: boolean };
export type NamedLevel = { key: string; name: string; group: number; title_id: string | null };

// hasValues: la regla de la familia tiene un campo por nivel; entonces los niveles se ordenan por él y los que todavía no
// tienen valor van al final.
export function previewNames(familyName: string, hasValues: boolean, levels: DraftLevel[], titles: NamingTitle[]): NamedLevel[] {
  const ordered = hasValues
    ? [...levels].sort((a, b) => (a.value ?? Number.POSITIVE_INFINITY) - (b.value ?? Number.POSITIVE_INFINITY))
    : levels;
  const base = titles.find((t) => t.is_base) ?? null;
  let title: NamingTitle | null = base;
  let group = 0;
  return ordered.map((level) => {
    const starts = level.starts_title_id ? (titles.find((t) => t.id === level.starts_title_id) ?? null) : null;
    if (starts) {
      title = starts;
      group = 0;
    }
    group += 1;
    const auto = [title && !title.is_base ? title.name : "", familyName.trim(), levelNumber(group)].filter(Boolean).join(" ");
    return { key: level.key, name: level.manual_name.trim() || auto, group, title_id: title?.id ?? null };
  });
}
