"use server";

import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";

// El buscador de jugadores del admin (sobres automáticos y regalos). Incluye el correo: solo para pantallas de admin.
export type PlayerOption = { id: string; name: string | null; code: string | null; email: string; banned: boolean };

export async function searchPlayers(term: string): Promise<{ ok: true; players: PlayerOption[] } | { ok: false; error: string }> {
  await requireAdmin();
  const search = term.trim().slice(0, 200);
  if (search.length < 2) return { ok: true, players: [] };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_list_users", { p_search: search, p_limit: 8, p_offset: 0 });
  if (error) return { ok: false, error: "No se pudo buscar. Intenta de nuevo." };
  const rows = (data ?? []) as {
    id: string;
    display_name: string | null;
    player_code: string | null;
    email: string | null;
    is_banned: boolean | null;
  }[];
  return {
    ok: true,
    players: rows
      // Sin código no hay perfil: es una cuenta a medio borrar y no puede recibir nada.
      .filter((u) => u.player_code)
      .map((u) => ({ id: u.id, name: u.display_name, code: u.player_code, email: u.email ?? "", banned: Boolean(u.is_banned) })),
  };
}
