// «Elegir 1 de 3»: la carta extra la sortea draw_bonus_card, con las mismas reglas que open_pack_for_user (que no la
// puede usar para una sola carta). Las reglas viven por eso en dos sitios: estas pruebas leen las migraciones y avisan
// cuando se separan.
import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";

const MIGRATIONS = new URL("../../supabase/migrations/", import.meta.url);

// El cuerpo de la ÚLTIMA definición de una función, sin comentarios y con los espacios juntos.
function lastBody(name: string): string {
  const pattern = new RegExp(`create (?:or replace )?function public\\.${name}\\s*\\([\\s\\S]*?\\bas\\s+(\\$[a-z_]*\\$)([\\s\\S]*?)\\1`, "gi");
  let body = "";
  for (const file of readdirSync(MIGRATIONS).filter((f) => f.endsWith(".sql")).sort()) {
    for (const match of readFileSync(new URL(file, MIGRATIONS), "utf8").matchAll(pattern)) body = match[2];
  }
  assert.notEqual(body, "", `No se encontró la función ${name}`);
  return body.replace(/--.*$/gm, "").replace(/\s+/g, " ").trim();
}

const pack = lastBody("open_pack_for_user");
const bonus = lastBody("draw_bonus_card");

const draws = (body: string) =>
  [...body.matchAll(/select c\.id into v_card_id from public\.cards c where (.*?) order by (.*?) limit 1;/g)].map((m) => ({
    where: m[1],
    order: m[2],
  }));

test("si open_pack_for_user cambia, hay que revisar draw_bonus_card", () => {
  assert.equal(
    createHash("md5").update(pack).digest("hex"),
    "01f6d32ac1e3de8ba104d081f117c04f",
    "open_pack_for_user cambió. Revisa si la carta extra (draw_bonus_card) debe cambiar igual y después actualiza este código.",
  );
});

test("la carta extra sale con el mismo filtro y el mismo orden que las del sobre", () => {
  const [main, anyRarity, safety, ...more] = draws(pack);
  assert.equal(more.length, 0);
  assert.ok(main && anyRarity && safety);
  const [bonusMain, bonusSafety, ...bonusMore] = draws(bonus);
  assert.equal(bonusMore.length, 0);
  assert.deepEqual(bonusMain, main);
  assert.deepEqual(bonusSafety, safety);
  // La cuenta de «rarezas con cartas» usa el mismo filtro que el sorteo.
  assert.ok(bonus.includes(main.where.replace("c.rarity = v_rarity", "c.rarity = w.key::public.card_rarity")));
});

test("usa los mismos pesos de variante y la misma carta de la semana", () => {
  const settings = /select coalesce\(variant_draw_weight.*?where week_start = public\.game_week_start\(public\.game_day\(\)\);/;
  assert.ok(settings.test(pack));
  assert.equal(bonus.match(settings)?.[0], pack.match(settings)?.[0]);
});

test("la carta extra llega a la pantalla con los mismos datos que las demás", () => {
  const keys = (body: string) => [...(body.match(/jsonb_build_object\( 'card_id'.*?\) into/)?.[0] ?? "").matchAll(/'([a-z_0-9]+)',/g)].map((m) => m[1]);
  assert.ok(keys(pack).length > 10);
  assert.deepEqual(keys(bonus), keys(pack));
  for (const call of ["public.increase_user_card(", "public.evaluate_collection_medals("]) assert.ok(bonus.includes(call), call);
});

test("las probabilidades de la carta extra suman 100: 84, 10, 5 y 1", () => {
  const weights = JSON.parse(bonus.match(/'(\{"comun"[^']*\})'::jsonb/)?.[1] ?? "{}") as Record<string, number>;
  assert.deepEqual(weights, { comun: 84, rara: 10, epica: 5, legendaria: 1 });
});
