import assert from "node:assert/strict";
import test from "node:test";
import { SAMPLE_CARD_COLUMNS, toSampleCard } from "./sample-cards.ts";
import type { Genre, Trait } from "../supabase/types.ts";

const genre = { id: "g1", color_hex: "#8100cc", icon_url: "g.png", frame_recolor: true, frame_color_hex: "#ff3333" } as unknown as Genre;
const trait = { id: "t1", color_hex: null, icon_url: "t.png" } as unknown as Trait;
const row = {
  id: "c1", set_id: "s1", name: "Luz", image_front_url: "x.png", power: 5, score: null,
  use_card_name_as_display: true, display_line_1: null, display_line_2: null, display_line_3: null,
  chapter_info: "Cap", artist: "Ana", genre_id: "g1", trait_id: "t1", apply_art_template: true,
  name_shadow_intensity: 50, name_font_size: 10, name_line_height: 110,
};
const frames = { s1: { frame_mode: "none", frame_color_hex: null, frame_url: null, icon_color_hex: null } as never };

test("la carta de ejemplo trae su género, rasgo y el marco de su expansión", () => {
  const c = toSampleCard(row, new Map([["g1", genre]]), new Map([["t1", trait]]), frames);
  assert.equal(c.id, "c1");
  assert.equal(c.name, "Luz");
  assert.equal(c.genreId, "g1");
  assert.equal(c.traitId, "t1");
  assert.equal(c.genre, genre);
  assert.equal(c.trait, trait);
  assert.equal(c.cardSet?.frame_mode, "none");
  assert.equal(c.power, 5);
  assert.equal(c.score, null);
});

test("sin género, rasgo ni marco de expansión quedan en null", () => {
  const c = toSampleCard({ ...row, genre_id: null, trait_id: "no-existe", set_id: "otra" }, new Map(), new Map(), {});
  assert.equal(c.genre, null);
  assert.equal(c.trait, null);
  assert.equal(c.genreId, null);
  assert.equal(c.cardSet, null);
});

test("las columnas que se piden son las que usa la carta", () => {
  for (const col of Object.keys(row)) {
    assert.ok(SAMPLE_CARD_COLUMNS.split(", ").includes(col), col);
  }
});
