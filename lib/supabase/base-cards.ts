import type { createClient } from "./server";
import type { BaseCardOption } from "./types";
import { fetchAllPages } from "../utils/paginate";

type Supabase = Awaited<ReturnType<typeof createClient>>;

const BASE_COLUMNS =
  "id, name, description, chapter_info, genre_id, trait_id, power, score, set_id, sort_order, released_at";

// Las cartas que se pueden elegir como base de una variante, todas (Supabase corta cada consulta en 1.000 filas,
// así que se piden por páginas). Con excludeId deja fuera esa carta: una carta no puede ser variante de sí misma.
export async function loadBaseCardOptions(supabase: Supabase, excludeId?: string): Promise<BaseCardOption[]> {
  return fetchAllPages<BaseCardOption>(async (from, to) => {
    let query = supabase.from("cards").select(BASE_COLUMNS);
    if (excludeId) query = query.neq("id", excludeId);
    const { data, error } = await query.order("name").order("id").range(from, to);
    return { data: data as BaseCardOption[] | null, error };
  });
}

// Todos los slugs que ya existen, para avisar de repetidos antes de guardar.
export async function loadExistingSlugs(supabase: Supabase): Promise<string[]> {
  const rows = await fetchAllPages<{ slug: string }>(async (from, to) => {
    const { data, error } = await supabase.from("cards").select("slug").order("id").range(from, to);
    return { data: data as { slug: string }[] | null, error };
  });
  return rows.map((r) => r.slug);
}
