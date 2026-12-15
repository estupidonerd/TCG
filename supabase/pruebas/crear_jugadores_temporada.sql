-- ============================================================================
-- SOLO PARA PRUEBAS, NUNCA EN PRODUCCIÓN.
--
-- Crea 100 jugadores de PRUEBA con monedas repartidas en la temporada abierta, para ver la franja con muchos jugadores
-- (con 30 o más sale; este script deja 100 con totales entre 10 y 970, con unos pocos empates). Está fuera de
-- supabase/migrations a propósito: nunca se corre como migración.
--
-- Qué crea (todo se puede borrar con limpiar_jugadores_temporada.sql):
--   * 100 cuentas con correo temporada-test-001@prueba.local ... temporada-test-100@prueba.local y el nombre
--     «Prueba Temporada 001» ... «Prueba Temporada 100». Se crean por SQL en auth.users (así lo hacen también las
--     pruebas de base de datos); el perfil lo crea el disparador de siempre. No tienen contraseña ni método de acceso:
--     no se pueden iniciar sesión, solo existen para el ranking.
--   * Sus monedas, por el camino normal: public.grant_coins con el motivo daily_correct (que cuenta para la temporada),
--     así quedan en el libro de monedas y suman al total de la temporada, como si las hubieran ganado.
--
-- Cómo usarlo: crea una temporada abierta (o con fecha de fin) en /admin/retos/temporada, que contenga la hora del
-- juego, y corre este script en el SQL Editor de PRUEBAS. Si ya existen, se detiene: corre antes el de limpieza.
--
-- Seguridad: se niega a correr si el reloj de pruebas no está permitido (allow_test_clock), que solo se enciende en el
-- proyecto de Pruebas.
-- ============================================================================

do $crear$
declare
  v_season uuid;
  v_i integer;
  v_id uuid;
  v_total integer;
  v_label text;
begin
  if not coalesce((select allow_test_clock from public.game_settings where id = true), false) then
    raise exception 'SOLO PARA PRUEBAS: este script se niega a correr porque el reloj de pruebas no está permitido en este proyecto (¿es producción?). No se hizo nada.';
  end if;

  -- La misma temporada a la que suma grant_coins: abierta, que contiene la hora del juego.
  select id into v_season from public.seasons
  where starts_at <= public.game_now() and (ends_at is null or ends_at > public.game_now()) and closed_at is null
  limit 1;
  if v_season is null then
    raise exception 'Primero crea una temporada en /admin/retos/temporada que contenga la hora del juego (y, si hace falta, mueve el reloj en /admin/ajustes). No se hizo nada.';
  end if;
  if exists (select 1 from auth.users where email like 'temporada-test-%@prueba.local') then
    raise exception 'Ya existen jugadores de prueba de temporada. Corre primero limpiar_jugadores_temporada.sql. No se hizo nada.';
  end if;

  for v_i in 1..100 loop
    v_id := gen_random_uuid();
    v_label := lpad(v_i::text, 3, '0');
    insert into auth.users (id, email, raw_user_meta_data)
    values (v_id, 'temporada-test-' || v_label || '@prueba.local', jsonb_build_object('full_name', 'Prueba Temporada ' || v_label));
    update public.profiles set display_name = 'Prueba Temporada ' || v_label where id = v_id;
    -- Totales repartidos entre 10 y 970 (múltiplos de 10), con unos pocos empates.
    v_total := 10 * (1 + (v_i * 37) % 97);
    -- Los pares ganan en dos movimientos (para que el libro tenga más de uno).
    if v_i % 2 = 0 then
      perform public.grant_coins(v_id, v_total / 2, 'daily_correct', 'prueba_temporada', 'crear', 'temporada-test-' || v_label || '-a');
      perform public.grant_coins(v_id, v_total - v_total / 2, 'daily_correct', 'prueba_temporada', 'crear', 'temporada-test-' || v_label || '-b');
    else
      perform public.grant_coins(v_id, v_total, 'daily_correct', 'prueba_temporada', 'crear', 'temporada-test-' || v_label || '-a');
    end if;
  end loop;
end
$crear$;

-- Resumen: cuántos jugadores con monedas tiene ahora la temporada y los diez primeros de los de prueba.
select s.name as temporada, count(*) filter (where t.total > 0) as jugadores_con_monedas
from public.seasons s
join public.season_user_totals t on t.season_id = s.id
where s.starts_at <= public.game_now() and (s.ends_at is null or s.ends_at > public.game_now()) and s.closed_at is null
group by s.name;
