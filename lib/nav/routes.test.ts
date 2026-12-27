import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { ARCADE_BASE, arcadePath, legacyRedirects, MOVED_ROUTES, PATHS } from "./routes.ts";
import { CHALLENGE_TABS } from "../challenges/types.ts";

// Aplica las redirecciones como lo hace Next: la primera que coincide gana, «:path*» se come el resto y los parámetros
// se conservan (también el «#», que conserva el navegador).
function redirectOf(url: string): string | null {
  const parsed = new URL(url, "http://x");
  const { pathname } = parsed;
  const tail = `${parsed.search}${parsed.hash}`;
  for (const r of legacyRedirects()) {
    if (r.source.endsWith("/:path*")) {
      const prefix = r.source.slice(0, -"/:path*".length);
      if (pathname === prefix || pathname.startsWith(`${prefix}/`)) {
        const rest = pathname.slice(prefix.length + 1);
        const target = rest ? r.destination.replace(":path*", rest) : r.destination.replace("/:path*", "");
        return `${target}${tail}`;
      }
    } else if (pathname === r.source) {
      return `${r.destination}${tail}`;
    }
  }
  return null;
}

// Ruta vieja, ruta nueva.
const EXPECTED: [string, string][] = [
  ["/arcade/tienda", "/mercado/tienda"],
  ["/arcade/forja", "/taller/forja"],
  ["/retos/tienda", "/mercado/tienda"],
  ["/retos/forja", "/taller/forja"],
  ["/retos/legendaria", "/arcade/ciclo"],
  ["/retos", "/arcade"],
  ["/retos/diario", "/arcade/diario"],
  ["/retos/semanal", "/arcade/semanal"],
  ["/retos/temporada", "/arcade/temporada"],
  ["/personalizar", "/taller/estilos"],
  ["/ajustes/personalizar", "/taller/estilos"],
];

test("cada ruta vieja redirige a la nueva en un solo salto", () => {
  for (const [from, to] of EXPECTED) {
    assert.equal(redirectOf(from), to, from);
    assert.equal(redirectOf(to), null, `${to} no debe redirigir otra vez`);
  }
});

test("se conserva lo que viene después de la ruta, los parámetros y el #", () => {
  assert.equal(redirectOf("/arcade/tienda/algo/mas"), "/mercado/tienda/algo/mas");
  assert.equal(redirectOf("/arcade/forja?item=1&b=dos"), "/taller/forja?item=1&b=dos");
  assert.equal(redirectOf("/retos/forja/x?y=1#z"), "/taller/forja/x?y=1#z");
  assert.equal(redirectOf("/retos/legendaria/algo?a=1"), "/arcade/ciclo/algo?a=1");
});

test("toda ruta movida de la lista está comprobada y todas son permanentes (308)", () => {
  assert.deepEqual(MOVED_ROUTES.map(([from]) => from).sort(), EXPECTED.filter(([from]) => MOVED_ROUTES.some(([f]) => f === from)).map(([from]) => from).sort());
  for (const r of legacyRedirects()) assert.equal(r.permanent, true);
});

test("lo que no se movió no redirige: acceso, legales, canjear, admin y el resto", () => {
  for (const path of [
    "/", "/login", "/auth/callback", "/acceso-equipo", "/canjear", "/privacidad", "/terminos", "/coleccion", "/mazos",
    "/imprimir", "/intercambios", "/contactos", "/arcade", "/arcade/diario", "/arcade/ciclo", "/regalos", "/ajustes",
    "/ayuda", "/medallas", "/proximas", "/admin/retos", "/retosx", "/arcade/tiendax",
  ]) {
    assert.equal(redirectOf(path), null, path);
  }
});

test("las rutas se arman desde un solo lugar", () => {
  assert.equal(ARCADE_BASE, "/arcade");
  assert.equal(arcadePath(), "/arcade");
  assert.equal(arcadePath("diario"), "/arcade/diario");
  assert.equal(arcadePath("tienda"), PATHS.tienda);
  assert.equal(arcadePath("forja"), PATHS.forja);
});

test("las seis pestañas del admin siguen iguales (la configuración no cambia)", () => {
  assert.deepEqual(CHALLENGE_TABS.map((t) => t.path), ["diario", "semanal", "ciclo", "temporada", "tienda", "forja"]);
  assert.equal(CHALLENGE_TABS.find((t) => t.path === "ciclo")?.slot, "cycle");
});

test("cada ruta del jugador tiene su página y las viejas ya no existen", () => {
  const root = join(process.cwd(), "app");
  for (const path of Object.values(PATHS)) {
    assert.ok(statSync(join(root, ...path.split("/"), "page.tsx")).isFile(), `falta app${path}/page.tsx`);
  }
  for (const gone of ["retos", "arcade/tienda", "arcade/forja", "personalizar"]) {
    assert.throws(() => statSync(join(root, gone)), `no debe existir app/${gone}`);
  }
});

// El texto de una ruta vieja no puede quedar escrito en el código fuera de este archivo de rutas y su prueba. Las rutas
// del admin (…/admin/retos) y los archivos con ese nombre («./retos-tabs») no cuentan.
test("en el código no quedan rutas viejas ni enlaces hacia el Tablón", () => {
  const roots = ["app", "components", "lib", "middleware.ts", "next.config.ts"];
  const skip = new Set(["node_modules", ".next"]);
  const found: string[] = [];
  const walk = (path: string) => {
    const info = statSync(path);
    if (info.isDirectory()) {
      for (const name of readdirSync(path)) if (!skip.has(name)) walk(join(path, name));
    } else if (/\.(ts|tsx|js|mjs|css)$/.test(path)) {
      const rel = relative(process.cwd(), path);
      if (rel === join("lib", "nav", "routes.ts") || rel === join("lib", "nav", "routes.test.ts")) return;
      readFileSync(path, "utf8")
        .split("\n")
        .forEach((line, i) => {
          if (/(?<![\w.-])(\/retos|\/arcade\/tienda|\/arcade\/forja|\/tablon)(?![\w-])/.test(line)) {
            found.push(`${rel}:${i + 1}: ${line.trim()}`);
          }
        });
    }
  };
  for (const r of roots) walk(join(process.cwd(), r));
  assert.deepEqual(found, []);
});
