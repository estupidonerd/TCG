// Crear una carta: subir las imágenes, insertar la fila y, si el insert falla, borrar lo subido. La usan
// createCard (el formulario, que después redirige) y createCardFromRow (la tabla de subida en masa, que
// devuelve el resultado). Nunca lanza: devuelve ok o el motivo.

import { PRINT_MAX_BYTES, SCREEN_MAX_BYTES, type CardValues } from "./card-fields.ts";
import {
  hasNewFile,
  pathFromPublicUrl,
  removeFromStorage,
  uploadIfPresent,
  type CardAdmin,
} from "./card-storage.ts";

export const SLUG_TAKEN_MESSAGE = "Ese slug ya existe en el catálogo.";
export const REFERENCE_MISSING_MESSAGE =
  "La expansión, el Género, el Rasgo o la carta base elegidos ya no existen.";

export type CreateCardResult =
  | { ok: true; id: string; alreadyExisted: boolean }
  | { ok: false; error: string };

type DbError = { message: string; code?: string; details?: string | null };

// Mensaje claro para los errores de la base que el admin puede arreglar; el resto pasa tal cual.
export function friendlyDbMessage(error: DbError): string {
  const text = `${error.message} ${error.details ?? ""}`;
  if (error.code === "23505" && /slug/i.test(text)) return SLUG_TAKEN_MESSAGE;
  if (error.code === "23503") return REFERENCE_MISSING_MESSAGE;
  return error.message;
}

export async function createCardCore(
  admin: CardAdmin,
  input: {
    // La tabla manda un id por fila (crypto.randomUUID): así un reintento no crea la carta dos veces.
    id: string;
    fields: CardValues;
    imageFile: FormDataEntryValue | null;
    printFile?: FormDataEntryValue | null;
  },
): Promise<CreateCardResult> {
  const { id, fields } = input;
  if (!hasNewFile(input.imageFile)) {
    return { ok: false, error: "La imagen web es obligatoria." };
  }

  // Las dos subidas corren juntas, pero se esperan las dos: si una falla, lo que la otra subió se borra (antes
  // quedaba suelto).
  const [image, print] = await Promise.allSettled([
    uploadIfPresent(admin, "card-images", `${id}/image-front`, input.imageFile, SCREEN_MAX_BYTES),
    uploadIfPresent(admin, "card-print", `${id}/print-front`, input.printFile ?? null, PRINT_MAX_BYTES),
  ]);
  const imageFront = image.status === "fulfilled" ? image.value : undefined;
  const printFront = print.status === "fulfilled" ? print.value : undefined;

  const rejected = image.status === "rejected" ? image.reason : print.status === "rejected" ? print.reason : null;
  if (rejected) {
    await removeFromStorage(admin, "card-images", [pathFromPublicUrl(imageFront)]);
    await removeFromStorage(admin, "card-print", [printFront]);
    return { ok: false, error: rejected instanceof Error ? rejected.message : String(rejected) };
  }

  const { error } = await admin.from("cards").insert({
    id,
    ...fields,
    image_front_url: imageFront ?? null,
    print_front_url: printFront ?? null,
  });
  if (!error) return { ok: true, id, alreadyExisted: false };

  // Una clave repetida puede ser que ESTA misma carta ya se creó (un reintento tras un corte de red, o un
  // doble envío): en ese caso es éxito, y no se borra nada, porque los archivos son los de la carta creada.
  if (error.code === "23505") {
    const existing = await admin.from("cards").select("id").eq("id", id).maybeSingle();
    if (existing.error) return { ok: false, error: friendlyDbMessage(error) };
    if (existing.data) return { ok: true, id, alreadyExisted: true };
  }

  // La carta no se creó: no dejes los archivos recién subidos sin dueño.
  await removeFromStorage(admin, "card-images", [pathFromPublicUrl(imageFront)]);
  await removeFromStorage(admin, "card-print", [printFront]);
  return { ok: false, error: friendlyDbMessage(error) };
}
