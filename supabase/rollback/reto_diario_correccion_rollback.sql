-- ============================================================================
-- ROLLBACK de la corrección 20261015000000_daily_fix_hosts_agree: vuelve
-- daily_gen_hosts_agree a como quedó en la parte 2 (CON el error de «sin datos»).
-- Solo tiene sentido para probar el rollback; para borrar todo el reto diario usa
-- supabase/rollback/reto_diario_rollback.sql.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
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
  if not found then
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

commit;
