import "server-only";
import { createAdminClient } from "@/lib/supabase/admin";

export type DeleteSource = "player" | "admin";

export type DeleteAccountOutcome =
  | { ok: true }
  // "database": no se borró nada (la función de la base es todo o nada).
  // "auth": la base ya quedó limpia, pero falta borrar el usuario de Auth;
  //         se puede reintentar sin problema (la función no falla con una
  //         cuenta a medio borrar).
  | { ok: false; stage: "database" | "auth"; message: string };

// Archivos de Storage por usuario. Hoy no hay ninguno: los avatares son URLs
// de Google, Discord o Twitch y los buckets solo guardan arte del juego. Si
// algún día se suben archivos por usuario, se agregan aquí (bucket y carpeta)
// y se borran antes de Auth.
const USER_STORAGE_FOLDERS: { bucket: string; folder: (userId: string) => string }[] = [];

// Único camino para borrar una cuenta (lo usan el jugador y el admin):
// 1) delete_user_account en la base (todo o nada), 2) sus archivos de Storage,
// 3) el usuario de Auth, solo si lo anterior salió bien.
export async function deleteAccountEverywhere(
  userId: string,
  source: DeleteSource,
): Promise<DeleteAccountOutcome> {
  const admin = createAdminClient();

  const { error: dbError } = await admin.rpc("delete_user_account", {
    p_user_id: userId,
    p_source: source,
  });
  if (dbError) return { ok: false, stage: "database", message: dbError.message };

  for (const { bucket, folder } of USER_STORAGE_FOLDERS) {
    const prefix = folder(userId);
    const { data: files } = await admin.storage.from(bucket).list(prefix, { limit: 1000 });
    const paths = (files ?? []).map((f) => `${prefix}/${f.name}`);
    if (paths.length > 0) await admin.storage.from(bucket).remove(paths);
  }

  const { error: authError } = await admin.auth.admin.deleteUser(userId);
  if (authError) return { ok: false, stage: "auth", message: authError.message };

  return { ok: true };
}
