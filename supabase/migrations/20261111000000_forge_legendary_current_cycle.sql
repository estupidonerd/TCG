-- ============================================================================
-- OBJETOS DE FORJA (2.8.B), corrección: qué legendarias reserva la tienda.
-- La forja solo excluye la legendaria del ciclo EN CURSO: un artículo 'legendary' activo cuya ventana
-- está corriendo ahora (starts_at nulo o pasado, ends_at nulo o futuro). Ya no bloquean los ciclos
-- futuros, los terminados ni los artículos apagados («sin carta» apaga el artículo, así que libera la
-- carta). Antes (20261110000000) bloqueaba cualquier artículo sin terminar, activo o no.
-- Solo reemplaza forge_pool_cards: mismos permisos, sin tablas ni columnas.
-- ============================================================================

create or replace function public.forge_pool_cards(p_kind text, p_set_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select c.id
  from public.cards c join public.card_sets s on s.id = c.set_id
  where c.set_id = p_set_id and c.is_active and s.is_active and not public.is_card_secret(c.id)
    and c.rarity = (case p_kind when 'common' then 'comun' else 'legendaria' end)::public.card_rarity
    and (p_kind = 'common' or not exists (
          select 1 from public.shop_items i
          where i.kind = 'legendary' and i.ref_id = c.id and i.active
            and (i.starts_at is null or i.starts_at <= public.game_now())
            and (i.ends_at is null or i.ends_at > public.game_now())));
$$;

revoke execute on function public.forge_pool_cards(text, uuid) from public, anon, authenticated;
grant execute on function public.forge_pool_cards(text, uuid) to service_role;

do $verificar$
begin
  if pg_get_functiondef('public.forge_pool_cards(text, uuid)'::regprocedure) not like '%i.active%i.starts_at <= public.game_now()%' then
    raise exception 'forge_pool_cards no quedó con la regla del ciclo en curso. Se deshace todo.';
  end if;
  if not (select prosecdef from pg_proc where oid = 'public.forge_pool_cards(text, uuid)'::regprocedure) then
    raise exception 'forge_pool_cards dejó de ser SECURITY DEFINER. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.forge_pool_cards(text, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.forge_pool_cards(text, uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.forge_pool_cards(text, uuid)', 'execute') then
    raise exception 'Los permisos de forge_pool_cards no quedaron como se esperaba. Se deshace todo.';
  end if;
end
$verificar$;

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

notify pgrst, 'reload schema';
