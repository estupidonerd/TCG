-- ============================================================================
-- RETOS, ajuste (2.25): en qué línea empieza el contenido debajo de cada banner.
-- Solo agrega dos columnas a challenge_banners; no renombra, elimina ni cambia
-- nada, no crea tablas ni funciones y no toca permisos (la tabla ya tiene sus GRANT
-- y su política de lectura, que cubren las columnas nuevas).
--
--   content_line      N de «16:N»: el contenido empieza, como mucho, a N/16 del ancho
--                     de la pantalla. 4 (por defecto) es la línea de siempre. Entre 1 y 10.
--                     No cuenta si content_below está activado.
--   alt_content_line  lo mismo, para la imagen especial (alt_image_url).
--
-- Rollback: supabase/rollback/banner_linea_rollback.sql
-- ============================================================================

begin;

alter table public.challenge_banners
  add column content_line numeric not null default 4
    constraint challenge_banners_content_line_check check (content_line between 1 and 10),
  add column alt_content_line numeric not null default 4
    constraint challenge_banners_alt_content_line_check check (alt_content_line between 1 and 10);

comment on column public.challenge_banners.content_line is
  'N de «16:N»: el contenido empieza, como mucho, a N/16 del ancho. 4 es el valor por defecto.';
comment on column public.challenge_banners.alt_content_line is
  'Lo mismo que content_line, para la imagen especial (alt_image_url).';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_columna text;
  v_valor text;
begin
  if exists (select 1 from public.challenge_banners where content_line <> 4 or alt_content_line <> 4) then
    raise exception 'Algún banner no quedó en la línea 4. Se deshace todo.';
  end if;

  foreach v_columna in array array['content_line', 'alt_content_line'] loop
    foreach v_valor in array array['0', '0.75', '10.25', '-4', '''NaN''', 'null'] loop
      begin
        execute format('update public.challenge_banners set %I = %s where slot = %L', v_columna, v_valor, 'daily');
        raise exception 'Se aceptó % en %. Se deshace todo.', v_valor, v_columna;
      exception when check_violation or not_null_violation then
        null;
      end;
    end loop;
  end loop;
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
