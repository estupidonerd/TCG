-- ============================================================================
-- BUSCADOR DE USUARIOS PARA EL ADMIN -- admin_list_users.
--
-- Motivo: un tester cambió de computador, entró con otro método de acceso y no
-- veía sus cartas; el admin no podía decirle con qué correo estaba registrado.
--
-- Lee el sistema de autenticación (auth.users y auth.identities, solo lectura)
-- y lo une con profiles y user_cards. Devuelve, por usuario: id, nombre,
-- código de jugador, correo (vacío si el método de acceso no compartió uno),
-- métodos de acceso (google, discord, twitch...), fecha de creación, último
-- acceso, cartas distintas, total de copias, si es admin y si está baneado.
--
-- p_search busca por parte del correo, parte del nombre, parte del código de
-- jugador o id exacto (sin distinguir mayúsculas). Orden: fecha de creación,
-- la más reciente primero. p_limit se acota a 1-100 y p_offset a >= 0.
-- total_count es el total de coincidencias (sin paginar), para paginar la
-- pantalla.
--
-- Seguridad: devuelve correos, así que SOLO la puede ejecutar service_role
-- (revocada a PUBLIC, anon y authenticated); la acción de servidor del admin
-- verifica is_admin antes de llamarla. No agrega ni cambia tablas ni columnas.
-- "Baneado" usa game_now() (regla del proyecto: nada nuevo que dependa de la
-- hora usa now()); en producción es la hora real.
--
-- Se verifica sola al final; si los permisos no quedan como deben, se deshace
-- todo.
--
-- Rollback: supabase/rollback/admin_list_users_rollback.sql
--
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

create or replace function public.admin_list_users(
  p_search text default null,
  p_limit integer default 25,
  p_offset integer default 0
)
returns table (
  id uuid,
  display_name text,
  player_code text,
  email text,
  providers text[],
  created_at timestamptz,
  last_sign_in_at timestamptz,
  distinct_cards bigint,
  total_copies bigint,
  is_admin boolean,
  banned_until date,
  is_banned boolean,
  total_count bigint
)
language sql
stable
security definer
set search_path = public
as $$
  with param as (
    select nullif(lower(btrim(coalesce(p_search, ''))), '') as q,
           least(greatest(coalesce(p_limit, 25), 1), 100) as lim,
           greatest(coalesce(p_offset, 0), 0) as off
  ),
  base as (
    select
      u.id as uid,
      coalesce(
        nullif(btrim(p.display_name), ''),
        nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
        nullif(btrim(u.raw_user_meta_data ->> 'name'), ''),
        nullif(btrim(u.raw_user_meta_data #>> '{custom_claims,global_name}'), ''),
        nullif(btrim(u.raw_user_meta_data ->> 'user_name'), ''),
        nullif(btrim(u.raw_user_meta_data ->> 'preferred_username'), '')
      ) as nombre,
      p.player_code as codigo,
      coalesce(u.email, '') as correo,
      coalesce(
        (select array_agg(distinct i.provider order by i.provider)
           from auth.identities i where i.user_id = u.id),
        (select array_agg(distinct x order by x)
           from jsonb_array_elements_text(coalesce(u.raw_app_meta_data -> 'providers', '[]'::jsonb)) x),
        '{}'::text[]
      ) as metodos,
      u.created_at as creada,
      u.last_sign_in_at as ultimo_acceso,
      coalesce(c.distintas, 0) as distintas,
      coalesce(c.copias, 0) as copias,
      coalesce(p.is_admin, false) as es_admin,
      p.banned_until as baneado_hasta
    from auth.users u
    left join public.profiles p on p.id = u.id
    left join lateral (
      select count(*) filter (where uc.quantity > 0) as distintas,
             coalesce(sum(uc.quantity), 0) as copias
      from public.user_cards uc
      where uc.user_id = u.id
    ) c on true
  ),
  filtrado as (
    select b.*
    from base b, param
    where param.q is null
       or position(param.q in lower(b.correo)) > 0
       or position(param.q in lower(coalesce(b.nombre, ''))) > 0
       or position(param.q in lower(coalesce(b.codigo, ''))) > 0
       or b.uid::text = param.q
  )
  select
    f.uid,
    f.nombre,
    f.codigo,
    f.correo,
    f.metodos,
    f.creada,
    f.ultimo_acceso,
    f.distintas,
    f.copias,
    f.es_admin,
    f.baneado_hasta,
    (f.baneado_hasta is not null and (public.game_now())::date < f.baneado_hasta),
    count(*) over ()
  from filtrado f, param
  order by f.creada desc, f.uid
  limit (select lim from param) offset (select off from param);
$$;

comment on function public.admin_list_users(text, integer, integer) is
  'Admin: lista y busca usuarios con su correo y métodos de acceso (lee auth.users y auth.identities). Solo service_role.';

revoke execute on function public.admin_list_users(text, integer, integer) from public, anon, authenticated;
grant execute on function public.admin_list_users(text, integer, integer) to service_role;

do $verificar$
begin
  if has_function_privilege('anon', 'public.admin_list_users(text, integer, integer)', 'execute')
     or has_function_privilege('authenticated', 'public.admin_list_users(text, integer, integer)', 'execute')
     or not has_function_privilege('service_role', 'public.admin_list_users(text, integer, integer)', 'execute') then
    raise exception 'admin_list_users no quedó cerrada solo para service_role. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
