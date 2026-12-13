// ============================================================================
// PRUEBA DE CONCURRENCIA de la forja contra el proyecto de PRUEBAS.
// El SQL Editor usa una sola conexión y no puede mandar dos operaciones al mismo tiempo; este
// script sí: lanza varias llamadas a forge_cards a la vez por PostgREST (cada una es su propia
// conexión y su propia transacción), con la sesión de un jugador de mentira, igual que dos
// pestañas de un mismo jugador tocando «Forjar» en el mismo instante.
//
//   1. Dos forjas a la vez con LAS MISMAS cartas (4 copias; cada forja usa 3): pasa solo una.
//   2. Dos forjas a la vez con cartas de sobra pero sin ficha: pasa solo una (la gratis del día).
//   3. Tres forjas a la vez con 1 ficha: pasan dos (la gratis y la de la ficha); la ficha se gasta
//      una sola vez y las cartas se consumen solo dos veces.
//   4. Cinco forjas a la vez con 1 ficha: pasan dos y fallan tres.
//
// Cada prueba usa un jugador de mentira nuevo (se crea y se borra por la API de administración;
// al borrarlo se va todo lo suyo: cartas, forjas, monedas y fichas). No toca a ningún jugador real.
//
// Ninguna URL ni clave va escrita aquí: salen de variables de entorno. Se corre en una terminal
// de verdad, y las claves se piden sin mostrarlas y se borran al terminar (ver los pasos que te
// dio Claude). SOLO con el proyecto de PRUEBAS: el script se niega a correr si la dirección no es
// la de Pruebas.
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

const servicio = { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json" };
const llamar = async (ruta, { method = "GET", headers = servicio, body } = {}) => {
  const res = await fetch(`${URL_BASE}${ruta}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  const texto = await res.text();
  let json = null;
  try { json = texto ? JSON.parse(texto) : null; } catch { /* texto plano */ }
  return { ok: res.ok, status: res.status, json, texto };
};
const rest = (ruta, opciones) => llamar(`/rest/v1/${ruta}`, opciones);
const rpc = (fn, args) => rest(`rpc/${fn}`, { method: "POST", body: args });

const resultados = [];
const comprobar = (prueba, esperado, obtenido) => {
  resultados.push({ prueba, esperado: String(esperado), obtenido: String(obtenido), resultado: String(esperado) === String(obtenido) ? "OK" : "FALLA" });
};

const corrida = Date.now();
const creados = [];

// Un jugador de mentira con sesión (correo confirmado y contraseña).
async function nuevoJugador(etiqueta) {
  const correo = `forja-conc-${etiqueta}-${corrida}@prueba.local`;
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

const forjar = (jugador, cartaId, cantidad) =>
  llamar("/rest/v1/rpc/forge_cards", {
    method: "POST",
    headers: { apikey: ANON, Authorization: `Bearer ${jugador.token}`, "Content-Type": "application/json" },
    body: { p_inputs: [{ card_id: cartaId, quantity: cantidad }] },
  });

const cantidadDe = async (jugador, cartaId) =>
  (await rest(`user_cards?select=quantity&user_id=eq.${jugador.id}&card_id=eq.${cartaId}`)).json?.[0]?.quantity ?? 0;
const fichasDe = async (jugador) =>
  (await rest(`user_items?select=quantity&user_id=eq.${jugador.id}&item_key=eq.forge_token`)).json?.[0]?.quantity ?? 0;
const forjasDe = async (jugador) => (await rest(`forge_runs?select=id&user_id=eq.${jugador.id}`)).json?.length ?? 0;

try {
  // Una carta común, activa y sin variante cualquiera sirve de materia prima.
  const carta = (await rest("cards?select=id,name&is_active=eq.true&rarity=eq.comun&variant_of=is.null&limit=1")).json?.[0];
  if (!carta) throw new Error("No hay ninguna carta común activa en Pruebas para usar de prueba.");
  const dar = (jugador, cantidad) => rpc("increase_user_card", { p_user_id: jugador.id, p_card_id: carta.id, p_delta: cantidad });
  const dar_ficha = (jugador, cantidad) => rpc("grant_item", { p_user_id: jugador.id, p_item_key: "forge_token", p_qty: cantidad, p_reason: "prueba_forja" });
  const exitos = (rs) => rs.filter((r) => r.ok).length;
  const mensajes = (rs) => rs.filter((r) => !r.ok).map((r) => r.json?.message ?? r.texto);

  // 1. Dos forjas a la vez con las mismas cartas (4 copias, cada una usa 3).
  let j = await nuevoJugador("uno");
  await dar(j, 4);
  let rs = await Promise.all([forjar(j, carta.id, 3), forjar(j, carta.id, 3)]);
  comprobar("1. Dos forjas a la vez con las mismas cartas: pasa", 1, exitos(rs));
  comprobar("…la otra falla por falta de copias («hasta 0») o por no tener forja", 1, mensajes(rs).filter((m) => /hasta 0|sin_forja_disponible/.test(m)).length);
  comprobar("…las cartas se consumieron una sola vez (4 → 1)", 1, await cantidadDe(j, carta.id));
  comprobar("…y quedó una sola forja en el historial", 1, await forjasDe(j));

  // 2. Dos forjas a la vez con cartas de sobra (7 copias) y sin ficha: solo una es gratis.
  j = await nuevoJugador("dos");
  await dar(j, 7);
  rs = await Promise.all([forjar(j, carta.id, 3), forjar(j, carta.id, 3)]);
  comprobar("2. Dos forjas a la vez sin ficha: pasa", 1, exitos(rs));
  comprobar("…la otra falla con sin_forja_disponible", 1, mensajes(rs).filter((m) => /sin_forja_disponible/.test(m)).length);
  comprobar("…las cartas se consumieron una sola vez (7 → 4)", 4, await cantidadDe(j, carta.id));

  // 3. Tres forjas a la vez con 1 ficha (7 copias): pasan dos.
  j = await nuevoJugador("tres");
  await dar(j, 7);
  await dar_ficha(j, 1);
  rs = await Promise.all([forjar(j, carta.id, 3), forjar(j, carta.id, 3), forjar(j, carta.id, 3)]);
  comprobar("3. Tres forjas a la vez con 1 ficha: pasan", 2, exitos(rs));
  comprobar("…la ficha se gastó una sola vez (queda 0)", 0, await fichasDe(j));
  comprobar("…las cartas se consumieron dos veces (7 → 1)", 1, await cantidadDe(j, carta.id));
  comprobar("…y hay dos forjas en el historial, una extra", "2 · 1", `${await forjasDe(j)} · ${(await rest(`forge_runs?select=id&user_id=eq.${j.id}&used_extra=eq.true`)).json?.length ?? 0}`);

  // 4. Cinco forjas a la vez con 1 ficha (13 copias): pasan dos y fallan tres.
  j = await nuevoJugador("cuatro");
  await dar(j, 13);
  await dar_ficha(j, 1);
  rs = await Promise.all([1, 2, 3, 4, 5].map(() => forjar(j, carta.id, 3)));
  comprobar("4. Cinco forjas a la vez con 1 ficha: pasan", 2, exitos(rs));
  comprobar("…tres fallan con sin_forja_disponible", 3, mensajes(rs).filter((m) => /sin_forja_disponible/.test(m)).length);
  comprobar("…las cartas se consumieron solo dos veces (13 → 7)", 7, await cantidadDe(j, carta.id));
} catch (error) {
  console.error("La prueba se detuvo:", error.message);
  resultados.push({ prueba: "La prueba terminó sin errores", esperado: "sí", obtenido: `no: ${error.message}`, resultado: "FALLA" });
} finally {
  // Limpieza: al borrar el jugador se va todo lo suyo (cartas, forjas, monedas, fichas).
  for (const id of creados) await llamar(`/auth/v1/admin/users/${id}`, { method: "DELETE" });
}

// Que no haya quedado nada.
const restos = creados.length
  ? (await rest(`forge_runs?select=id&user_id=in.(${creados.join(",")})`)).json?.length ?? 0
  : 0;
const cuentas = creados.length
  ? (await rest(`profiles?select=id&id=in.(${creados.join(",")})`)).json?.length ?? 0
  : 0;
comprobar("Sin datos: forjas de prueba que quedaron", 0, restos);
comprobar("Sin datos: jugadores de prueba que quedaron", 0, cuentas);

console.table(resultados);
const fallas = resultados.filter((r) => r.resultado !== "OK").length;
console.log(fallas === 0 ? `Todo OK (${resultados.length} comprobaciones).` : `${fallas} FALLAS de ${resultados.length}.`);
