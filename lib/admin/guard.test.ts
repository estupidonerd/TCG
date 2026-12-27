import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import test from "node:test";
import { adminDecision } from "./guard.ts";

const ROOT = new URL("../../", import.meta.url);

function sources(dir: string): string[] {
  return readdirSync(new URL(dir, ROOT)).flatMap((name) => {
    const path = `${dir}/${name}`;
    if (statSync(new URL(path, ROOT)).isDirectory()) return sources(path);
    return /\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name) ? [path] : [];
  });
}

test("un jugador normal es rechazado; solo entra un admin", () => {
  assert.equal(adminDecision(false, null), "login");
  assert.equal(adminDecision(true, { is_admin: false }), "home");
  assert.equal(adminDecision(true, { is_admin: null }), "home");
  assert.equal(adminDecision(true, null), "home");
  assert.equal(adminDecision(true, { is_admin: true }), "ok");
});

test("la guarda de pantallas y acciones usa esa decisión", () => {
  const source = readFileSync(new URL("lib/admin/require-admin.ts", ROOT), "utf8");
  assert.equal(source.match(/adminDecision\(/g)?.length, 2);
});

test("toda pantalla o barra del admin que lee con la service_role comprueba el rol ella misma", () => {
  const files = [...sources("app/admin"), ...sources("components/admin")];
  const privileged = files.filter((path) => readFileSync(new URL(path, ROOT), "utf8").includes("createAdminClient()"));
  assert.ok(privileged.length > 20);
  const unguarded = privileged.filter((path) => !/\brequireAdmin(OrRedirect)?\(/.test(readFileSync(new URL(path, ROOT), "utf8")));
  assert.deepEqual(unguarded, []);
});

test("toda acción exportada del admin comprueba el rol, directo o por una función del mismo archivo", () => {
  const actionFiles = sources("app/admin").filter((path) => /^"use server";/m.test(readFileSync(new URL(path, ROOT), "utf8")));
  assert.ok(actionFiles.length > 20);
  const unguarded: string[] = [];
  for (const path of actionFiles) {
    const chunks = readFileSync(new URL(path, ROOT), "utf8").split(/^(?=(?:export )?(?:async )?function |(?:export )?const )/m);
    const functions = new Map<string, { exported: boolean; body: string }>();
    for (const chunk of chunks) {
      const match = /^(export )?(?:async )?(?:function|const) (\w+)/.exec(chunk);
      if (match) functions.set(match[2], { exported: Boolean(match[1]), body: chunk });
    }
    const guarded = new Set(["requireAdmin", "requireAdminOrRedirect"]);
    for (let grew = true; grew; ) {
      grew = false;
      for (const [name, { body }] of functions) {
        if (!guarded.has(name) && [...guarded].some((guard) => new RegExp(`\\b${guard}\\(`).test(body))) {
          guarded.add(name);
          grew = true;
        }
      }
    }
    for (const [name, { exported, body }] of functions) {
      if (exported && /^export (async )?function/.test(body) && !guarded.has(name)) unguarded.push(`${path}: ${name}`);
    }
  }
  assert.deepEqual(unguarded, []);
});
