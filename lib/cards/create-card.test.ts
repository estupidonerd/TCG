import assert from "node:assert/strict";
import test from "node:test";
import { validateCardFields, type CardValues } from "./card-fields.ts";
import type { CardAdmin } from "./card-storage.ts";
import { createCardCore, REFERENCE_MISSING_MESSAGE, SLUG_TAKEN_MESSAGE } from "./create-card.ts";

const fieldsOk = (): CardValues => {
  const r = validateCardFields({
    name: "Luz", slug: "", set_id: "s", description: "", rarity: "comun", artist: "", is_active: true,
    is_fandom: false, released_at: "", sort_order: "0", genre_id: "g", trait_id: "t", power: "3", score: "",
    use_card_name_as_display: true, display_line_1: "", display_line_2: "", display_line_3: "", chapter_info: "",
    apply_art_template: true, name_shadow_intensity: "50", name_font_size: "10", name_line_height: "110",
    variant_of: "", is_secret: false,
  });
  assert.ok(r.ok);
  return r.values;
};

type Calls = {
  uploads: string[];
  removed: Record<string, string[][]>;
  inserts: Record<string, unknown>[];
};

// Un Storage y una tabla falsos que guardan lo que se les pide.
function fakeAdmin(opts: {
  uploadFails?: (bucket: string, path: string) => string | null;
  insertError?: { message: string; code?: string; details?: string | null } | null;
  existingId?: boolean;
  existingCheckFails?: boolean;
}): { admin: CardAdmin; calls: Calls } {
  const calls: Calls = { uploads: [], removed: {}, inserts: [] };
  const admin: CardAdmin = {
    storage: {
      from: (bucket) => ({
        upload: async (path) => {
          const fail = opts.uploadFails?.(bucket, path) ?? null;
          if (fail) return { error: { message: fail } };
          calls.uploads.push(`${bucket}:${path}`);
          return { error: null };
        },
        remove: async (paths) => {
          (calls.removed[bucket] ??= []).push(paths);
          return { error: null };
        },
        getPublicUrl: (path) => ({ data: { publicUrl: `https://x.test/storage/v1/object/public/${bucket}/${path}` } }),
      }),
    },
    from: () => ({
      insert: async (row) => {
        calls.inserts.push(row);
        return { error: opts.insertError ?? null };
      },
      select: () => ({
        eq: () => ({
          maybeSingle: async () =>
            opts.existingCheckFails
              ? { data: null, error: { message: "boom" } }
              : { data: opts.existingId ? { id: "x" } : null, error: null },
        }),
      }),
    }),
  };
  return { admin, calls };
}

const img = (type = "image/png", size = 10) => new File([new Uint8Array(size)], "a", { type });
const ID = "44444444-4444-4444-8444-444444444444";

test("crea la carta: sube la imagen web, inserta con el id dado y sin archivo de impresión", async () => {
  const { admin, calls } = fakeAdmin({});
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img(), printFile: null });
  assert.deepEqual(r, { ok: true, id: ID, alreadyExisted: false });
  assert.deepEqual(calls.uploads, [`card-images:${ID}/image-front.png`]);
  const row = calls.inserts[0];
  assert.equal(row.id, ID);
  assert.equal(row.print_front_url, null);
  assert.equal(row.is_active, true);
  assert.equal(row.name, "Luz");
  assert.match(String(row.image_front_url), new RegExp(`card-images/${ID}/image-front\\.png\\?v=\\d+`));
  assert.deepEqual(calls.removed, {});
});

test("sin imagen devuelve el error sin subir ni insertar nada", async () => {
  const { admin, calls } = fakeAdmin({});
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: null });
  assert.deepEqual(r, { ok: false, error: "La imagen web es obligatoria." });
  assert.deepEqual(calls.uploads, []);
  assert.deepEqual(calls.inserts, []);
});

test("si falla el insert, devuelve el error (sin lanzar) y borra lo subido", async () => {
  const { admin, calls } = fakeAdmin({ insertError: { message: "fallo raro", code: "XX000" } });
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img(), printFile: img() });
  assert.deepEqual(r, { ok: false, error: "fallo raro" });
  assert.deepEqual(calls.removed["card-images"], [[`${ID}/image-front.png`]]);
  assert.deepEqual(calls.removed["card-print"], [[`${ID}/print-front.png`]]);
});

test("slug repetido en la base: mensaje claro y sin archivos huérfanos", async () => {
  const { admin, calls } = fakeAdmin({
    insertError: {
      message: 'duplicate key value violates unique constraint "cards_slug_key"',
      code: "23505",
      details: "Key (slug)=(luz) already exists.",
    },
  });
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img() });
  assert.deepEqual(r, { ok: false, error: SLUG_TAKEN_MESSAGE });
  assert.deepEqual(calls.removed["card-images"], [[`${ID}/image-front.png`]]);
});

test("clave primaria repetida con la carta ya creada: es éxito y no se borra nada", async () => {
  const { admin, calls } = fakeAdmin({
    insertError: { message: 'duplicate key value violates unique constraint "cards_pkey"', code: "23505" },
    existingId: true,
  });
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img() });
  assert.deepEqual(r, { ok: true, id: ID, alreadyExisted: true });
  assert.deepEqual(calls.removed, {});
});

test("si no se puede comprobar si la carta ya existía, no se borra nada (mejor un archivo suelto que perder uno)", async () => {
  const { admin, calls } = fakeAdmin({
    insertError: { message: "duplicate", code: "23505", details: "Key (slug)=(luz)" },
    existingCheckFails: true,
  });
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img() });
  assert.equal(r.ok, false);
  assert.deepEqual(calls.removed, {});
});

test("referencia que ya no existe (expansión, género, rasgo o base)", async () => {
  const { admin } = fakeAdmin({ insertError: { message: "violates foreign key constraint", code: "23503" } });
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img() });
  assert.deepEqual(r, { ok: false, error: REFERENCE_MISSING_MESSAGE });
});

test("falla la subida de la imagen: error sin lanzar y sin insertar", async () => {
  const { admin, calls } = fakeAdmin({ uploadFails: (b) => (b === "card-images" ? "sin espacio" : null) });
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img() });
  assert.deepEqual(r, { ok: false, error: "Error subiendo imagen: sin espacio" });
  assert.deepEqual(calls.inserts, []);
});

test("falla la SEGUNDA subida: la primera se borra (antes quedaba huérfana)", async () => {
  const { admin, calls } = fakeAdmin({ uploadFails: (b) => (b === "card-print" ? "corte" : null) });
  const r = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img(), printFile: img() });
  assert.deepEqual(r, { ok: false, error: "Error subiendo imagen: corte" });
  assert.deepEqual(calls.removed["card-images"], [[`${ID}/image-front.png`]]);
  assert.deepEqual(calls.inserts, []);
});

test("formato o tamaño de imagen inválidos: error sin lanzar", async () => {
  const { admin } = fakeAdmin({});
  const gif = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img("image/gif") });
  assert.deepEqual(gif, { ok: false, error: "Formato de imagen no soportado: image/gif." });
  const grande = await createCardCore(admin, { id: ID, fields: fieldsOk(), imageFile: img("image/png", 8 * 1024 * 1024 + 1) });
  assert.deepEqual(grande, { ok: false, error: "La imagen supera el tamaño máximo permitido (8MB)." });
});
