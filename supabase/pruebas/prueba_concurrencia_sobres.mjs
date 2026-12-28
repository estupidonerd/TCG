// ============================================================================
// PRUEBA DE CONCURRENCIA de los sobres automáticos contra el proyecto de PRUEBAS.
// El SQL Editor usa una sola conexión y no puede mandar dos operaciones al mismo tiempo; este script sí: lanza
// varias llamadas a la vez por PostgREST (cada una es su propia conexión y su propia transacción), con la sesión de
// un jugador de mentira, igual que dos pestañas tocando «Abrir sobre» en el mismo instante.
//
//   1. Dos reclamos a la vez con 1 sobre listo: pasa solo uno.
//   2. Cinco reclamos a la vez con 3 sobres listos: pasan exactamente tres.
//   3. La misma regla guardada dos veces a la vez: queda una sola.
//   4. Cinco cargas a la vez de una cuenta nueva: una sola fila y un solo sobre.
//
// Los jugadores de mentira se crean y se borran por la API de administración (al borrarlos se va todo lo suyo) y la
// regla temporal «[CONCURRENCIA]» se borra al final. No toca a ningún jugador real.
//
// Ninguna clave va escrita aquí: salen de variables de entorno. Se corre en una terminal de verdad, y la clave se
// pide sin mostrarla y se borra al terminar (ver los pasos que te dio Claude). SOLO con el proyecto de PRUEBAS: el
// script se niega a correr si la dirección no es la de Pruebas.
// ============================================================================

const REF_PRUEBAS = "dguimetwwshozrecntru";
const REF_PRODUCCION = "fleebvxuaiqvdxlgcigm";
const URL_BASE = (process.env.PRUEBAS_URL ?? "").replace(/\/$/, "");
const SERVICE = process.env.PRUEBAS_SERVICE_KEY ?? "";
const ANON = process.env.PRUEBAS_ANON_KEY ?? "";
if (!URL_BASE || !SERVICE || !ANON) {
  console.error("Faltan PRUEBAS_URL, PRUEBAS_SERVICE_KEY y/o PRUEBAS_ANON_KEY (variables de entorno). No se hizo nada.");
  process.exit(1);
}
if (URL_BASE.includes(REF_PRODUCCION) || !URL_BASE.includes(REF_PRUEBAS)) {
  console.error("La dirección no es la del proyecto de PRUEBAS. No se hizo nada.");
  process.exit(1);
}

// La clave vieja (un JWT, empieza por eyJ) va también en Authorization; la nueva (sb_secret_) solo en apikey.
const servicio = { apikey: SERVICE, ...(SERVICE.startsWith("eyJ") ? { Authorization: `Bearer ${SERVICE}` } : {}), "Content-Type": "application/json" };
const llamar = async (ruta, { method = "GET", headers = servicio, body } = {}) => {
  const res = await fetch(`${URL_BASE}${ruta}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  const texto = await res.text();
  let json = null;
  try { json = texto ? JSON.parse(texto) : null; } catch { /* texto plano */ }
  return { ok: res.ok, status: res.status, json, texto };
};
const rest = (ruta, opciones) => llamar(`/rest/v1/${ruta}`, opciones);
const rpc = (fn, args) => rest(`rpc/${fn}`, { method: "POST", body: args });
// Lo mismo, pero con la sesión de un jugador.
const comoJugador = (jugador, fn, args = {}) =>
  llamar(`/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: ANON, Authorization: `Bearer ${jugador.token}`, "Content-Type": "application/json" },
    body: args,
  });
const exigir = (r, que) => {
  if (!r.ok) throw new Error(`${que}: ${r.texto}`);
  return r.json;
};

const resultados = [];
const comprobar = (prueba, esperado, obtenido) => {
  resultados.push({ prueba, esperado: String(esperado), obtenido: String(obtenido), resultado: String(esperado) === String(obtenido) ? "OK" : "FALLA" });
};

const corrida = Date.now();
const creados = [];
const reglaId = crypto.randomUUID();

async function nuevoJugador(etiqueta) {
  const correo = `sobres-conc-${etiqueta}-${corrida}@prueba.local`;
  const clave = `Prueba-${corrida}-${Math.random().toString(36).slice(2)}`;
  const alta = await llamar("/auth/v1/admin/users", { method: "POST", body: { email: correo, password: clave, email_confirm: true } });
  if (!alta.ok || !alta.json?.id) throw new Error(`No se pudo crear el jugador de prueba: ${alta.texto}`);
  creados.push(alta.json.id);
  const sesion = await llamar("/auth/v1/token?grant_type=password", {
    method: "POST",
    headers: { apikey: ANON, "Content-Type": "application/json" },
    body: { email: correo, password: clave },
  });
  if (!sesion.ok || !sesion.json?.access_token) throw new Error(`No se pudo iniciar sesión con el jugador de prueba: ${sesion.texto}`);
  return { id: alta.json.id, token: sesion.json.access_token };
}

const fila = async (id) => exigir(await rest(`pack_rule_players?select=stored_count&id=eq.${id}`), "leer la programación")[0];
const reclamos = async (id) => exigir(await rest(`pack_rule_claims?select=id&player_row_id=eq.${id}`), "leer los reclamos").length;

try {
  const admin = exigir(await rest("profiles?select=id&is_admin=eq.true&order=created_at.asc&limit=1"), "buscar el admin")[0];
  if (!admin) throw new Error("No hay ninguna cuenta admin en Pruebas.");

  // Un tipo de sobre sin archivar y con cartas.
  const tipos = exigir(await rest("pack_types?select=id,allowed_set_ids&archived_at=is.null&order=name.asc"), "leer los tipos de sobre");
  let tipo = null;
  for (const t of tipos) {
    if (!t.allowed_set_ids?.length) continue;
    const cartas = exigir(await rest(`cards?select=id&is_active=eq.true&is_medal_reward=eq.false&set_id=in.(${t.allowed_set_ids.join(",")})&limit=1`), "leer cartas");
    if (cartas.length) { tipo = t.id; break; }
  }
  if (!tipo) throw new Error("No hay ningún tipo de sobre activo con cartas en Pruebas.");

  const jugador = await nuevoJugador("a");
  const crearFila = async (cantidad) => {
    const id = crypto.randomUUID();
    exigir(await rpc("admin_create_pack_schedule", {
      p_admin_id: admin.id, p_row_id: id, p_user_id: jugador.id,
      p_data: { pack_type_id: tipo, cadence: "every_days", every_days: 30, quantity: cantidad, first: "now" },
    }), "crear la programación");
    return id;
  };
  const reclamar = (id, veces) => Promise.all(Array.from({ length: veces }, () => comoJugador(jugador, "claim_scheduled_pack", { p_player_row_id: id })));
  const sinSobres = (r) => !r.ok && /No tienes sobres listos/.test(r.texto);

  // 1
  const uno = await crearFila(1);
  const dos = await reclamar(uno, 2);
  comprobar("Dos reclamos a la vez con 1 sobre: pasan", 1, dos.filter((r) => r.ok).length);
  comprobar("…y el otro dice que no hay sobres listos", 1, dos.filter(sinSobres).length);
  comprobar("…queda en 0 y con un solo reclamo", "0 · 1", `${(await fila(uno)).stored_count} · ${await reclamos(uno)}`);
  comprobar("…el que pasó recibió cartas", true, (dos.find((r) => r.ok)?.json?.cards?.length ?? 0) > 0);

  // 2
  const tres = await crearFila(3);
  const cinco = await reclamar(tres, 5);
  comprobar("Cinco reclamos a la vez con 3 sobres: pasan exactamente", 3, cinco.filter((r) => r.ok).length);
  comprobar("…los otros dos dicen que no hay sobres listos", 2, cinco.filter(sinSobres).length);
  comprobar("…queda en 0 y con tres reclamos", "0 · 3", `${(await fila(tres)).stored_count} · ${await reclamos(tres)}`);

  // 3. Regla solo para cuentas nuevas: nadie de los que ya existen recibe nada.
  const regla = {
    p_admin_id: admin.id, p_rule_id: reglaId,
    p_data: { name: `[CONCURRENCIA] ${corrida}`, pack_type_id: tipo, audience: "everyone", cadence: "every_days", every_days: 30, quantity: 1, first_immediately: true },
  };
  const guardados = await Promise.all([rpc("admin_save_pack_rule", regla), rpc("admin_save_pack_rule", regla)]);
  comprobar("La misma regla guardada dos veces a la vez: ninguna falla", 2, guardados.filter((r) => r.ok).length);
  comprobar("…queda una sola regla", 1, exigir(await rest(`pack_rules?select=id&name=eq.${encodeURIComponent(regla.p_data.name)}`), "leer la regla").length);

  // 4
  const nueva = await nuevoJugador("b");
  const cargas = await Promise.all(Array.from({ length: 5 }, () => comoJugador(nueva, "get_my_pack_schedules")));
  comprobar("Cinco cargas a la vez de una cuenta nueva: ninguna falla", 5, cargas.filter((r) => r.ok).length);
  const filas = exigir(await rest(`pack_rule_players?select=stored_count&rule_id=eq.${reglaId}&user_id=eq.${nueva.id}`), "leer las filas de la regla");
  comprobar("…una sola fila con un solo sobre", "1 · 1", `${filas.length} · ${filas[0]?.stored_count}`);
} catch (error) {
  comprobar("La prueba corrió completa", "sin errores", error.message);
} finally {
  for (const id of creados) await llamar(`/auth/v1/admin/users/${id}`, { method: "DELETE" });
  await rest(`pack_rule_players?rule_id=eq.${reglaId}`, { method: "DELETE" });
  await rest(`pack_rules?id=eq.${reglaId}`, { method: "DELETE" });
}

const restos = await rest(`pack_rules?select=id&id=eq.${reglaId}`);
comprobar("Sin datos: la regla temporal se borró", 0, restos.json?.length ?? "no se pudo leer");
let quedan = 0;
for (const id of creados) quedan += (await rest(`profiles?select=id&id=eq.${id}`)).json?.length ?? 1;
comprobar("Sin datos: cuentas de prueba que quedaron", 0, quedan);

console.table(resultados);
const fallas = resultados.filter((r) => r.resultado !== "OK").length;
console.log(fallas === 0 ? `Todo OK (${resultados.length} comprobaciones).` : `${fallas} FALLAS de ${resultados.length}.`);
process.exit(fallas === 0 ? 0 : 1);
