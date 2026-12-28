// ============================================================================
// PRUEBA DE CONCURRENCIA de la tienda contra el proyecto de PRUEBAS.
// El SQL Editor usa una sola conexión y no puede mandar dos compras al mismo tiempo; este script
// sí: lanza varias llamadas a buy_shop_item a la vez por PostgREST (cada una es su propia conexión
// y su propia transacción), con la sesión de jugadores de mentira, igual que varias personas (o
// varias pestañas) tocando «Comprar» en el mismo instante.
//
//   1. Stock general 1 y cinco jugadores comprando a la vez: compra uno solo, a los otros cuatro
//      les sale «agotado» y a ellos no se les cobra nada.
//   2. Límite de 1 por día y un mismo jugador comprando cuatro veces a la vez: pasa una sola y se
//      cobra una sola vez.
//   3. Un mismo jugador con una compra de escudos y otra de forja extra a la vez: pasan las dos y
//      cada cobro es uno solo.
//   4. Un mismo jugador comprando y forjando a la vez (seis rondas): ninguna llamada muere por un
//      interbloqueo («deadlock») y las monedas cuadran (saldo = inicial − compra + consuelo).
//
// Cada prueba usa jugadores de mentira nuevos (se crean y se borran por la API de administración;
// al borrarlos se va todo lo suyo: cartas, compras, monedas e inventario) y artículos de mentira
// que también se borran al terminar. No toca a ningún jugador real ni a ningún artículo real.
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
const jugadoresCreados = [];
const articulosCreados = [];

async function nuevoJugador(etiqueta, monedas) {
  const correo = `tienda-conc-${etiqueta}-${corrida}@prueba.local`;
  const clave = `Prueba-${corrida}-${Math.random().toString(36).slice(2)}`;
  const alta = await llamar("/auth/v1/admin/users", { method: "POST", body: { email: correo, password: clave, email_confirm: true } });
  if (!alta.ok || !alta.json?.id) throw new Error(`No se pudo crear el jugador de prueba: ${alta.texto}`);
  jugadoresCreados.push(alta.json.id);
  const sesion = await llamar("/auth/v1/token?grant_type=password", {
    method: "POST",
    headers: { apikey: ANON, "Content-Type": "application/json" },
    body: { email: correo, password: clave },
  });
  if (!sesion.ok || !sesion.json?.access_token) throw new Error(`No se pudo iniciar sesión con el jugador de prueba: ${sesion.texto}`);
  const jugador = { id: alta.json.id, token: sesion.json.access_token };
  if (monedas > 0) {
    const g = await rpc("grant_coins", { p_user_id: jugador.id, p_amount: monedas, p_reason: "admin_gift", p_ref_type: "prueba", p_ref_id: "tienda-conc", p_idem_key: `tienda-conc-${etiqueta}-${corrida}` });
    if (!g.ok) throw new Error(`No se pudieron dar monedas: ${g.texto}`);
  }
  return jugador;
}

const comoJugador = (jugador, fn, args) =>
  llamar(`/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: ANON, Authorization: `Bearer ${jugador.token}`, "Content-Type": "application/json" },
    body: args,
  });
const comprar = (jugador, articulo) => comoJugador(jugador, "buy_shop_item", { p_item_id: articulo });

async function nuevoArticulo(kind, titulo, precio, opciones = {}) {
  const r = await rpc("admin_upsert_shop_item", {
    p_id: null, p_kind: kind, p_title: `${titulo} ${corrida}`, p_description: null, p_image_url: null,
    p_ref_id: opciones.ref ?? null, p_quantity: opciones.cantidad ?? 1, p_config: opciones.config ?? null, p_price: precio, p_active: true,
    p_starts_at: null, p_ends_at: null, p_global_stock: opciones.stock ?? null,
    p_per_user_limit: opciones.limite ?? null, p_per_user_period: opciones.periodo ?? null, p_sort_order: 0,
  });
  if (!r.ok || !r.json?.id) throw new Error(`No se pudo crear el artículo de prueba: ${r.texto}`);
  articulosCreados.push(r.json.id);
  return r.json.id;
}

const saldoDe = async (jugador) =>
  (await rest(`user_wallets?select=balance&user_id=eq.${jugador.id}`)).json?.[0]?.balance ?? 0;
const comprasDe = async (jugador) => (await rest(`shop_purchases?select=id&user_id=eq.${jugador.id}`)).json?.length ?? 0;
const exitos = (rs) => rs.filter((r) => r.ok).length;
const mensajes = (rs) => rs.filter((r) => !r.ok).map((r) => r.json?.message ?? r.texto);

let objetoId = null;

try {
  // El objeto de forja que se vende en las pruebas 2 a 4.
  const creado = await rpc("admin_save_forge_item", {
    p_id: null, p_name: `Concurrencia tienda ${corrida}`, p_image_url: null, p_mode: "safe", p_target: null,
    p_multiplier: null, p_points: null, p_max_quantity: null, p_active: true,
  });
  if (!creado.ok || !creado.json?.id) throw new Error(`No se pudo crear el objeto de prueba: ${creado.texto}`);
  objetoId = creado.json.id;

  // 1. Stock general 1 y cinco jugadores a la vez.
  const escudo = await nuevoArticulo("shield", "Concurrencia stock", 100, { stock: 1 });
  const cinco = [];
  for (let i = 0; i < 5; i++) cinco.push(await nuevoJugador(`s${i}`, 1000));
  let rs = await Promise.all(cinco.map((j) => comprar(j, escudo)));
  comprobar("1. Stock 1 con cinco jugadores a la vez: compra", 1, exitos(rs));
  comprobar("…a los otros cuatro les sale «agotado»", 4, mensajes(rs).filter((m) => m === "agotado").length);
  const saldos = await Promise.all(cinco.map(saldoDe));
  comprobar("…solo un jugador pagó (saldos: uno en 900 y cuatro en 1000)", "1 · 4", `${saldos.filter((s) => s === 900).length} · ${saldos.filter((s) => s === 1000).length}`);
  comprobar("…vendidas 1 y una sola compra registrada", "1 · 1",
    `${(await rest(`shop_items?select=global_sold&id=eq.${escudo}`)).json?.[0]?.global_sold} · ${(await rest(`shop_purchases?select=id&item_id=eq.${escudo}`)).json?.length}`);

  // 2. Límite de 1 por día, un mismo jugador, cuatro compras a la vez.
  const diario = await nuevoArticulo("forge_item", "Concurrencia límite", 100, { ref: objetoId, limite: 1, periodo: "day" });
  let j = await nuevoJugador("limite", 1000);
  rs = await Promise.all([1, 2, 3, 4].map(() => comprar(j, diario)));
  comprobar("2. Límite de 1 por día y cuatro compras a la vez: pasa", 1, exitos(rs));
  comprobar("…las otras tres fallan con limite_alcanzado", 3, mensajes(rs).filter((m) => m === "limite_alcanzado").length);
  comprobar("…se cobró una sola vez (saldo 900) y hay una sola compra", "900 · 1", `${await saldoDe(j)} · ${await comprasDe(j)}`);

  // 3. Escudo y objeto de forja a la vez, mismo jugador.
  const escudo2 = await nuevoArticulo("shield", "Concurrencia escudo", 50);
  const ficha2 = await nuevoArticulo("forge_item", "Concurrencia objeto", 70, { ref: objetoId });
  j = await nuevoJugador("mezcla", 1000);
  rs = await Promise.all([comprar(j, escudo2), comprar(j, ficha2)]);
  comprobar("3. Escudo y objeto de forja a la vez: pasan las dos", 2, exitos(rs));
  comprobar("…saldo 880 (1000 − 50 − 70) y dos compras", "880 · 2", `${await saldoDe(j)} · ${await comprasDe(j)}`);

  // 4. Comprar y forjar a la vez, seis rondas con jugadores nuevos.
  const carta = (await rest("cards?select=id&is_active=eq.true&rarity=eq.comun&variant_of=is.null&is_secret=eq.false&is_medal_reward=eq.false&limit=1")).json?.[0];
  if (!carta) throw new Error("No hay ninguna carta común activa en Pruebas para usar de prueba.");
  const ficha4 = await nuevoArticulo("forge_item", "Concurrencia compra y forja", 80, { ref: objetoId });
  let interbloqueos = 0;
  let descuadres = 0;
  let forjasHechas = 0;
  for (let ronda = 0; ronda < 6; ronda++) {
    const p = await nuevoJugador(`f${ronda}`, 1000);
    await rpc("increase_user_card", { p_user_id: p.id, p_card_id: carta.id, p_delta: 4 });
    const tanda = await Promise.all([
      comprar(p, ficha4),
      comoJugador(p, "forge_cards", { p_inputs: [{ card_id: carta.id, quantity: 3 }] }),
      comprar(p, ficha4),
    ]);
    interbloqueos += tanda.filter((r) => /deadlock/i.test(r.texto)).length;
    const compras = await comprasDe(p);
    const consuelo = ((await rest(`forge_runs?select=coins_returned&user_id=eq.${p.id}`)).json ?? []).reduce((a, r) => a + r.coins_returned, 0);
    forjasHechas += (await rest(`forge_runs?select=id&user_id=eq.${p.id}`)).json?.length ?? 0;
    if ((await saldoDe(p)) !== 1000 - 80 * compras + consuelo) descuadres++;
  }
  comprobar("4. Comprar y forjar a la vez (6 rondas): llamadas muertas por interbloqueo", 0, interbloqueos);
  comprobar("…rondas donde las monedas no cuadran (saldo = 1000 − compras + consuelo)", 0, descuadres);
  comprobar("…y en cada ronda la forja se hizo (6 forjas)", 6, forjasHechas);
} catch (error) {
  console.error("La prueba se detuvo:", error.message);
  resultados.push({ prueba: "La prueba terminó sin errores", esperado: "sí", obtenido: `no: ${error.message}`, resultado: "FALLA" });
} finally {
  // Limpieza: primero los jugadores (se van sus compras, monedas, cartas e inventario) y luego los artículos.
  for (const id of jugadoresCreados) await llamar(`/auth/v1/admin/users/${id}`, { method: "DELETE" });
  for (const id of articulosCreados) await rpc("admin_delete_shop_item", { p_id: id });
  if (objetoId) {
    await rest(`forge_items?id=eq.${objetoId}`, { method: "DELETE" });
    await rest(`item_catalog?item_key=eq.forge_item:${objetoId}`, { method: "DELETE" });
  }
}

// Que no haya quedado nada.
const lista = jugadoresCreados.join(",");
const cuentas = jugadoresCreados.length ? (await rest(`profiles?select=id&id=in.(${lista})`)).json?.length ?? 0 : 0;
const compras = jugadoresCreados.length ? (await rest(`shop_purchases?select=id&user_id=in.(${lista})`)).json?.length ?? 0 : 0;
const articulos = articulosCreados.length ? (await rest(`shop_items?select=id&id=in.(${articulosCreados.join(",")})`)).json?.length ?? 0 : 0;
comprobar("Sin datos: jugadores de prueba que quedaron", 0, cuentas);
comprobar("Sin datos: compras de prueba que quedaron", 0, compras);
comprobar("Sin datos: artículos de prueba que quedaron", 0, articulos);
comprobar("Sin datos: objeto de prueba que quedó", 0, objetoId ? (await rest(`forge_items?select=id&id=eq.${objetoId}`)).json?.length ?? 0 : 0);

console.table(resultados);
const fallas = resultados.filter((r) => r.resultado !== "OK").length;
console.log(fallas === 0 ? `Todo OK (${resultados.length} comprobaciones).` : `${fallas} FALLAS de ${resultados.length}.`);
