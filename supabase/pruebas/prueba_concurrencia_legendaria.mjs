// ============================================================================
// PRUEBA DE CONCURRENCIA de la legendaria por ciclos contra el proyecto de PRUEBAS.
// El SQL Editor usa una sola conexión y no puede mandar dos compras al mismo tiempo; este script
// sí: lanza varias llamadas a buy_shop_item a la vez por PostgREST (cada una es su propia conexión
// y su propia transacción), con la sesión de jugadores de mentira, igual que dos pestañas del mismo
// jugador tocando «Comprar» en el mismo instante.
//
//   1. Un mismo jugador, cuatro compras de la legendaria a la vez: pasa una sola, a las otras tres les
//      sale «ya_la_compraste» y el saldo baja una sola vez (el precio de prueba).
//   2. Cinco jugadores distintos comprando la misma legendaria a la vez: pasan los cinco (una por jugador
//      y ciclo; no hay stock), cada uno paga una sola vez.
//   3. Un jugador que compra la legendaria y abre un sobre de la tienda a la vez: las monedas cuadran
//      (saldo = inicial − precios) y ninguna llamada muere por un interbloqueo («deadlock»).
//   4. Un admin cambiando la carta del ciclo mientras un jugador compra: o se compra la carta vieja y el
//      cambio se rechaza («ya tiene compras»), o se cambia antes y se compra la nueva; nunca se cobra una
//      carta y se entrega otra.
//
// El ciclo de prueba es uno lejano en el futuro (el número 30) y su artículo se crea con el mismo
// admin_set_legendary_cycle que usa la pantalla; como el ciclo no es el actual, la compra se prueba
// moviendo el reloj de pruebas (game_settings.test_clock_offset_minutes) a la mitad de ese ciclo, y al
// terminar se devuelve el reloj a como estaba. Los jugadores de mentira, la carta de mentira y los
// artículos se borran al terminar. No toca a ningún jugador real.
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
// Ciclo de prueba: el 30 (unos 2 años adelante). El reloj de pruebas solo admite ±5 años, así que no puede
// ser más lejano; el 30 queda fuera de los 13 ciclos que se ven en la pantalla del admin.
const CICLO = 30;
const PRECIO = 300;
const jugadoresCreados = [];
const cartasCreadas = [];
let ajustesAntes = null;

async function nuevoJugador(etiqueta, monedas) {
  const correo = `leg-conc-${etiqueta}-${corrida}@prueba.local`;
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
  const g = await rpc("grant_coins", { p_user_id: jugador.id, p_amount: monedas, p_reason: "admin_gift", p_ref_type: "prueba", p_ref_id: "leg-conc", p_idem_key: `leg-conc-${etiqueta}-${corrida}` });
  if (!g.ok) throw new Error(`No se pudieron dar monedas: ${g.texto}`);
  return jugador;
}

const comoJugador = (jugador, fn, args) =>
  llamar(`/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: ANON, Authorization: `Bearer ${jugador.token}`, "Content-Type": "application/json" },
    body: args,
  });
const comprar = (jugador, articulo) => comoJugador(jugador, "buy_shop_item", { p_item_id: articulo });

const saldoDe = async (j) => (await rest(`user_wallets?select=balance&user_id=eq.${j.id}`)).json?.[0]?.balance ?? 0;
const comprasDe = async (j) => (await rest(`shop_purchases?select=id&user_id=eq.${j.id}`)).json?.length ?? 0;
const exitos = (rs) => rs.filter((r) => r.ok).length;
const mensajes = (rs) => rs.filter((r) => !r.ok).map((r) => r.json?.message ?? r.texto);

// Pone el reloj de pruebas a las 12:00 (Colombia) del día de juego dado: offset en minutos desde ahora.
async function ponerReloj(fechaIso) {
  const objetivo = new Date(`${fechaIso}T12:00:00-05:00`).getTime();
  const minutos = Math.round((objetivo - Date.now()) / 60000);
  const r = await rest("game_settings?id=eq.true", { method: "PATCH", body: { allow_test_clock: true, test_clock_offset_minutes: minutos } });
  if (!r.ok) throw new Error(`No se pudo mover el reloj de pruebas: ${r.texto}`);
}

try {
  // Guarda los ajustes del reloj para devolverlos al terminar.
  ajustesAntes = (await rest("game_settings?select=allow_test_clock,test_clock_offset_minutes,legendary_cycle_start&id=eq.true")).json?.[0];
  if (!ajustesAntes) throw new Error("No se pudieron leer los ajustes del juego.");

  // La fecha de la mitad del ciclo de prueba: inicio + 28 × (CICLO − 1) + 14 días.
  const inicio = new Date(`${ajustesAntes.legendary_cycle_start}T00:00:00Z`);
  const mitad = new Date(inicio.getTime() + (28 * (CICLO - 1) + 14) * 86400000).toISOString().slice(0, 10);

  // Dos cartas de mentira (activas, de una expansión activa) para el ciclo.
  const expansion = (await rest("card_sets?select=id&is_active=eq.true&limit=1")).json?.[0];
  if (!expansion) throw new Error("No hay ninguna expansión activa en Pruebas para usar de prueba.");
  const crearCarta = async (etiqueta) => {
    const r = await rest("cards", {
      method: "POST",
      headers: { ...servicio, Prefer: "return=representation" },
      body: { set_id: expansion.id, slug: `leg-conc-${etiqueta}-${corrida}`, name: `LEG CONC ${etiqueta} ${corrida}`, rarity: "legendaria", power: 1, sort_order: 99900, is_active: true },
    });
    if (!r.ok || !r.json?.[0]?.id) throw new Error(`No se pudo crear la carta de prueba: ${r.texto}`);
    cartasCreadas.push(r.json[0].id);
    return r.json[0].id;
  };
  const cartaA = await crearCarta("a");
  const cartaB = await crearCarta("b");

  await ponerReloj(mitad);
  const poner = async (carta) => {
    const r = await rpc("admin_set_legendary_cycle", { p_cycle_number: CICLO, p_card_id: carta, p_price: PRECIO, p_banner_url: null });
    if (!r.ok) throw new Error(`No se pudo poner la legendaria del ciclo de prueba: ${r.texto}`);
    return r.json;
  };
  const ciclo = await poner(cartaA);
  const articulo = ciclo.item_id;
  comprobar("0. El ciclo de prueba quedó activo (con el reloj en su mitad)", "activa", ciclo.status);

  // 1. Un mismo jugador, cuatro compras a la vez.
  let j = await nuevoJugador("uno", 1000);
  let rs = await Promise.all([1, 2, 3, 4].map(() => comprar(j, articulo)));
  comprobar("1. Un jugador, cuatro compras a la vez: pasa", 1, exitos(rs));
  comprobar("…a las otras tres les sale «ya_la_compraste»", 3, mensajes(rs).filter((m) => m === "ya_la_compraste").length);
  comprobar("…se cobró una sola vez, hay una sola compra y la carta tiene cantidad 1", `${1000 - PRECIO} · 1 · 1`,
    `${await saldoDe(j)} · ${await comprasDe(j)} · ${(await rest(`user_cards?select=quantity&user_id=eq.${j.id}&card_id=eq.${cartaA}`)).json?.[0]?.quantity ?? 0}`);

  // 2. Cinco jugadores a la vez.
  const cinco = [];
  for (let i = 0; i < 5; i++) cinco.push(await nuevoJugador(`c${i}`, 1000));
  rs = await Promise.all(cinco.map((p) => comprar(p, articulo)));
  comprobar("2. Cinco jugadores a la vez: pasan los cinco", 5, exitos(rs));
  const saldos = await Promise.all(cinco.map(saldoDe));
  comprobar("…cada uno pagó una sola vez", 5, saldos.filter((s) => s === 1000 - PRECIO).length);

  // 3. Comprar la legendaria y abrir un sobre de la tienda a la vez (mismo jugador).
  const sobreTipo = (await rest("pack_types?select=id,rarity_weights,guaranteed_rarity&archived_at=is.null&limit=50")).json
    ?.find((t) => !(Number(t.rarity_weights?.legendaria ?? 0) > 0) && t.guaranteed_rarity !== "legendaria");
  if (sobreTipo) {
    const art = await rpc("admin_upsert_shop_item", {
      p_id: null, p_kind: "pack", p_title: `Conc legendaria sobre ${corrida}`, p_description: null, p_image_url: null,
      p_ref_id: sobreTipo.id, p_quantity: 1, p_config: null, p_price: 50, p_active: true, p_starts_at: null, p_ends_at: null,
      p_global_stock: null, p_per_user_limit: null, p_per_user_period: null, p_sort_order: 0,
    });
    if (art.ok && art.json?.id) {
      let interbloqueos = 0;
      let descuadres = 0;
      for (let ronda = 0; ronda < 4; ronda++) {
        const p = await nuevoJugador(`m${ronda}`, 1000);
        const tanda = await Promise.all([comprar(p, articulo), comprar(p, art.json.id), comprar(p, articulo)]);
        interbloqueos += tanda.filter((r) => /deadlock/i.test(r.texto)).length;
        const compras = (await rest(`shop_purchases?select=price_paid&user_id=eq.${p.id}`)).json ?? [];
        const gastado = compras.reduce((a, c) => a + c.price_paid, 0);
        if ((await saldoDe(p)) !== 1000 - gastado) descuadres++;
      }
      comprobar("3. Legendaria y sobre a la vez (4 rondas): llamadas muertas por interbloqueo", 0, interbloqueos);
      comprobar("…rondas donde las monedas no cuadran", 0, descuadres);
      await rpc("admin_delete_shop_item", { p_id: art.json.id });
    } else {
      comprobar("3. Se pudo crear el sobre de prueba de la tienda", "sí", `no: ${art.texto}`);
    }
  } else {
    comprobar("3. Hay un tipo de sobre sin legendarias para usar de prueba", "sí", "no");
  }

  // 4. Un admin cambia la carta mientras un jugador compra (en un ciclo sin compras: el 31).
  const CICLO2 = CICLO + 1;
  const mitad2 = new Date(inicio.getTime() + (28 * (CICLO2 - 1) + 14) * 86400000).toISOString().slice(0, 10);
  await ponerReloj(mitad2);
  const c2 = await rpc("admin_set_legendary_cycle", { p_cycle_number: CICLO2, p_card_id: cartaA, p_price: PRECIO, p_banner_url: null });
  if (!c2.ok) throw new Error(`No se pudo poner el ciclo 2 de prueba: ${c2.texto}`);
  const art2 = c2.json.item_id;
  const p4 = await nuevoJugador("x", 1000);
  const [compra, cambio] = await Promise.all([
    comprar(p4, art2),
    rpc("admin_set_legendary_cycle", { p_cycle_number: CICLO2, p_card_id: cartaB, p_price: PRECIO, p_banner_url: null }),
  ]);
  // Sin las cartas de medalla: un jugador nuevo puede ganar una medalla (con su carta) al recibir la primera.
  const entregadas = (await rest(`user_cards?select=card_id,cards!inner(is_medal_reward)&user_id=eq.${p4.id}&cards.is_medal_reward=eq.false`))
    .json?.map((c) => c.card_id) ?? [];
  const cartaFinal = (await rest(`shop_items?select=ref_id&id=eq.${art2}`)).json?.[0]?.ref_id;
  // Si el cambio llegó primero, el artículo quedó con la carta B y se entregó la B; si la compra llegó
  // primero, el cambio se rechazó y se entregó la A. En los dos casos, la carta entregada es la que el
  // artículo tiene al final.
  comprobar("4. Cambio de carta y compra a la vez: la compra pasa", 1, exitos([compra]));
  comprobar("…se entregó una sola carta y es la misma que el artículo tiene al final", "1 · sí",
    `${entregadas.length} · ${entregadas[0] === cartaFinal ? "sí" : "no"}`);
  comprobar("…y si el cambio se rechazó fue por «ya tiene compras»", "sí",
    cambio.ok || /ya tiene compras/.test(cambio.json?.message ?? cambio.texto) ? "sí" : `no: ${cambio.texto}`);
} catch (error) {
  console.error("La prueba se detuvo:", error.message);
  resultados.push({ prueba: "La prueba terminó sin errores", esperado: "sí", obtenido: `no: ${error.message}`, resultado: "FALLA" });
} finally {
  // Limpieza: el reloj como estaba, los jugadores (se van sus compras, monedas, cartas e inventario),
  // los artículos de la legendaria de prueba y las cartas de prueba.
  try {
    if (ajustesAntes) {
      await rest("game_settings?id=eq.true", { method: "PATCH", body: { allow_test_clock: ajustesAntes.allow_test_clock, test_clock_offset_minutes: ajustesAntes.test_clock_offset_minutes } });
    }
  } catch { /* se informa abajo */ }
  for (const id of jugadoresCreados) await llamar(`/auth/v1/admin/users/${id}`, { method: "DELETE" });
  const arts = (await rest(`shop_items?select=id&kind=eq.legendary&ref_id=in.(${cartasCreadas.join(",") || "00000000-0000-0000-0000-000000000000"})`)).json ?? [];
  for (const a of arts) await rpc("admin_delete_shop_item", { p_id: a.id });
  for (const id of cartasCreadas) await rest(`cards?id=eq.${id}`, { method: "DELETE" });
}

// Que no haya quedado nada.
const lista = jugadoresCreados.join(",");
const cuentas = jugadoresCreados.length ? (await rest(`profiles?select=id&id=in.(${lista})`)).json?.length ?? 0 : 0;
const compras = jugadoresCreados.length ? (await rest(`shop_purchases?select=id&user_id=in.(${lista})`)).json?.length ?? 0 : 0;
const cartas = cartasCreadas.length ? (await rest(`cards?select=id&id=in.(${cartasCreadas.join(",")})`)).json?.length ?? 0 : 0;
const articulos = cartasCreadas.length ? (await rest(`shop_items?select=id&kind=eq.legendary&ref_id=in.(${cartasCreadas.join(",")})`)).json?.length ?? 0 : 0;
const ajustesDespues = (await rest("game_settings?select=allow_test_clock,test_clock_offset_minutes&id=eq.true")).json?.[0];
comprobar("Sin datos: jugadores de prueba que quedaron", 0, cuentas);
comprobar("Sin datos: compras de prueba que quedaron", 0, compras);
comprobar("Sin datos: cartas de prueba que quedaron", 0, cartas);
comprobar("Sin datos: artículos de la legendaria de prueba que quedaron", 0, articulos);
comprobar("El reloj de pruebas quedó como estaba", `${ajustesAntes?.allow_test_clock}/${ajustesAntes?.test_clock_offset_minutes}`, `${ajustesDespues?.allow_test_clock}/${ajustesDespues?.test_clock_offset_minutes}`);

console.table(resultados);
const fallas = resultados.filter((r) => r.resultado !== "OK").length;
console.log(fallas === 0 ? `Todo OK (${resultados.length} comprobaciones).` : `${fallas} FALLAS de ${resultados.length}.`);
