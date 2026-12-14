import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { ARCADE_BASE, arcadePath, legacyRedirects } from "./routes.ts";
import { CHALLENGE_TABS } from "./types.ts";

// Aplica las redirecciones como lo hace Next (solo la parte de ruta): «:path*» se come el resto.
function redirectOf(pathname: string): string | null {
  for (const r of legacyRedirects()) {
    if (r.source.endsWith("/:path*")) {
      const prefix = r.source.slice(0, -"/:path*".length);
      if (pathname === prefix || pathname.startsWith(`${prefix}/`)) {
        const rest = pathname.slice(prefix.length + 1);
        return rest ? r.destination.replace(":path*", rest) : r.destination.replace("/:path*", "");
      }
    } else if (pathname === r.source) {
      return r.destination;
    }
  }
  return null;
}

test("la ruta base vive en un solo lugar y las rutas se arman con ella", () => {
  assert.equal(ARCADE_BASE, "/arcade");
  assert.equal(arcadePath(), "/arcade");
  assert.equal(arcadePath("tienda"), "/arcade/tienda");
});

test("las seis subpestañas, en orden, con «ciclo» en lugar de «legendaria»", () => {
  assert.deepEqual(
    CHALLENGE_TABS.map((t) => t.path),
    ["diario", "semanal", "ciclo", "temporada", "tienda", "forja"],
  );
  assert.deepEqual(
    CHALLENGE_TABS.map((t) => t.label),
    ["Diario", "Semanal", "Ciclo", "Temporada", "Tienda", "Forja"],
  );
  // La clave de la base no cambia.
  assert.equal(CHALLENGE_TABS.find((t) => t.path === "ciclo")?.slot, "cycle");
});

test("todas las redirecciones son permanentes (308)", () => {
  for (const r of legacyRedirects()) assert.equal(r.permanent, true);
});

test("la ruta vieja y cada una de sus subrutas redirigen a su equivalente nueva", () => {
  assert.equal(redirectOf("/retos"), "/arcade");
  assert.equal(redirectOf("/retos/diario"), "/arcade/diario");
  assert.equal(redirectOf("/retos/semanal"), "/arcade/semanal");
  assert.equal(redirectOf("/retos/temporada"), "/arcade/temporada");
  assert.equal(redirectOf("/retos/tienda"), "/arcade/tienda");
  assert.equal(redirectOf("/retos/forja"), "/arcade/forja");
  // La renombrada: legendaria pasa a ciclo.
  assert.equal(redirectOf("/retos/legendaria"), "/arcade/ciclo");
  assert.equal(redirectOf("/retos/legendaria/algo"), "/arcade/ciclo/algo");
  // Lo que no es de la sección no se toca (ni el admin).
  assert.equal(redirectOf("/admin/retos"), null);
  assert.equal(redirectOf("/retosx"), null);
  assert.equal(redirectOf("/arcade"), null);
});

test("cada subpestaña nueva tiene su carpeta y no queda ninguna ruta vieja", () => {
  const root = join(process.cwd(), "app");
  for (const t of CHALLENGE_TABS) {
    assert.ok(statSync(join(root, "arcade", t.path)).isDirectory(), `falta app/arcade/${t.path}`);
  }
  assert.ok(statSync(join(root, "arcade", "page.tsx")).isFile());
  assert.throws(() => statSync(join(root, "retos")), "no debe existir app/retos");
});

// El texto de la ruta vieja no puede quedar escrito en el código salvo en la redirección
// (lib/challenges/routes.ts). Las rutas del admin (…/admin/retos) y los archivos con ese nombre
// («./retos-tabs») no cuentan.
test("en el código no queda la ruta vieja fuera de la redirección", () => {
  const roots = ["app", "components", "lib", "middleware.ts", "next.config.ts"];
  const skip = new Set(["node_modules", ".next"]);
  const found: string[] = [];
  const walk = (path: string) => {
    const info = statSync(path);
    if (info.isDirectory()) {
      for (const name of readdirSync(path)) if (!skip.has(name)) walk(join(path, name));
    } else if (/\.(ts|tsx|js|mjs|css)$/.test(path)) {
      const rel = relative(process.cwd(), path);
      if (rel === join("lib", "challenges", "routes.ts") || rel === join("lib", "challenges", "routes.test.ts")) return;
      readFileSync(path, "utf8")
        .split("\n")
        .forEach((line, i) => {
          if (/(?<![\w.-])\/retos(?![\w-])/.test(line)) found.push(`${rel}:${i + 1}: ${line.trim()}`);
        });
    }
  };
  for (const r of roots) walk(join(process.cwd(), r));
  assert.deepEqual(found, []);
});
