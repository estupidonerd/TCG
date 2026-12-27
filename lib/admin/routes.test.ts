import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import test from "node:test";
import { isAccessExempt } from "../access/decide.ts";
import { isMatExcluded } from "../cosmetics/equipped.ts";
import { isAlwaysLight } from "../theme/theme.ts";
import {
  ADMIN,
  ADMIN_MENUS,
  AUTOMATICOS_TABS,
  MEDALLAS_TABS,
  PODCAST_TABS,
  adminMenuOf,
  adminRedirects,
  isAdminActive,
} from "./routes.ts";

const ROOT = new URL("../../", import.meta.url);

// A dónde manda Next una ruta vieja (mismos patrones que usa adminRedirects: exacta, «:path*» y «:id»).
function destinationOf(path: string): string | null {
  for (const { source, destination } of adminRedirects()) {
    const pattern = source.replace(/\/:path\*$/, "(?<path>(?:/[^/]+)*)").replace(/:id$/, "(?<id>[^/]+)");
    const match = new RegExp(`^${pattern}$`).exec(path);
    if (match) return destination.replace(/\/:path\*$/, match.groups?.path ?? "").replace(/:id$/, match.groups?.id ?? "");
  }
  return null;
}

// ¿Hay una pantalla en esa ruta? Los segmentos fijos ganan; si no, el de [id].
function hasPage(path: string): boolean {
  const walk = (dir: string, segments: string[]): boolean => {
    if (segments.length === 0) return existsSync(new URL(`${dir}/page.tsx`, ROOT));
    const [first, ...rest] = segments;
    if (existsSync(new URL(`${dir}/${first}`, ROOT))) return walk(`${dir}/${first}`, rest);
    return existsSync(new URL(`${dir}/[id]`, ROOT)) && walk(`${dir}/[id]`, rest);
  };
  return walk("app", path.split("?")[0].split("/").filter(Boolean));
}

const MOVED: [string, string][] = [
  ["/admin/cards", ADMIN.cartas],
  ["/admin/cards/new", ADMIN.cartaNueva],
  ["/admin/cards/subida-masa", ADMIN.cartasSubidaMasa],
  ["/admin/cards/abc", `${ADMIN.cartas}/abc`],
  ["/admin/sets", ADMIN.expansiones],
  ["/admin/sets/new", ADMIN.expansionNueva],
  ["/admin/sets/abc", `${ADMIN.expansiones}/abc`],
  ["/admin/packs", ADMIN.sobres],
  ["/admin/packs/new", ADMIN.sobreNuevo],
  ["/admin/packs/abc", `${ADMIN.sobres}/abc`],
  ["/admin/retos", ADMIN.banners],
  ["/admin/retos/banners", ADMIN.banners],
  ["/admin/retos/pestanas", ADMIN.pestanas],
  ["/admin/retos/diario", ADMIN.diario],
  ["/admin/retos/semana", ADMIN.semanal],
  ["/admin/retos/legendaria", ADMIN.ciclo],
  ["/admin/retos/temporada", ADMIN.temporada],
  ["/admin/retos/forja", ADMIN.forja],
  ["/admin/retos/tienda", ADMIN.tienda],
  ["/admin/podcast", ADMIN.podcast],
  ["/admin/podcast/episodios", ADMIN.podcastEpisodios],
  ["/admin/podcast/frases", ADMIN.podcastFrases],
  ["/admin/podcast/ver", ADMIN.podcastVer],
  ["/admin/regalos", ADMIN.regalos],
  ["/admin/monedas", ADMIN.regalos],
  ["/admin/sobres-automaticos/masivo", `${ADMIN.regalos}?seccion=masivo`],
  ["/admin/codes", ADMIN.codigos],
  ["/admin/sobres-automaticos", ADMIN.automaticos],
  ["/admin/sobres-automaticos/reglas", ADMIN.automaticosReglas],
  ["/admin/sobres-automaticos/jugadores", ADMIN.automaticosJugadores],
  ["/admin/patreon", ADMIN.patreon],
  ["/admin/premio-beta", ADMIN.premioBeta],
  ["/admin/usuarios", ADMIN.usuarios],
  ["/admin/medallas", ADMIN.medallasDiseno],
  ["/admin/titulos", ADMIN.medallasTitulos],
  ["/admin/feedback", ADMIN.feedback],
  ["/admin/votos", ADMIN.votos],
  ["/admin/portada", ADMIN.acceso],
  ["/admin/portada/acceso", ADMIN.acceso],
  ["/admin/portada/fondo", ADMIN.home],
  ["/admin/portada/fondo/nueva", ADMIN.portadaNueva],
  ["/admin/portada/fondo/abc", `${ADMIN.portadas}/abc`],
  ["/admin/ajustes", ADMIN.ajustes],
];

test("cada ruta vieja llega en un solo salto a una pantalla que existe, con redirección permanente", () => {
  for (const [from, to] of MOVED) {
    assert.equal(destinationOf(from), to, from);
    assert.equal(destinationOf(to), null, `${to} no debe volver a redirigir`);
    assert.equal(hasPage(to), true, `falta la pantalla de ${to}`);
  }
  assert.equal(adminRedirects().every((redirect) => redirect.permanent), true);
});

test("las dos redirecciones viejas se borraron y /admin no se mueve", () => {
  for (const path of ["/admin", "/admin/codes/stats", "/admin/sobres-automaticos/patrons", "/acceso-equipo"]) {
    assert.equal(destinationOf(path), null, path);
  }
  assert.equal(hasPage("/admin/codes/stats"), false);
});

test("todo lo de la lista central, el menú y las pestañas apunta a una pantalla que existe", () => {
  // «portadas» es solo el tronco de sus dos pantallas.
  for (const [key, path] of Object.entries(ADMIN)) if (key !== "portadas") assert.equal(hasPage(path), true, `${key}: ${path}`);
  const listed = [...ADMIN_MENUS.flatMap((menu) => [menu.root, ...menu.items.map((item) => item.href)]), ...PODCAST_TABS.map((t) => t.href), ...AUTOMATICOS_TABS.map((t) => t.href), ...MEDALLAS_TABS.map((t) => t.href)];
  for (const path of listed) assert.equal(hasPage(path), true, path);
});

test("seis menús, cada raíz propia y ningún elemento repetido", () => {
  assert.deepEqual(ADMIN_MENUS.map((menu) => menu.label), ["Colección", "Arcade", "Mercado", "Entregas", "Comunidad", "Sitio"]);
  const hrefs = ADMIN_MENUS.flatMap((menu) => menu.items.map((item) => item.href));
  assert.equal(new Set(hrefs).size, hrefs.length);
  assert.equal(hrefs.includes(ADMIN.votos), false);
});

test("la ruta activa incluye sus subrutas y dice en qué menú se está", () => {
  assert.equal(isAdminActive(ADMIN.medallas, ADMIN.medallasTitulos), true);
  assert.equal(isAdminActive(ADMIN.cartas, `${ADMIN.cartas}/abc`), true);
  assert.equal(isAdminActive(ADMIN.inicio, ADMIN.cartas), false);
  assert.equal(adminMenuOf(ADMIN.tienda)?.key, "mercado");
  assert.equal(adminMenuOf(ADMIN.regalos)?.key, "entregas");
  assert.equal(adminMenuOf(ADMIN.votos)?.key, "comunidad");
  assert.equal(adminMenuOf(ADMIN.inicio), null);
});

test("en cada ruta nueva se mantienen el tema claro, la exención del modo Cerrado y sin mat", () => {
  for (const path of Object.values(ADMIN)) {
    assert.equal(isAlwaysLight(path), true, path);
    assert.equal(isAccessExempt(path), true, path);
    assert.equal(isMatExcluded(path), true, path);
  }
});

function sources(dir: string): string[] {
  return readdirSync(new URL(dir, ROOT)).flatMap((name) => {
    const path = `${dir}/${name}`;
    if (statSync(new URL(path, ROOT)).isDirectory()) return sources(path);
    return /\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name) ? [path] : [];
  });
}
const code = (path: string) =>
  readFileSync(new URL(path, ROOT), "utf8")
    .split("\n")
    .filter((line) => !/^\s*(\/\/|\*|\{?\/\*)/.test(line))
    .join("\n");

test("ninguna ruta del admin está escrita a mano fuera de la lista central", () => {
  const files = [...sources("app"), ...sources("components"), ...sources("lib")].filter((path) => path !== "lib/admin/routes.ts");
  const written = files.filter((path) => /["'`]\/admin\/[a-z]/.test(code(path)));
  assert.deepEqual(written, []);
});

// Los nombres de los menús del admin coinciden con los del jugador: una comparación «en cualquier parte» de la ruta
// confundiría /admin/mercado con /mercado.
test("ninguna comparación de rutas busca un segmento en medio de la ruta", () => {
  const names = "(arcade|mercado|coleccion|entregas|comunidad|sitio)";
  const loose = new RegExp(`(\\\\/${names})|((includes|endsWith|indexOf|lastIndexOf|search|split|match)\\(\\s*["'\`]/?${names}\\b)`);
  const files = [...sources("app"), ...sources("components"), ...sources("lib"), "middleware.ts"];
  assert.deepEqual(files.filter((path) => loose.test(code(path))), []);
});
