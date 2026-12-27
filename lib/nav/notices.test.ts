import test from "node:test";
import assert from "node:assert/strict";
import { NO_NOTICES, placeNotices, type Notices } from "./notices.ts";
import { activeSectionId, buildSections, fallbackFor, type SectionId, type TabId } from "./sections.ts";
import { homeCards } from "./home.ts";
import { emptyBrand } from "../home/brand.ts";
import { NO_TABS_ENABLED, type ChallengesConfig } from "../challenges/types.ts";

const ALL_ON: ChallengesConfig = {
  label: "Arcade",
  enabled: { daily: true, weekly: true, cycle: true, season: true, shop: true, forge: true },
};

// aviso, pestaña, sección, tarjeta del Home y avatar.
type Row = {
  aviso: string;
  notices: Partial<Notices>;
  pestana: TabId | null;
  seccion: SectionId | null;
  tarjeta: SectionId | null;
  avatar: boolean;
};

const TABLE: Row[] = [
  { aviso: "sobres listos", notices: { sobres: true }, pestana: "sobres", seccion: "coleccion", tarjeta: "coleccion", avatar: false },
  { aviso: "reto de hoy", notices: { diario: true }, pestana: "diario", seccion: "arcade", tarjeta: "arcade", avatar: false },
  { aviso: "carta de la semana", notices: { semanal: true }, pestana: "semanal", seccion: "arcade", tarjeta: "arcade", avatar: false },
  { aviso: "temporada", notices: { temporada: true }, pestana: "temporada", seccion: "arcade", tarjeta: "arcade", avatar: false },
  { aviso: "ofertas de intercambio", notices: { ofertas: 2 }, pestana: "intercambios", seccion: "mercado", tarjeta: "mercado", avatar: false },
  { aviso: "regalos sin abrir (Buzón)", notices: { regalos: 3 }, pestana: null, seccion: null, tarjeta: null, avatar: true },
];

for (const row of TABLE) {
  test(`aviso de ${row.aviso}: aparece donde toca y en ningún otro lado`, () => {
    const sections = buildSections(ALL_ON);
    const placement = placeNotices({ ...NO_NOTICES, ...row.notices }, sections);
    const cards = homeCards(sections, emptyBrand(), placement);
    assert.deepEqual(Object.keys(placement.tabs), row.pestana ? [row.pestana] : []);
    assert.deepEqual(Object.keys(placement.sections), row.seccion ? [row.seccion] : []);
    assert.deepEqual(cards.filter((c) => c.dot).map((c) => c.id), row.tarjeta ? [row.tarjeta] : []);
    assert.equal(placement.avatar !== null, row.avatar);
    // El botón del menú de celular muestra punto cuando alguna sección lo tiene.
    assert.equal(placement.menu !== null, row.seccion !== null);
  });
}

test("los contadores salen donde estaban: ofertas en Intercambios y regalos en el Buzón", () => {
  const placement = placeNotices({ ...NO_NOTICES, ofertas: 2, regalos: 3 }, buildSections(ALL_ON));
  assert.deepEqual(placement.counts, { intercambios: 2, buzon: 3 });
  assert.equal(placement.tabs.intercambios, "2 ofertas pendientes");
  assert.equal(placement.avatar, "3 regalos sin abrir");
});

test("todos a la vez: cada sección junta los suyos, con texto para el lector de pantalla", () => {
  const sections = buildSections(ALL_ON);
  const placement = placeNotices({ sobres: true, diario: true, semanal: true, temporada: true, ofertas: 1, regalos: 1 }, sections);
  assert.deepEqual(Object.keys(placement.sections), ["coleccion", "arcade", "mercado"]);
  assert.match(placement.sections.arcade!, /reto de hoy.*semana.*temporada/);
  assert.equal(placement.sections.taller, undefined);
  for (const text of [...Object.values(placement.tabs), ...Object.values(placement.sections)]) assert.ok(text!.length > 0);
});

test("sin avisos no hay ningún punto", () => {
  const placement = placeNotices(NO_NOTICES, buildSections(ALL_ON));
  assert.deepEqual([placement.tabs, placement.sections, placement.menu, placement.avatar], [{}, {}, null, null]);
});

test("el mapa: cuatro secciones, sus pestañas en orden y cada una lleva a su primera pestaña", () => {
  const sections = buildSections(ALL_ON);
  assert.deepEqual(
    sections.map((s) => [s.label, s.href, s.tabs.map((t) => t.label)]),
    [
      ["Colección", "/coleccion", ["Mis cartas", "Mis sobres", "Mazos", "Imprimir"]],
      ["Arcade", "/arcade/diario", ["Diario", "Semanal", "Ciclo", "Temporada"]],
      ["Mercado", "/mercado/tienda", ["Tienda", "Intercambios", "Amigos"]],
      ["Taller", "/taller/forja", ["Forja", "Estilos"]],
    ],
  );
  assert.deepEqual(homeCards(sections, emptyBrand(), placeNotices(NO_NOTICES, sections)).map((c) => c.href), sections.map((s) => s.href));
});

test("con pestañas apagadas en el admin, la sección lleva a la siguiente y Arcade desaparece si no le queda ninguna", () => {
  const off: ChallengesConfig = { label: "Arcade", enabled: NO_TABS_ENABLED };
  assert.deepEqual(buildSections(off).map((s) => [s.id, s.href]), [
    ["coleccion", "/coleccion"],
    ["mercado", "/intercambios"],
    ["taller", "/taller/estilos"],
  ]);
  assert.equal(fallbackFor("shop", off), "/intercambios");
  assert.equal(fallbackFor("forge", off), "/taller/estilos");
  assert.equal(fallbackFor("daily", off), null);
  assert.equal(fallbackFor("daily", { ...off, enabled: { ...NO_TABS_ENABLED, cycle: true } }), "/arcade/ciclo");
  assert.equal(fallbackFor("shop", { label: "", enabled: NO_TABS_ENABLED }), null);
});

test("cada ruta resalta su sección", () => {
  const cases: [string, SectionId | null][] = [
    ["/coleccion", "coleccion"], ["/coleccion/una-carta", "coleccion"], ["/sobres", "coleccion"],
    ["/mazos/nuevo", "coleccion"], ["/imprimir", "coleccion"], ["/arcade/ciclo", "arcade"],
    ["/mercado/tienda", "mercado"], ["/intercambios", "mercado"], ["/intercambios/nuevo", "mercado"],
    ["/contactos", "mercado"], ["/taller/forja", "taller"], ["/taller/estilos", "taller"],
    ["/home", null], ["/canjear", null], ["/ajustes", null], ["/regalos", null], ["/medallas", null],
  ];
  for (const [path, section] of cases) assert.equal(activeSectionId(path), section, path);
});
