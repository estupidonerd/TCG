import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { bannerColors, BRAND_STYLE_COLUMNS, emptyBrand, isHexColor, parseBrand } from "./brand.ts";

test("por defecto: rojo de la marca en los dos temas y «Pintar en oscuro» encendido", () => {
  for (const brand of [emptyBrand(), parseBrand(null), parseBrand({}), parseBrand({ home_banner_text: "  " })]) {
    assert.equal(brand.logo_horizontal_paint_dark, true);
    assert.equal(brand.logo_vertical_paint_dark, true);
    assert.equal(brand.home_icon_paint_dark, true);
    assert.equal(brand.home_banner_dark_distinct, false);
    assert.equal(brand.home_banner_text, null);
    assert.deepEqual(bannerColors(brand), { light: null, dark: null });
  }
});

test("un interruptor solo se apaga con un false de verdad", () => {
  const off = parseBrand({ logo_horizontal_paint_dark: false, logo_vertical_paint_dark: false, home_icon_paint_dark: false });
  assert.deepEqual([off.logo_horizontal_paint_dark, off.logo_vertical_paint_dark, off.home_icon_paint_dark], [false, false, false]);
  assert.equal(parseBrand({ home_icon_paint_dark: null }).home_icon_paint_dark, true);
  assert.equal(parseBrand({ home_banner_dark_distinct: "true" }).home_banner_dark_distinct, false);
});

test("solo vale un color #RRGGBB", () => {
  for (const good of ["#FF3333", "#000000", "#eaeff4", "#AbCdEf"]) assert.equal(isHexColor(good), true, good);
  for (const bad of ["red", "#FFF", "#GGGGGG", "#1234567", "#12345", "", " #123456", "#123456 ", "123456", "rgb(0,0,0)", "#123456;x:y", null, undefined, 5]) {
    assert.equal(isHexColor(bad), false, String(bad));
  }
  const brand = parseBrand({ home_banner_color: "url(x)", home_banner_color_dark: "#12", home_banner_dark_distinct: true });
  assert.deepEqual([brand.home_banner_color, brand.home_banner_color_dark], [null, null]);
});

test("en oscuro se usa el color de claro, salvo interruptor encendido y color elegido", () => {
  const colors = (distinct: boolean, dark: string | null, light: string | null = "#112233") =>
    bannerColors({ home_banner_color: light, home_banner_dark_distinct: distinct, home_banner_color_dark: dark });
  assert.deepEqual(colors(false, "#445566"), { light: "#112233", dark: "#112233" });
  assert.deepEqual(colors(true, null), { light: "#112233", dark: "#112233" });
  assert.deepEqual(colors(true, "#445566"), { light: "#112233", dark: "#445566" });
  assert.deepEqual(colors(true, "#445566", null), { light: null, dark: "#445566" });
  assert.deepEqual(colors(false, null, null), { light: null, dark: null });
});

test("la migración crea las mismas columnas que se leen, con los interruptores en su valor por defecto", () => {
  const sql = readFileSync("supabase/migrations/20261130000000_home_brand_style.sql", "utf8");
  for (const column of BRAND_STYLE_COLUMNS.split(", ")) assert.match(sql, new RegExp(`add column ${column} `), column);
  assert.equal(sql.match(/paint_dark boolean not null default true/g)?.length, 3);
  assert.match(sql, /home_banner_dark_distinct boolean not null default false/);
});
