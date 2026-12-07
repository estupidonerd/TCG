// Supabase (PostgREST) devuelve como máximo 1000 filas por consulta. Esto pide
// página tras página con range() hasta agotar los resultados. La consulta debe
// tener un orden estable (por ejemplo created_at más id) para no saltarse ni
// repetir filas entre páginas.
export const SUPABASE_PAGE_SIZE = 1000;

export async function fetchAllPages<T>(
  fetchPage: (
    from: number,
    to: number,
  ) => PromiseLike<{ data: T[] | null; error: { message: string } | null }>,
  pageSize: number = SUPABASE_PAGE_SIZE,
): Promise<T[]> {
  const rows: T[] = [];
  for (let from = 0; ; from += pageSize) {
    const { data, error } = await fetchPage(from, from + pageSize - 1);
    if (error) throw new Error(error.message);
    const page = data ?? [];
    rows.push(...page);
    if (page.length < pageSize) return rows;
  }
}
