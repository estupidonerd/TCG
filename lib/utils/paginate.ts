// Supabase corta cada consulta en 1.000 filas. Trae todas las páginas, de a `pageSize`, hasta que una venga
// incompleta. `fetchPage` debe ordenar de forma estable (por ejemplo por nombre y luego por id).
export async function fetchAllPages<T>(
  fetchPage: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: { message: string } | null }>,
  pageSize = 1000,
): Promise<T[]> {
  const all: T[] = [];
  for (let from = 0; ; from += pageSize) {
    const { data, error } = await fetchPage(from, from + pageSize - 1);
    if (error) throw new Error(error.message);
    const rows = data ?? [];
    all.push(...rows);
    if (rows.length < pageSize) return all;
  }
}
