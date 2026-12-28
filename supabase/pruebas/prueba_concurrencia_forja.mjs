// ============================================================================
// PRUEBA DE CONCURRENCIA de la forja contra el proyecto de PRUEBAS.
// El SQL Editor usa una sola conexión y no puede mandar dos operaciones al mismo tiempo; este
// script sí: lanza varias llamadas a forge_cards a la vez por PostgREST (cada una es su propia
// conexión y su propia transacción), con la sesión de un jugador de mentira, igual que dos
// pestañas de un mismo jugador tocando «Forjar» en el mismo instante.
//
//   1. Dos forjas a la vez con LAS MISMAS cartas (4 copias; cada forja usa 3): pasa solo una.
//   2. Dos forjas a la vez con cartas de sobra: pasan las dos (no hay límite diario).
//   3. Tres forjas a la vez con 1 objeto: pasa solo una con el objeto, que se gasta una sola vez.
//   4. Cinco forjas a la vez con 2 objetos: pasan dos y fallan tres sin consumir cartas.
//
// Cada prueba usa un jugador de mentira nuevo (se crea y se borra por la API de administración;
// al borrarlo se va todo lo suyo: cartas, forjas, monedas y objetos). El objeto de forja de la prueba
// también se borra al final. No toca a ningún jugador real.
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

const forjar = (jugador, cartaId, cantidad, objetoId = null) =>
  llamar("/rest/v1/rpc/forge_cards", {
    method: "POST",
    headers: { apikey: ANON, Authorization: `Bearer ${jugador.token}`, "Content-Type": "application/json" },
    body: { p_inputs: [{ card_id: cartaId, quantity: cantidad }], p_item_id: objetoId },
  });

const cantidadDe = async (jugador, cartaId) =>
  (await rest(`user_cards?select=quantity&user_id=eq.${jugador.id}&card_id=eq.${cartaId}`)).json?.[0]?.quantity ?? 0;
const objetosDe = async (jugador, objetoId) =>
  (await rest(`user_items?select=quantity&user_id=eq.${jugador.id}&item_key=eq.forge_item:${objetoId}`)).json?.[0]?.quantity ?? 0;
const forjasDe = async (jugador) => (await rest(`forge_runs?select=id&user_id=eq.${jugador.id}`)).json?.length ?? 0;

let objetoId = null;

try {
  // Un objeto de prueba: un boost de rara (nunca devuelve una común, así las cuentas de cartas son exactas).
  const creado = await rpc("admin_save_forge_item", {
    p_id: null, p_name: `Concurrencia ${corrida}`, p_image_url: null, p_mode: "boost", p_target: "rare",
    p_multiplier: 2, p_points: null, p_max_quantity: null, p_active: true,
  });
  if (!creado.ok || !creado.json?.id) throw new Error(`No se pudo crear el objeto de prueba: ${creado.texto}`);
  objetoId = creado.json.id;

  // Una carta común, activa y sin variante cualquiera sirve de materia prima.
  const carta = (await rest("cards?select=id,name&is_active=eq.true&rarity=eq.comun&variant_of=is.null&is_secret=eq.false&is_medal_reward=eq.false&limit=1")).json?.[0];
  if (!carta) throw new Error("No hay ninguna carta común activa en Pruebas para usar de prueba.");
  const dar = (jugador, cantidad) => rpc("increase_user_card", { p_user_id: jugador.id, p_card_id: carta.id, p_delta: cantidad });
  const darObjeto = (jugador, cantidad) =>
    rpc("grant_item", { p_user_id: jugador.id, p_item_key: `forge_item:${objetoId}`, p_qty: cantidad, p_reason: "prueba_forja" });
  const conObjeto = async (jugador) =>
    (await rest(`forge_runs?select=id&user_id=eq.${jugador.id}&item_id=eq.${objetoId}`)).json?.length ?? 0;
  const exitos = (rs) => rs.filter((r) => r.ok).length;
  const mensajes = (rs) => rs.filter((r) => !r.ok).map((r) => r.json?.message ?? r.texto);

  // 1. Dos forjas a la vez con las mismas cartas (4 copias, cada una usa 3).
  let j = await nuevoJugador("uno");
  await dar(j, 4);
  let rs = await Promise.all([forjar(j, carta.id, 3), forjar(j, carta.id, 3)]);
  comprobar("1. Dos forjas a la vez con las mismas cartas: pasa", 1, exitos(rs));
  comprobar("…la otra falla por falta de copias («hasta 0»)", 1, mensajes(rs).filter((m) => /hasta 0/.test(m)).length);
  comprobar("…las cartas se consumieron una sola vez (4 → 1)", 1, await cantidadDe(j, carta.id));
  comprobar("…y quedó una sola forja en el historial", 1, await forjasDe(j));

  // 2. Dos forjas a la vez con cartas de sobra (7 copias): sin límite diario, pasan las dos.
  j = await nuevoJugador("dos");
  await dar(j, 7);
  rs = await Promise.all([forjar(j, carta.id, 3), forjar(j, carta.id, 3)]);
  comprobar("2. Dos forjas a la vez con cartas de sobra: pasan", 2, exitos(rs));
  comprobar("…las cartas se consumieron dos veces (7 → 1)", 1, await cantidadDe(j, carta.id));
  comprobar("…y hay dos forjas en el historial", 2, await forjasDe(j));

  // 3. Tres forjas a la vez con el mismo objeto y solo 1 unidad (10 copias).
  j = await nuevoJugador("tres");
  await dar(j, 10);
  await darObjeto(j, 1);
  rs = await Promise.all([1, 2, 3].map(() => forjar(j, carta.id, 3, objetoId)));
  comprobar("3. Tres forjas a la vez con 1 objeto: pasa", 1, exitos(rs));
  comprobar("…las otras dos fallan con item_insuficiente", 2, mensajes(rs).filter((m) => /item_insuficiente/.test(m)).length);
  comprobar("…el objeto se gastó una sola vez (queda 0)", 0, await objetosDe(j, objetoId));
  comprobar("…las cartas se consumieron una sola vez (10 → 7)", 7, await cantidadDe(j, carta.id));
  comprobar("…y la única forja guardó el objeto", "1 · 1", `${await forjasDe(j)} · ${await conObjeto(j)}`);

  // 4. Cinco forjas a la vez con 2 unidades (16 copias): pasan dos y fallan tres.
  j = await nuevoJugador("cuatro");
  await dar(j, 16);
  await darObjeto(j, 2);
  rs = await Promise.all([1, 2, 3, 4, 5].map(() => forjar(j, carta.id, 3, objetoId)));
  comprobar("4. Cinco forjas a la vez con 2 objetos: pasan", 2, exitos(rs));
  comprobar("…tres fallan con item_insuficiente", 3, mensajes(rs).filter((m) => /item_insuficiente/.test(m)).length);
  comprobar("…las cartas se consumieron solo dos veces (16 → 10)", 10, await cantidadDe(j, carta.id));
} catch (error) {
  console.error("La prueba se detuvo:", error.message);
  resultados.push({ prueba: "La prueba terminó sin errores", esperado: "sí", obtenido: `no: ${error.message}`, resultado: "FALLA" });
} finally {
  // Limpieza: al borrar el jugador se va todo lo suyo (cartas, forjas, monedas y objetos).
  for (const id of creados) await llamar(`/auth/v1/admin/users/${id}`, { method: "DELETE" });
  if (objetoId) {
    await rest(`forge_items?id=eq.${objetoId}`, { method: "DELETE" });
    await rest(`item_catalog?item_key=eq.forge_item:${objetoId}`, { method: "DELETE" });
  }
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
comprobar("Sin datos: objeto de prueba que quedó", 0, objetoId ? (await rest(`forge_items?select=id&id=eq.${objetoId}`)).json?.length ?? 0 : 0);

console.table(resultados);
const fallas = resultados.filter((r) => r.resultado !== "OK").length;
console.log(fallas === 0 ? `Todo OK (${resultados.length} comprobaciones).` : `${fallas} FALLAS de ${resultados.length}.`);
