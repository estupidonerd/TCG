import { test } from "node:test";
import assert from "node:assert/strict";
import { tintJobs, tintKey } from "./tint-jobs.ts";

const template = { marco_url: "marco.png" };
const genre = (frame: string | null, icon: string | null = "#000000") => ({
  color_hex: icon, icon_url: "genero.png", frame_recolor: frame !== null, frame_color_hex: frame,
});
const card = (over: object = {}) => ({ applyArtTemplate: true, cardSet: null, genre: genre("#CF3327"), trait: { icon_url: "rasgo.png" }, ...over });
const keys = (cards: ReturnType<typeof card>[]) => tintJobs(cards as never, template).map((j) => tintKey(j.url, j.color)).sort();

test("una carta teñida pide el marco y los dos íconos", () => {
  assert.deepEqual(keys([card()]), ["#000000|genero.png", "#000000|rasgo.png", "#cf3327|marco.png"]);
});

test("muchas cartas iguales se tiñen una sola vez", () => {
  assert.equal(keys(Array.from({ length: 30 }, () => card())).length, 3);
});

test("cada color de marco es una combinación aparte", () => {
  const jobs = keys([card(), card({ genre: genre("#1f1b1d") })]);
  assert.equal(jobs.filter((k) => k.endsWith("marco.png")).length, 2);
});

test("sin color de marco solo se tiñen los íconos", () => {
  assert.deepEqual(keys([card({ genre: genre(null) })]), ["#000000|genero.png", "#000000|rasgo.png"]);
});

test("un marco propio de la expansión no se tiñe y sus íconos usan el color de la expansión", () => {
  const cardSet = { frame_mode: "own", frame_color_hex: null, frame_url: "propio.png", icon_color_hex: "#ffffff" };
  assert.deepEqual(keys([card({ cardSet })]), ["#ffffff|genero.png", "#ffffff|rasgo.png"]);
});

test("el arte que ya trae todo, o sin plantilla, no pide nada", () => {
  assert.deepEqual(keys([card({ applyArtTemplate: false })]), []);
  assert.deepEqual(tintJobs([card()] as never, null), []);
});
