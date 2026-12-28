// ============================================================================
// PRUEBA DE CONCURRENCIA del sistema de monedas contra el proyecto de PRUEBAS.
// El SQL Editor usa una sola conexión y no puede mandar dos operaciones al mismo
// tiempo; este script sí: lanza varias llamadas a la vez por PostgREST (cada una
// es su propia conexión y su propia transacción), igual que dos jugadores
// tocando «comprar» en el mismo instante.
//
//   1. Dos gastos de 60 con saldo 100, al mismo tiempo: pasa solo uno.
//   2. Cinco gastos de 30 con saldo 100, al mismo tiempo: pasan exactamente tres.
//   3. Cinco «dar» con LA MISMA idem_key, al mismo tiempo: queda un solo movimiento.
//   4. Dos entregas del mismo objeto con máximo 2 (3 pedidos de 1): nunca pasa del máximo.
//
// Los datos de prueba se borran al final (por PostgREST, con service_role): el
// saldo, los movimientos y los objetos vuelven a como estaban.
//
// Ninguna URL ni clave va escrita aquí: salen de variables de entorno. Córrelo en
// una terminal de verdad (la clave no se muestra al escribirla):
//
//   read -s "PRUEBAS_SERVICE_KEY?Clave service_role de PRUEBAS: " && echo && \
//   export PRUEBAS_SERVICE_KEY && PRUEBAS_URL="https://<proyecto-de-pruebas>.supabase.co" \
//   node supabase/pruebas/prueba_concurrencia_monedas.mjs; unset PRUEBAS_SERVICE_KEY
//
// OJO: úsalo SOLO con el proyecto de PRUEBAS, nunca con producción.
// ============================================================================

const REF_PRUEBAS = "dguimetwwshozrecntru";
const REF_PRODUCCION = "fleebvxuaiqvdxlgcigm";
const URL_BASE = (process.env.PRUEBAS_URL ?? "").replace(/\/$/, "");
const KEY = process.env.PRUEBAS_SERVICE_KEY ?? "";
if (!URL_BASE || !KEY) {
  console.error("Faltan PRUEBAS_URL y PRUEBAS_SERVICE_KEY (variables de entorno). Mira el comienzo de este archivo.");
  process.exit(1);
}
if (URL_BASE.includes(REF_PRODUCCION) || !URL_BASE.includes(REF_PRUEBAS)) {
  console.error("La dirección no es la del proyecto de PRUEBAS. No se hizo nada.");
  process.exit(1);
}

// La clave vieja (un JWT, empieza por eyJ) va también en Authorization; la nueva (sb_secret_) solo en apikey.
const headers = { apikey: KEY, ...(KEY.startsWith("eyJ") ? { Authorization: `Bearer ${KEY}` } : {}), "Content-Type": "application/json" };
const rest = async (method, path, body, extra = {}) => {
  const res = await fetch(`${URL_BASE}/rest/v1/${path}`, { method, headers: { ...headers, ...extra }, body: body === undefined ? undefined : JSON.stringify(body) });
  const text = await res.text();
  let json = null;
  try { json = text ? JSON.parse(text) : null; } catch { /* texto plano */ }
  return { ok: res.ok, status: res.status, json, text };
};
const rpc = (fn, args) => rest("POST", `rpc/${fn}`, args);

const TAG = "prueba_concurrencia";
const run = `${Date.now()}`;
const results = [];
const check = (nombre, esperado, obtenido) => {
  const ok = String(esperado) === String(obtenido);
  results.push({ prueba: nombre, esperado: String(esperado), obtenido: String(obtenido), resultado: ok ? "OK" : "FALLA" });
};

// Un jugador cualquiera que no sea admin (si no hay, cualquiera).
let users = (await rest("GET", "profiles?select=id&is_admin=eq.false&order=created_at.asc&limit=1")).json;
if (!users?.length) users = (await rest("GET", "profiles?select=id&order=created_at.asc&limit=1")).json;
if (!users?.length) { console.error("No hay ninguna cuenta en Pruebas."); process.exit(1); }
const user = users[0].id;

const leer = async (path) => {
  const r = await rest("GET", path);
  if (!r.ok) { console.error(`No se pudo leer la cuenta antes de empezar. No se cambió nada. ${r.text}`); process.exit(1); }
  return r.json;
};
const walletBefore = (await leer(`user_wallets?select=balance&user_id=eq.${user}`))[0] ?? null;
const itemsBefore = await leer(`user_items?select=item_key,quantity&user_id=eq.${user}`);
const balance = async () => (await rest("GET", `user_wallets?select=balance&user_id=eq.${user}`)).json?.[0]?.balance ?? 0;
let base = 0;
console.log(`Saldo de la cuenta antes de la prueba: ${walletBefore?.balance ?? "sin saldo"}`);

const spend = (amount, key) => rpc("spend_coins", { p_user_id: user, p_amount: amount, p_reason: "shop_purchase", p_ref_type: TAG, p_ref_id: run, p_idem_key: key });
const grant = (amount, key) => rpc("grant_coins", { p_user_id: user, p_amount: amount, p_reason: "admin_gift", p_ref_type: TAG, p_ref_id: run, p_idem_key: key });

try {
  // La prueba necesita partir de saldo 0: se pone en esta cuenta (sin movimiento en el libro) y se devuelve en el finally.
  if (walletBefore && !(await rest("PATCH", `user_wallets?user_id=eq.${user}`, { balance: 0 })).ok) throw new Error("No se pudo poner el saldo en 0.");
  base = await balance();

  // 1. Dos gastos de 60 con saldo 100.
  await grant(100, `${TAG}-${run}-a`);
  const b1 = await balance();
  const dos = await Promise.all([spend(60, `${TAG}-${run}-s1`), spend(60, `${TAG}-${run}-s2`)]);
  const pasaron1 = dos.filter((r) => r.ok).length;
  const fallaron1 = dos.filter((r) => !r.ok && /saldo_insuficiente/.test(r.text)).length;
  check("Dos gastos de 60 con saldo 100 a la vez: pasan", 1, pasaron1);
  check("…y el otro falla con saldo_insuficiente", 1, fallaron1);
  check("…el saldo baja solo 60", b1 - 60, await balance());

  // 2. Cinco gastos de 30 con saldo 100 (el saldo ya es base+40; se lleva a 100 exactos).
  const actual = await balance();
  if (actual < base + 100) await grant(base + 100 - actual, `${TAG}-${run}-b`);
  else if (actual > base + 100) await spend(actual - (base + 100), `${TAG}-${run}-b2`);
  const antes2 = await balance();
  const cinco = await Promise.all([1, 2, 3, 4, 5].map((i) => spend(30, `${TAG}-${run}-m${i}`)));
  const pasaron2 = cinco.filter((r) => r.ok).length;
  check("Cinco gastos de 30 con saldo 100 a la vez: pasan exactamente", 3, pasaron2);
  check("…los otros dos fallan con saldo_insuficiente", 2, cinco.filter((r) => !r.ok && /saldo_insuficiente/.test(r.text)).length);
  check("…el saldo nunca queda negativo (queda 10 más lo que había)", antes2 - 90, await balance());

  // 3. Cinco «dar» con la misma clave a la vez.
  const antes3 = await balance();
  const mismos = await Promise.all([1, 2, 3, 4, 5].map(() => grant(10, `${TAG}-${run}-misma`)));
  check("Cinco «dar» con la misma clave a la vez: ninguno falla", 5, mismos.filter((r) => r.ok).length);
  const movs = (await rest("GET", `coin_ledger?select=id&user_id=eq.${user}&idem_key=eq.${TAG}-${run}-misma`)).json ?? [];
  check("…queda un solo movimiento", 1, movs.length);
  check("…y el saldo sube solo 10", antes3 + 10, await balance());

  // 4. Objetos: tres entregas de 1 a la vez con máximo 2 (el jugador parte de 0 del objeto de prueba).
  await rest("DELETE", `user_items?user_id=eq.${user}&item_key=eq.shield`);
  const tres = await Promise.all([1, 2, 3].map(() => rpc("grant_item", { p_user_id: user, p_item_key: "shield", p_qty: 1, p_reason: TAG })));
  const cantidad = (await rest("GET", `user_items?select=quantity&user_id=eq.${user}&item_key=eq.shield`)).json?.[0]?.quantity ?? 0;
  check("Tres entregas de 1 con máximo 2 a la vez: el objeto queda en", 2, cantidad);
  check("…una falla con limite_alcanzado", 1, tres.filter((r) => !r.ok && /limite_alcanzado/.test(r.text)).length);
} finally {
  // Primero el saldo original, pase lo que pase. Si no se puede, se dice cuál era.
  try {
    const r = walletBefore
      ? await rest("PATCH", `user_wallets?user_id=eq.${user}`, { balance: walletBefore.balance })
      : await rest("DELETE", `user_wallets?user_id=eq.${user}`);
    if (!r.ok) throw new Error(r.text);
  } catch (error) {
    console.error(`OJO: no se pudo devolver el saldo. Era ${walletBefore?.balance ?? "sin saldo"}. ${error.message}`);
  }
  // Limpieza: se borra todo lo de esta prueba y se restaura lo que había.
  await rest("DELETE", `coin_ledger?user_id=eq.${user}&ref_type=eq.${TAG}`);
  await rest("DELETE", `item_ledger?user_id=eq.${user}&reason=eq.${TAG}`);
  await rest("DELETE", `user_items?user_id=eq.${user}&item_key=eq.shield`);
  for (const it of itemsBefore.filter((i) => i.item_key === "shield")) {
    await rest("POST", "user_items", { user_id: user, item_key: it.item_key, quantity: it.quantity });
  }
}

// Que no haya quedado nada.
const restos = (await rest("GET", `coin_ledger?select=id&user_id=eq.${user}&ref_type=eq.${TAG}`)).json ?? [];
check("Sin datos: movimientos de prueba que quedaron", 0, restos.length);
check("Sin datos: el saldo quedó como estaba", walletBefore?.balance ?? "sin saldo", (await rest("GET", `user_wallets?select=balance&user_id=eq.${user}`)).json?.[0]?.balance ?? "sin saldo");

console.table(results);
const fallas = results.filter((r) => r.resultado !== "OK").length;
console.log(fallas === 0 ? `Todo OK (${results.length} comprobaciones).` : `${fallas} FALLAS de ${results.length}.`);
process.exit(fallas === 0 ? 0 : 1);
