-- ============================================================================
-- RECORRIDO DE BIENVENIDA: avisos ya vistos por cada cuenta.
--
-- Una tabla nueva, user_notices, cerrada a anon y authenticated, y dos
-- funciones que solo actúan sobre la cuenta que llama (auth.uid()):
-- has_seen_notice y mark_notice_seen. No cambia tablas ni funciones.
--
-- Rollback: supabase/rollback/recorrido_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas), con «Run».
-- ============================================================================

begin;

create table public.user_notices (
  user_id uuid not null references public.profiles (id) on delete cascade,
  notice_key text not null constraint user_notices_key_format check (notice_key ~ '^[a-z0-9_.:-]{1,80}$'),
  seen_at timestamptz not null default now(),
  primary key (user_id, notice_key)
);
comment on table public.user_notices is 'Qué avisos de una sola vez ya vio cada cuenta (recorrido de bienvenida, premios...).';

alter table public.user_notices enable row level security;
revoke all on table public.user_notices from public, anon, authenticated;
grant all on table public.user_notices to service_role;

create or replace function public.has_seen_notice(p_key text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.user_notices where user_id = auth.uid() and notice_key = p_key);
$$;

-- Marcar dos veces no cambia la fecha de la primera.
create or replace function public.mark_notice_seen(p_key text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;
  if p_key is null or p_key !~ '^[a-z0-9_.:-]{1,80}$' then
    raise exception 'Ese aviso no existe.';
  end if;
  -- Tope contra llamadas a mano que llenen la tabla.
  if (select count(*) from public.user_notices where user_id = v_uid) >= 500 then
    return;
  end if;
  insert into public.user_notices (user_id, notice_key, seen_at)
  values (v_uid, p_key, public.game_now())
  on conflict (user_id, notice_key) do nothing;
end;
$$;

revoke execute on function public.has_seen_notice(text) from public, anon, authenticated;
revoke execute on function public.mark_notice_seen(text) from public, anon, authenticated;
grant execute on function public.has_seen_notice(text) to authenticated, service_role;
grant execute on function public.mark_notice_seen(text) to authenticated, service_role;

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

do $verificar$
declare v_fn regprocedure;
begin
  if not (select relrowsecurity from pg_class where oid = 'public.user_notices'::regclass)
     or has_any_column_privilege('anon', 'public.user_notices', 'select')
     or has_any_column_privilege('authenticated', 'public.user_notices', 'select')
     or has_table_privilege('authenticated', 'public.user_notices', 'insert')
     or has_table_privilege('authenticated', 'public.user_notices', 'update')
     or has_table_privilege('authenticated', 'public.user_notices', 'delete') then
    raise exception 'Permisos o RLS incorrectos en user_notices. Se deshace todo.';
  end if;
  foreach v_fn in array array['public.has_seen_notice(text)'::regprocedure, 'public.mark_notice_seen(text)'::regprocedure] loop
    if has_function_privilege('anon', v_fn, 'execute') or not has_function_privilege('authenticated', v_fn, 'execute') then
      raise exception 'Permisos incorrectos en %. Se deshace todo.', v_fn;
    end if;
  end loop;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
