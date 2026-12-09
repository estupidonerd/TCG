-- ============================================================================
-- RETOS, ajuste: cómo se acomoda el contenido respecto de la imagen del banner.
-- Solo agrega dos columnas a challenge_banners; no renombra, elimina ni cambia
-- nada, no crea tablas ni funciones y no toca permisos (la tabla ya tiene sus GRANT
-- y su política de lectura, que cubren las columnas nuevas).
--
--   content_below      true  = el contenido de la subpestaña va DEBAJO de la imagen,
--                              cuando esta termina, sea cual sea su proporción.
--                      false = (por defecto) el contenido empieza en la línea 16:7 y,
--                              si la imagen es más alta, se pone encima de ella.
--   alt_content_below  lo mismo, para la imagen especial (alt_image_url).
--
-- Rollback: supabase/rollback/retos_disposicion_rollback.sql
-- ============================================================================

begin;

alter table public.challenge_banners
  add column content_below boolean not null default false,
  add column alt_content_below boolean not null default false;

comment on column public.challenge_banners.content_below is
  'true: el contenido va debajo de la imagen. false: empieza en la línea 16:7 y se superpone si la imagen es más alta.';
comment on column public.challenge_banners.alt_content_below is
  'Lo mismo que content_below, para la imagen especial (alt_image_url).';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
begin
  if (select count(*) from public.challenge_banners
      where content_below = false and alt_content_below = false) <> (select count(*) from public.challenge_banners) then
    raise exception 'Los banners no quedaron con las dos opciones desactivadas. Se deshace todo.';
  end if;

  begin
    update public.challenge_banners set content_below = null where slot = 'daily';
    raise exception 'Se aceptó un valor nulo en content_below. Se deshace todo.';
  exception when not_null_violation then
    null;
  end;
  begin
    update public.challenge_banners set alt_content_below = null where slot = 'daily';
    raise exception 'Se aceptó un valor nulo en alt_content_below. Se deshace todo.';
  exception when not_null_violation then
    null;
  end;

  if has_table_privilege('anon', 'public.challenge_banners', 'select')
     or has_table_privilege('authenticated', 'public.challenge_banners', 'update')
     or not has_table_privilege('authenticated', 'public.challenge_banners', 'select') then
    raise exception 'Los permisos de challenge_banners cambiaron. Se deshace todo.';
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
