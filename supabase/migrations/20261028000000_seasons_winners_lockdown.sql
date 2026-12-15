-- ============================================================================
-- TEMPORADAS: cerrar la lectura directa de season_winners.
--
-- En la parte 1, los jugadores podían leer season_winners de las temporadas anunciadas (política
-- season_winners_select_announced). Eso dejaba leer por la API todas sus columnas, incluida `total`, que el
-- juego nunca muestra de otro jugador. Ahora la tabla deja de ser legible por el navegador: el jugador solo
-- recibe lo que decide la base, por una función.
--
--   Nueva (EXECUTE a authenticated; usa auth.uid()):
--     get_season_winners(p_season_id)  los ganadores YA ANUNCIADOS de una temporada, solo con su puesto y el nombre
--                                      guardado (nunca el total, el correo ni el identificador de nadie), y si el
--                                      jugador es uno de ellos. De una temporada sin anunciar devuelve una lista vacía.
--   Cambio de permisos: se le quita el SELECT de la tabla a authenticated (no queda ninguno, ni por columna).
--   La política season_winners_select_announced y la función season_is_announced se dejan: sin permiso de lectura
--   no hacen nada, y si alguien volviera a dar el permiso por error, la política seguiría limitando a las anunciadas.
--
-- Aditiva: no cambia columnas, tablas ni funciones anteriores. La pantalla de temporada (parte 2) deja de leer la
-- tabla y llama a esta función. Rollback: supabase/rollback/temporadas_winners_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

create or replace function public.get_season_winners(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if not exists (select 1 from public.seasons where id = p_season_id and announced_at is not null) then
    return jsonb_build_object('announced', false, 'winners', '[]'::jsonb, 'is_winner', false);
  end if;
  return jsonb_build_object(
    'announced', true,
    'winners', coalesce((
      select jsonb_agg(jsonb_build_object('rank', w.rank, 'display_name', w.display_name_snapshot) order by w.rank)
      from public.season_winners w where w.season_id = p_season_id), '[]'::jsonb),
    'is_winner', exists (select 1 from public.season_winners w where w.season_id = p_season_id and w.user_id = v_uid)
  );
end;
$$;

revoke execute on function public.get_season_winners(uuid) from public, anon, authenticated;
grant execute on function public.get_season_winners(uuid) to authenticated, service_role;

-- Ya no se puede leer directo desde el navegador.
revoke select on table public.season_winners from authenticated;

do $verificar$
declare
  c text;
begin
  if has_table_privilege('authenticated', 'public.season_winners', 'select')
     or has_table_privilege('anon', 'public.season_winners', 'select') then
    raise exception 'season_winners todavía se puede leer desde el navegador. Se deshace todo.';
  end if;
  foreach c in array array['season_id', 'user_id', 'rank', 'total', 'display_name_snapshot', 'prize_card_id'] loop
    if has_column_privilege('authenticated', 'public.season_winners', c, 'select')
       or has_column_privilege('anon', 'public.season_winners', c, 'select') then
      raise exception 'La columna season_winners.% todavía se puede leer desde el navegador. Se deshace todo.', c;
    end if;
  end loop;
  if not has_table_privilege('service_role', 'public.season_winners', 'select, insert, update, delete') then
    raise exception 'service_role perdió permisos sobre season_winners. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.get_season_winners(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.get_season_winners(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.get_season_winners(uuid)', 'execute') then
    raise exception 'get_season_winners no quedó para authenticated y service_role. Se deshace todo.';
  end if;
  if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
             where p.oid = 'public.get_season_winners(uuid)'::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE')
     or not (select prosecdef from pg_proc where oid = 'public.get_season_winners(uuid)'::regprocedure) then
    raise exception 'get_season_winners tiene EXECUTE para PUBLIC o no es SECURITY DEFINER. Se deshace todo.';
  end if;
end
$verificar$;

commit;
