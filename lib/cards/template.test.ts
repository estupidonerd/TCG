import assert from "node:assert/strict";
import test from "node:test";
import {
  CARD_RATIO,
  DEFAULT_CARD_TEMPLATE,
  centerPosition,
  normalizeCardTemplate,
  parseCoord,
  POSITION_KEYS,
  type CardTemplateInput,
  type PositionKey,
} from "./template.ts";

// ---------------------------------------------------------------------------
// Modelo geométrico, escrito aparte de las fórmulas de conversión: calcula la caja que ocupa cada
// elemento en la carta aplicando las reglas de CSS tal como las usa el dibujo. Unidades: 1 = 1% del
// ANCHO de la carta. La carta mide 100 de ancho y 140 de alto (5:7). "% del alto" = 1,4 unidades.
// ---------------------------------------------------------------------------
const W = 100;
const H = 100 * CARD_RATIO;
type Box = { x0: number; x1: number; y0: number; y1: number };
const center = (b: Box) => ({ x: (b.x0 + b.x1) / 2, y: (b.y0 + b.y1) / 2 });
const near = (a: number, b: number, msg: string) =>
  assert.ok(Math.abs(a - b) < 1e-9, `${msg}: ${a} vs ${b}`);
function sameBox(a: Box, b: Box, msg: string) {
  near(a.x0, b.x0, `${msg} x0`);
  near(a.x1, b.x1, `${msg} x1`);
  near(a.y0, b.y0, `${msg} y0`);
  near(a.y1, b.y1, `${msg} y1`);
}
const pct = (s: string) => Number(s.replace("%", ""));

// Una caja de w x h con su esquina superior izquierda en (left, top), después de scaleY(k) con origen
// en (ox, oy) relativo a la caja, y de un desplazamiento horizontal/vertical dx, dy (translate).
function transformed(
  left: number,
  top: number,
  w: number,
  h: number,
  t: { dx: number; dy: number; k: number; originX: number; originY: number },
): Box {
  // Orden del CSS: translate(...) scaleY(k): primero se estira alrededor del origen y después se
  // traslada.
  const oy = top + t.originY;
  const y0 = oy + (top - oy) * t.k;
  const y1 = oy + (top + h - oy) * t.k;
  return { x0: left + t.dx, x1: left + w + t.dx, y0: y0 + t.dy, y1: y1 + t.dy };
}

// DIBUJO VIEJO. Ícono: cuadrado de `s` de ancho, anclado a una esquina con offsets en % del ancho (x)
// y del alto (y).
function oldIcon(key: "icono_genero" | "icono_rasgo", ox: number, oy: number, s: number): Box {
  if (key === "icono_genero") {
    // top: oy% del alto, left: ox% del ancho
    const left = ox;
    const top = (oy / 100) * H;
    return { x0: left, x1: left + s, y0: top, y1: top + s };
  }
  // bottom: oy% del alto, right: ox% del ancho
  const right = W - ox;
  const bottom = H - (oy / 100) * H;
  return { x0: right - s, x1: right, y0: bottom - s, y1: bottom };
}

// Poder/Puntaje viejos: caja de w (ancho del texto) x t (alto con line-height 1), con scaleY(k).
function oldPower(ox: number, oy: number, t: number, k: number, w: number): Box {
  // right: ox%, top: oy%; transform: translateX(50%) scaleY(k), origen arriba-derecha
  const left = W - ox - w;
  const top = (oy / 100) * H;
  return transformed(left, top, w, t, { dx: w / 2, dy: 0, k, originX: w, originY: 0 });
}
function oldScore(ox: number, oy: number, t: number, k: number, w: number): Box {
  // left: ox%, bottom: oy%; transform: translateX(-50%) scaleY(k), origen abajo-izquierda
  const left = ox;
  const top = H - (oy / 100) * H - t;
  return transformed(left, top, w, t, { dx: -w / 2, dy: 0, k, originX: 0, originY: t });
}

// DIBUJO NUEVO. left/top salen de centerPosition (lo que usa el componente); transform:
// translate(-50%,-50%) [scaleY(k)] con origen en el centro.
function newIcon(pos: { x: number; y: number }, s: number): Box {
  const left = (pct(centerPosition(pos).left) / 100) * W;
  const top = (pct(centerPosition(pos).top) / 100) * H;
  return transformed(left, top, s, s, { dx: -s / 2, dy: -s / 2, k: 1, originX: s / 2, originY: s / 2 });
}
function newText(pos: { x: number; y: number }, w: number, t: number, k: number): Box {
  const left = (pct(centerPosition(pos).left) / 100) * W;
  const top = (pct(centerPosition(pos).top) / 100) * H;
  return transformed(left, top, w, t, { dx: -w / 2, dy: -t / 2, k, originX: w / 2, originY: t / 2 });
}

// ---------------------------------------------------------------------------

const legacy = (extra: Partial<CardTemplateInput> = {}, o: Record<PositionKey, [number, number]>) =>
  ({
    marco_url: null,
    "tamaño_iconos": 12,
    "tamaño_poder": 9,
    "tamaño_score": 9,
    "altura_poder_score": 100,
    icono_genero: { offset_x: o.icono_genero[0], offset_y: o.icono_genero[1] },
    icono_rasgo: { offset_x: o.icono_rasgo[0], offset_y: o.icono_rasgo[1] },
    poder: { offset_x: o.poder[0], offset_y: o.poder[1] },
    score: { offset_x: o.score[0], offset_y: o.score[1] },
    ...extra,
  }) satisfies CardTemplateInput;

const OFFSETS = [
  { icono_genero: [4, 4], icono_rasgo: [4, 4], poder: [4, 4], score: [4, 4] },
  { icono_genero: [0, 0], icono_rasgo: [0, 0], poder: [0, 0], score: [0, 0] },
  { icono_genero: [20, -20], icono_rasgo: [-20, 20], poder: [-7.5, 13], score: [12.5, -3] },
  { icono_genero: [-3.5, 8], icono_rasgo: [6, -2.5], poder: [2, 2], score: [15, 15] },
] as Record<PositionKey, [number, number]>[];
const ICON_SIZES = [1, 6, 12, 25.5, 40];
const TEXT_SIZES = [1, 5, 9, 14.5, 30];
const HEIGHTS = [50, 75, 100, 130, 200];
// Ancho del texto: depende de los caracteres ("X", "1", "10", "9.9") y de la fuente; la conversión no
// puede depender de él.
const TEXT_WIDTHS = [2, 5, 9, 17.3];

test("plantilla vieja sin guardar: cada elemento ocupa la misma caja con el dibujo viejo y el nuevo", () => {
  let combinaciones = 0;
  for (const offs of OFFSETS) {
    for (const s of ICON_SIZES) {
      for (const t of TEXT_SIZES) {
        for (const alt of HEIGHTS) {
          const tpl = normalizeCardTemplate(
            legacy(
              { "tamaño_iconos": s, "tamaño_poder": t, "tamaño_score": t + 1, "altura_poder_score": alt },
              offs,
            ),
          );
          const k = alt / 100;
          const label = `offs=${JSON.stringify(offs)} s=${s} t=${t} alt=${alt}`;
          sameBox(
            newIcon(tpl.icono_genero, s),
            oldIcon("icono_genero", offs.icono_genero[0], offs.icono_genero[1], s),
            `género ${label}`,
          );
          sameBox(
            newIcon(tpl.icono_rasgo, s),
            oldIcon("icono_rasgo", offs.icono_rasgo[0], offs.icono_rasgo[1], s),
            `rasgo ${label}`,
          );
          for (const w of TEXT_WIDTHS) {
            sameBox(
              newText(tpl.poder, w, t, k),
              oldPower(offs.poder[0], offs.poder[1], t, k, w),
              `poder w=${w} ${label}`,
            );
            sameBox(
              newText(tpl.score, w, t + 1, k),
              oldScore(offs.score[0], offs.score[1], t + 1, k, w),
              `score w=${w} ${label}`,
            );
            combinaciones += 2;
          }
          combinaciones += 2;
        }
      }
    }
  }
  assert.ok(combinaciones >= 5000);
});

test("los valores por defecto salen de convertir los offsets 4, 4", () => {
  const t = DEFAULT_CARD_TEMPLATE;
  const approx = (a: number, b: number) => assert.ok(Math.abs(a - b) < 1e-3, `${a} vs ${b}`);
  approx(t.icono_genero.x, -80);
  approx(t.icono_genero.y, 83.4286);
  approx(t.icono_rasgo.x, 80);
  approx(t.icono_rasgo.y, -83.4286);
  approx(t.poder.x, 92);
  approx(t.poder.y, 85.5714);
  approx(t.score.x, -92);
  approx(t.score.y, -85.5714);
  assert.deepEqual(normalizeCardTemplate({}), t);
  assert.deepEqual(normalizeCardTemplate(null), t);
  assert.deepEqual(normalizeCardTemplate(undefined), t);
  assert.equal(t["tamaño_iconos"], 12);
  assert.equal(t["altura_poder_score"], 100);
  assert.deepEqual(t.zona_nombre, { x: 10, y: 4, ancho: 80, alto: 14, angulo: 0 });
  assert.deepEqual(t.credito, { offset_y: 2, "tamaño": 4 });
});

test("la plantilla vieja por defecto y la plantilla vacía dan lo mismo", () => {
  const vieja = legacy({}, OFFSETS[0]);
  assert.deepEqual(normalizeCardTemplate(vieja), DEFAULT_CARD_TEMPLATE);
});

test("el formato nuevo se respeta tal cual y no se vuelve a convertir", () => {
  const nuevo = {
    marco_url: "https://ejemplo.test/m.webp",
    zona_nombre: { x: 1, y: 2, ancho: 3, alto: 4, angulo: 5 },
    "tamaño_iconos": 20,
    "tamaño_poder": 10,
    "tamaño_score": 11,
    "altura_poder_score": 150,
    icono_genero: { x: -50, y: 60.25 },
    icono_rasgo: { x: 10, y: -20 },
    poder: { x: 0, y: 0 },
    score: { x: 100, y: -100 },
    credito: { offset_y: 3, "tamaño": 5 },
  };
  assert.deepEqual(normalizeCardTemplate(nuevo), nuevo);
  // Normalizar dos veces da lo mismo (es idempotente).
  assert.deepEqual(normalizeCardTemplate(normalizeCardTemplate(legacy({}, OFFSETS[2]))), normalizeCardTemplate(legacy({}, OFFSETS[2])));
});

test("se decide por elemento: uno nuevo y otro viejo conviven; uno incompleto cae al viejo o al defecto", () => {
  const t = normalizeCardTemplate({
    icono_genero: { x: 10, y: 20 },
    icono_rasgo: { offset_x: 0, offset_y: 0 },
    poder: { x: 5 }, // incompleto y sin viejo: defecto
    score: { x: 5, offset_x: 4, offset_y: 4 }, // incompleto pero con viejo: se convierte el viejo
  });
  assert.deepEqual(t.icono_genero, { x: 10, y: 20 });
  assert.deepEqual(t.icono_rasgo, { x: 100 - 12, y: -100 + 12 / CARD_RATIO });
  assert.deepEqual(t.poder, DEFAULT_CARD_TEMPLATE.poder);
  assert.deepEqual(t.score, DEFAULT_CARD_TEMPLATE.score);
});

test("sin tamaños ni altura se convierte con los valores por defecto", () => {
  const t = normalizeCardTemplate({ poder: { offset_x: 2, offset_y: 6 }, icono_genero: { offset_x: 1, offset_y: 1 } });
  assert.ok(Math.abs(t.poder.y - (100 - 12 - 9 / CARD_RATIO)) < 1e-12);
  assert.ok(Math.abs(t.icono_genero.x - (2 + 12 - 100)) < 1e-12);
});

test("valores que no son números se tratan como ausentes", () => {
  const t = normalizeCardTemplate({
    "tamaño_iconos": Number.NaN,
    icono_genero: { x: "3", y: null, offset_x: Number.POSITIVE_INFINITY, offset_y: 4 },
  } as unknown as CardTemplateInput);
  assert.deepEqual(t, DEFAULT_CARD_TEMPLATE);
});

test("x=0, y=0 deja el centro de cada elemento en el centro de la carta", () => {
  for (const key of POSITION_KEYS) {
    const pos = { x: 0, y: 0 };
    const centro =
      key === "icono_genero" || key === "icono_rasgo"
        ? center(newIcon(pos, 12))
        : center(newText(pos, 7, 9, 1.3));
    near(centro.x, W / 2, `${key} centro x`);
    near(centro.y, H / 2, `${key} centro y`);
  }
});

test("x e y llevan el centro a donde dicen, por eje, y a 100 se ve la mitad", () => {
  // x=100 -> borde derecho; y=100 -> borde superior; -100 -> izquierdo / inferior.
  near(center(newIcon({ x: 100, y: 0 }, 12)).x, W, "x=100");
  near(center(newIcon({ x: -100, y: 0 }, 12)).x, 0, "x=-100");
  near(center(newIcon({ x: 0, y: 100 }, 12)).y, 0, "y=100 (arriba)");
  near(center(newIcon({ x: 0, y: -100 }, 12)).y, H, "y=-100 (abajo)");
  // A 100 en x la mitad del ícono queda dentro de la carta.
  const caja = newIcon({ x: 100, y: 0 }, 12);
  near(Math.min(caja.x1, W) - caja.x0, 6, "mitad visible");
  // Positivo = derecha / arriba.
  assert.ok(center(newIcon({ x: 10, y: 10 }, 12)).x > W / 2);
  assert.ok(center(newIcon({ x: 10, y: 10 }, 12)).y < H / 2);
  // La escala es por eje: 50 en x son 25 unidades de ancho; 50 en y son 25% del alto = 35 unidades.
  near(center(newIcon({ x: 50, y: 0 }, 12)).x - W / 2, 25, "50 en x");
  near(H / 2 - center(newIcon({ x: 0, y: 50 }, 12)).y, 35, "50 en y");
});

test("cambiar la altura de Poder y Puntaje no mueve su centro", () => {
  for (const k of [0.5, 1, 1.5, 2]) {
    for (const w of TEXT_WIDTHS) {
      const c = center(newText({ x: 30, y: -40 }, w, 9, k));
      near(c.x, 50 + 15, `centro x k=${k}`);
      near(c.y, 70 + 28, `centro y k=${k}`);
    }
  }
});

test("parseCoord acepta -100..100 y guarda con 4 decimales", () => {
  assert.equal(parseCoord("0", "x"), 0);
  assert.equal(parseCoord("-100", "x"), -100);
  assert.equal(parseCoord("100", "x"), 100);
  assert.equal(parseCoord("83.428571428", "x"), 83.4286);
  assert.equal(parseCoord("-85.57142857", "x"), -85.5714);
  assert.equal(parseCoord("-0.00001", "x"), 0);
  assert.ok(Object.is(parseCoord("-0.00001", "x"), 0));
});

test("parseCoord rechaza lo que no es número o está fuera de rango, nombrando el campo", () => {
  for (const malo of ["100.0001", "-100.5", "150", "abc", "", "  ", "NaN", "Infinity", null, undefined, 5]) {
    assert.throws(() => parseCoord(malo, "poder_x"), /poder_x/);
  }
});
