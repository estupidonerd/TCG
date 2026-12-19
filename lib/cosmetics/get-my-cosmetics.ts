import "server-only";
import { cache } from "react";
import { createClient } from "@/lib/supabase/server";
import type { MyCosmetics } from "./types";

// Lo que el jugador tiene y tiene equipado (get_my_cosmetics). Se pide UNA sola vez por petición: el layout raíz la usa para
// el proveedor de lo equipado y para el atributo `data-mat` de <html>, y /ajustes para «Personalizar»; `cache` de React
// las junta en una sola consulta. Si falla (por ejemplo, una migración que aún no está en ese proyecto) devuelve null y
// todo queda en Base.
export const getMyCosmetics = cache(async (): Promise<MyCosmetics | null> => {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("get_my_cosmetics");
  return error ? null : ((data as MyCosmetics | null) ?? null);
});
