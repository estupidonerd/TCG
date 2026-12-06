import "server-only";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";

export const USERS_PAGE_SIZE = 25;
const SEARCH_MAX = 200;

// Un usuario tal como lo devuelve admin_list_users. Incluye el correo: este
// tipo y esta función son SOLO para el panel de admin (nunca para pantallas del
// jugador).
export type AdminUser = {
  id: string;
  display_name: string | null;
  player_code: string | null;
  email: string; // vacío si el método de acceso no compartió un correo
  providers: string[];
  created_at: string;
  last_sign_in_at: string | null;
  distinct_cards: number;
  total_copies: number;
  is_admin: boolean;
  banned_until: string | null;
  is_banned: boolean;
};

export type AdminUsersPage = { users: AdminUser[]; total: number };

// Verifica is_admin ANTES de llamar a la función de la base (que además solo
// puede ejecutar service_role): una acción de servidor es un endpoint propio y
// no alcanza con que la página esté detrás del layout del admin.
export async function listUsers(search: string, page: number): Promise<AdminUsersPage> {
  await requireAdmin();

  const term = search.trim().slice(0, SEARCH_MAX);
  const safePage = Number.isInteger(page) && page >= 1 ? page : 1;

  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_list_users", {
    p_search: term || null,
    p_limit: USERS_PAGE_SIZE,
    p_offset: (safePage - 1) * USERS_PAGE_SIZE,
  });
  if (error) throw new Error(error.message);

  const rows = (data ?? []) as (Omit<AdminUser, "distinct_cards" | "total_copies"> & {
    distinct_cards: number | string;
    total_copies: number | string;
    total_count: number | string;
  })[];

  return {
    users: rows.map((row) => ({
      id: row.id,
      display_name: row.display_name,
      player_code: row.player_code,
      email: row.email ?? "",
      providers: row.providers ?? [],
      created_at: row.created_at,
      last_sign_in_at: row.last_sign_in_at,
      distinct_cards: Number(row.distinct_cards),
      total_copies: Number(row.total_copies),
      is_admin: row.is_admin,
      banned_until: row.banned_until,
      is_banned: row.is_banned,
    })),
    total: rows.length ? Number(rows[0].total_count) : 0,
  };
}
