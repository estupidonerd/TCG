import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { contrast, isSilhouette, levelNumber, markColor, markShare, medalNameText, mixOklab, PALETTE, tintIntensity, titleColor, titleFrame } from "./tint.ts";
import { groupByFamily } from "./families.ts";
import type { PlayerMedal } from "./types.ts";

describe("tint", () => {
  it("la paleta del cálculo es la de globals.css", () => {
    const css = readFileSync("app/globals.css", "utf8");
    for (const [name, hex] of Object.entries(PALETTE)) {
      const variable = name === "acierto" ? "--acierto" : `--marca-${name}`;
      assert.match(css, new RegExp(`${variable}: ${hex};`, "i"), variable);
    }
  });

  it("sin título no hay color: ni fondo, ni borde, ni tinte", () => {
    for (const tint of [{ color_token: "sin_tinte" }, { color_token: "auto" }, null, {}]) {
      assert.equal(titleColor(tint), null);
      assert.equal(titleFrame(tint), null);
    }
  });

  it("la silueta es solo para «Sin tinte»", () => {
    assert.equal(isSilhouette({ color_token: "sin_tinte" }), true);
    for (const tint of [{ color_token: "auto" }, { color_token: "noche" }, { color_token: "amarillo" }, null, {}]) {
      assert.equal(isSilhouette(tint), false);
    }
  });

  it("el fondo lleva 30 % del color sobre la superficie y el borde el color completo", () => {
    assert.deepEqual(titleFrame({ color_token: "amarillo", intensity: 100 }), {
      backgroundColor: "color-mix(in oklab, var(--marca-amarillo) 30%, var(--medal-tile))",
      borderColor: "var(--marca-amarillo)",
    });
    assert.match(titleFrame({ color_token: "acierto", intensity: 50 })!.backgroundColor, / 15%, var\(--medal-tile\)/);
  });

  it("el ícono usa el color exacto y un hex inválido no se pinta", () => {
    assert.equal(titleColor({ color_token: "violeta" }), "var(--marca-violeta)");
    assert.equal(titleColor({ color_token: "noche" }), "var(--marca-noche)");
    assert.equal(titleColor({ color_token: "custom", color_hex: "#12ab9F" }), "#12ab9F");
    assert.equal(titleColor({ color_token: "custom", color_hex: "red); url(x" }), null);
    assert.equal(tintIntensity({ intensity: 60 }), 60);
    assert.equal(tintIntensity({ intensity: 400 }), 100);
  });

  it("en la chapa, Automático y Noche van blancas", () => {
    for (const color_token of ["auto", "noche", "sin_tinte"]) assert.equal(markColor({ color_token }), "var(--marca-claro)");
  });

  it("solo el violeta necesita aclararse, y queda por encima de 3 a 1", () => {
    for (const color_token of ["rojo", "amarillo", "acierto"]) assert.doesNotMatch(markColor({ color_token }), /color-mix/);
    assert.ok(contrast(PALETTE.violeta, PALETTE.noche) < 3);
    assert.equal(markShare(PALETTE.violeta), 60);
    assert.equal(markColor({ color_token: "violeta" }), "color-mix(in oklab, var(--marca-violeta) 60%, var(--marca-claro))");
    assert.ok(contrast(mixOklab(PALETTE.violeta, PALETTE.claro, 60), PALETTE.noche) >= 3);
  });

  it("un personalizado muy oscuro se aclara hasta pasar de 3 a 1", () => {
    const share = markShare("#000000");
    assert.ok(share < 60);
    assert.ok(contrast(mixOklab("#000000", PALETTE.claro, share), PALETTE.noche) >= 3);
  });

  it("el número del nombre no se separa de la última palabra", () => {
    assert.equal(medalNameText("Gran Forjador II"), "Gran Forjador\u00a0II");
    assert.equal(medalNameText("Gran artista"), "Gran artista");
  });

  it("el primer nivel de un grupo no lleva número", () => {
    assert.deepEqual([1, 2, 3, 4, 9, 14].map(levelNumber), ["", "II", "III", "IV", "IX", "XIV"]);
    assert.equal(levelNumber(undefined), "");
  });
});

const medal = (id: string, family_id: string | null, level_order: number, group_number = 1, is_featured = false) =>
  ({ id, family_id, level_order, group_number, is_featured }) as PlayerMedal;
const shown = (medals: PlayerMedal[]) => groupByFamily(medals).map((g) => [g.top.id, g.earlier.map((m) => m.id)]);

// Uno, Uno II, Gran, Gran II, Maestro, Estúpido, Estúpido II (el jugador no ganó Experto).
const escalera = (featured = "") =>
  ([["uno", 1, 1], ["uno2", 2, 2], ["gran", 3, 1], ["gran2", 4, 2], ["maestro", 6, 1], ["estupido", 7, 1], ["estupido2", 8, 2]] as const).map(
    ([id, order, group]) => medal(id, "f", order, group, id === featured),
  );

describe("groupByFamily", () => {
  it("una ficha por familia, con el nivel más alto arriba", () => {
    assert.deepEqual(shown([medal("a1", "a", 1), medal("b1", "b", 1), medal("a2", "a", 2, 2)]), [["a2", []], ["b1", []]]);
  });

  it("el historial tiene una fila por título, con su nivel más alto, sin repetir el de la ficha", () => {
    assert.deepEqual(shown(escalera()), [["estupido2", ["maestro", "gran2", "uno2"]]]);
  });

  it("un nivel bajo destacado se queda visible, en su lugar", () => {
    assert.deepEqual(shown(escalera("gran")), [["estupido2", ["maestro", "gran2", "gran", "uno2"]]]);
    assert.deepEqual(shown(escalera("estupido")), [["estupido2", ["estupido", "maestro", "gran2", "uno2"]]]);
  });

  it("destacar un nivel que ya se listaba no lo repite", () => {
    assert.deepEqual(shown(escalera("maestro")), [["estupido2", ["maestro", "gran2", "uno2"]]]);
    assert.deepEqual(shown(escalera("estupido2")), [["estupido2", ["maestro", "gran2", "uno2"]]]);
  });

  it("si le falta el primer nivel de un título, cuenta igual como un solo grupo", () => {
    assert.deepEqual(shown([medal("gran2", "f", 4, 2), medal("gran3", "f", 5, 3), medal("maestro", "f", 6, 1)]), [["maestro", ["gran3"]]]);
  });

  it("una medalla sin familia es su propia ficha", () => {
    assert.equal(groupByFamily([medal("x", null, 1), medal("y", null, 1)]).length, 2);
  });
});
