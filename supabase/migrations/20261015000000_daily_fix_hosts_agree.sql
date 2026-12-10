-- ============================================================================
-- RETO DIARIO (2.6), corrección de la parte 2: hosts_agree devolvía una pregunta rota
-- cuando NO había ningún episodio con la nota de Juan y la de Diego.
--
-- Causa: daily_gen_hosts_agree prueba dos veces con un FOR y después preguntaba
-- «if not found»; pero en PL/pgSQL un FOR deja FOUND en true si dio al menos una
-- vuelta, aunque la consulta de adentro no haya encontrado nada. Con datos normales
-- no se notaba. Sin episodios con las dos notas, armaba una pregunta con el texto
-- «¿Juan y Diego se pusieron de acuerdo en ?» y un episodio nulo. Lo cazó el script
-- datos_para_el_reto.sql con la tabla vacía. Ahora mira el episodio (e.id is null) y
-- devuelve null, que es lo que significa «sin datos» (ensure_daily_round salta ese
-- tipo y sigue con otro).
--
-- Solo reemplaza esa función (mismo nombre, mismos parámetros, mismos permisos). No
-- toca tablas ni columnas.
--
-- Rollback: supabase/rollback/reto_diario_correccion_rollback.sql (vuelve a la
-- versión de la parte 2, con el error).
-- ============================================================================

begin;

create or replace function public.daily_gen_hosts_agree(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_yes integer;
  v_no integer;
  v_want_yes boolean;
  v_try integer;
begin
  select count(*) filter (where correct_index = 0), count(*) filter (where correct_index = 1)
    into v_yes, v_no
  from (select correct_index from public.daily_questions where kind = 'hosts_agree' order by day desc, position desc limit 30) s;
  v_want_yes := case when v_yes < v_no then true when v_yes > v_no then false else random() < 0.5 end;

  -- Si no hay datos para la respuesta que toca, se prueba con la otra.
  for v_try in 1..2 loop
    select e2.*, (u.dist is not null) as reused into e
    from public.podcast_episodes e2
    left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
    where e2.id <> all (coalesce(p_used, '{}'::uuid[]))
      and e2.juan_score is not null and e2.diego_score is not null
      and (abs(e2.juan_score - e2.diego_score) <= 1) = v_want_yes
    order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
    limit 1;
    exit when found;
    v_want_yes := not v_want_yes;
  end loop;
  -- OJO: después de un FOR, FOUND queda en true aunque la consulta de adentro no haya
  -- encontrado nada; por eso se mira el episodio, no FOUND.
  if e.id is null then
    return null;
  end if;
  return jsonb_build_object(
    'kind', 'hosts_agree',
    'difficulty', 2,
    'prompt', '¿Juan y Diego se pusieron de acuerdo en ' || public.daily_work_label(e.id) || '?',
    'options', jsonb_build_array('Sí', 'No'),
    'correct_index', case when abs(e.juan_score - e.diego_score) <= 1 then 0 else 1 end,
    'fact', public.daily_episode_fact(e.id),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

revoke execute on function public.daily_gen_hosts_agree(date, uuid[]) from public, anon, authenticated;
grant execute on function public.daily_gen_hosts_agree(date, uuid[]) to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text := 'public.daily_gen_hosts_agree(date, uuid[])';
  v_abierta text;
begin
  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
  if v_abierta is not null or has_function_privilege('anon', f, 'execute')
     or has_function_privilege('authenticated', f, 'execute')
     or not has_function_privilege('service_role', f, 'execute') then
    raise exception 'La función % tiene que ser ejecutable SOLO por service_role. Se deshace todo.', f;
  end if;
  if position('e.id is null' in pg_get_functiondef(f::regprocedure)) = 0 then
    raise exception 'daily_gen_hosts_agree no quedó con la corrección. Se deshace todo.';
  end if;
  -- Sin episodios con las dos notas, tiene que dar null (se prueba con un día lejano; si
  -- hay datos, la función simplemente devuelve una pregunta bien armada).
  if exists (select 1 from public.podcast_episodes where juan_score is not null and diego_score is not null) then
    if public.daily_generate('hosts_agree', date '2099-01-01', '{}'::uuid[]) is null then
      raise exception 'Hay datos y hosts_agree no devolvió una pregunta. Se deshace todo.';
    end if;
  elsif public.daily_generate('hosts_agree', date '2099-01-01', '{}'::uuid[]) is not null then
    raise exception 'Sin datos, hosts_agree tiene que devolver null. Se deshace todo.';
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE
-- CASCADE ni SET NULL.
do $verificar_on_delete$
declare v_malas text;
begin
  select string_agg(c.conrelid::regclass::text || '.' || a.attname, ', ')
    into v_malas
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.contype = 'f'
    and c.connamespace = 'public'::regnamespace
    and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
    and c.confdeltype not in ('c', 'n');
  if v_malas is not null then
    raise exception 'Columnas que apuntan a usuarios sin ON DELETE CASCADE ni SET NULL: %. Decláralo en la migración (CASCADE si son datos del propio jugador, SET NULL si es historial compartido). Se deshace todo.', v_malas;
  end if;
end
$verificar_on_delete$;

commit;
