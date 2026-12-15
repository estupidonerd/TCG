-- ============================================================================
-- SOLO PARA PRUEBAS, NUNCA EN PRODUCCIÓN.
--
-- Ayuda para probar las pantallas de temporada en el proyecto de PRUEBAS (no es una prueba automática, y está
-- fuera de supabase/migrations a propósito: nunca se corre como migración).
--
-- Da monedas por el CAMINO NORMAL: public.grant_coins con el motivo daily_correct (el del reto diario), que sí
-- cuenta para la temporada (coin_reasons.counts_for_season = true). Por eso las monedas pasan por el libro de monedas,
-- suben el saldo y suman al total de la temporada abierta que contiene la hora del juego, exactamente como las ganaría
-- un jugador. (Los regalos y ajustes del admin NO suman a la temporada: para probar hace falta esto.)
--
-- Cómo usarlo:
--   1. Crea una temporada en /admin/retos/temporada (y, si hace falta, mueve el reloj en /admin/ajustes).
--   2. Cambia los DOS correos y los montos de la lista VALUES de más abajo por los de tus cuentas de prueba (hoy dice
--      correo-de-a y correo-de-b @ejemplo.com, con 300 y 120 monedas). Puedes agregar más filas.
--   3. Pégalo en el SQL Editor de PRUEBAS y córrelo. Cada ejecución suma una vez más (cada movimiento lleva una clave nueva).
--
-- Seguridad: se niega a correr si el reloj de pruebas no está permitido (allow_test_clock), que solo se enciende en el
-- proyecto de Pruebas. Si te dice que no, estás en el proyecto equivocado o el reloj está apagado en /admin/ajustes.
-- ============================================================================

do $guarda$
begin
  if not coalesce((select allow_test_clock from public.game_settings where id = true), false) then
    raise exception 'SOLO PARA PRUEBAS: este script se niega a correr porque el reloj de pruebas no está permitido en este proyecto (¿es producción?). No se hizo nada.';
  end if;
end
$guarda$;

select u.email, public.grant_coins(u.id, v.monto, 'daily_correct', 'prueba_ui', null, 'ui-' || gen_random_uuid()::text) as saldo_nuevo
from (values
  ('correo-de-a@ejemplo.com', 300),
  ('correo-de-b@ejemplo.com', 120)
) as v (correo, monto)
join auth.users u on lower(u.email) = lower(v.correo);
