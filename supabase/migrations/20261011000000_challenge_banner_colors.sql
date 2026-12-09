-- ============================================================================
-- RETOS, ajuste: color del título y del subtítulo de cada banner. Solo agrega dos
-- columnas a challenge_banners; no renombra, elimina ni cambia nada, no crea
-- tablas ni funciones, y no toca permisos (la tabla ya tiene sus GRANT y su
-- política de lectura, que cubren las columnas nuevas).
--
--   title_color / subtitle_color   color del texto del banner en formato #rrggbb.
--                                  Por defecto blanco (#FFFFFF): lo que ya se veía.
--
-- Rollback: supabase/rollback/retos_colores_rollback.sql
-- ============================================================================

begin;

alter table public.challenge_banners
  add column title_color text not null default '#FFFFFF'
    constraint challenge_banners_title_color_hex
    check (title_color ~ '^#[0-9A-Fa-f]{6}$'),
  add column subtitle_color text not null default '#FFFFFF'
    constraint challenge_banners_subtitle_color_hex
    check (subtitle_color ~ '^#[0-9A-Fa-f]{6}$');

comment on column public.challenge_banners.title_color is
  'Color del título sobre la imagen del banner (#rrggbb). Por defecto blanco.';
comment on column public.challenge_banners.subtitle_color is
  'Color del subtítulo sobre la imagen del banner (#rrggbb). Por defecto blanco.';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
begin
  if (select count(*) from public.challenge_banners
      where title_color = '#FFFFFF' and subtitle_color = '#FFFFFF') <> (select count(*) from public.challenge_banners) then
    raise exception 'Los banners no quedaron con los dos colores en blanco. Se deshace todo.';
  end if;

  -- Las restricciones tienen que rechazar lo que no es un color (si no lo
  -- rechazan, la excepción de abajo corta la migración).
  begin
    update public.challenge_banners set title_color = 'rojo' where slot = 'daily';
    raise exception 'Se aceptó un título con un color que no es #rrggbb. Se deshace todo.';
  exception when check_violation then
    null;
  end;
  begin
    update public.challenge_banners set subtitle_color = '#FFF' where slot = 'daily';
    raise exception 'Se aceptó un subtítulo con un color corto (#rgb). Se deshace todo.';
  exception when check_violation then
    null;
  end;
  begin
    update public.challenge_banners set title_color = null where slot = 'daily';
    raise exception 'Se aceptó un color nulo. Se deshace todo.';
  exception when not_null_violation then
    null;
  end;
  update public.challenge_banners set title_color = '#ff3333', subtitle_color = '#8100CC' where slot = 'daily';
  update public.challenge_banners set title_color = '#FFFFFF', subtitle_color = '#FFFFFF' where slot = 'daily';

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
