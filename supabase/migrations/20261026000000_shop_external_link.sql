-- ============================================================================
-- BOTÓN EXTERNO DE LA TIENDA (parte A)
--
-- Un botón con un enlace externo (a una página de fuera del juego) que se ve arriba de la Tienda
-- (/arcade/tienda), configurable desde el admin. Dos columnas nuevas en game_settings:
--   shop_link_label   el texto del botón (1 a 24 caracteres)
--   shop_link_url     la dirección (empieza por https://, máximo 500)
-- Las dos van juntas: o las dos son nulas (no hay botón) o las dos existen y son válidas. Se agregan,
-- no se renombra ni se borra nada. No hay funciones nuevas: el admin escribe con service_role desde una
-- Server Action con requireAdmin().
--
-- game_settings ya tiene sus GRANT y su política de lectura pública (game_settings_select_public): las
-- columnas nuevas quedan cubiertas por los mismos. Eso significa que cualquiera puede leer el texto y la
-- dirección, y es lo que se quiere (el botón lo ve todo el que entra a la Tienda); la escritura sigue
-- siendo solo de service_role.
--
-- Rollback: supabase/rollback/boton_externo_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

alter table public.game_settings
  add column shop_link_label text,
  add column shop_link_url text;

alter table public.game_settings
  add constraint game_settings_shop_link_valid check (
    -- Sin botón: las dos nulas.
    (shop_link_label is null and shop_link_url is null)
    or (
      -- Con botón: las dos existen. Las dos expresiones de abajo se evalúan solo si las dos existen
      -- (si una fuera nula el CHECK dejaría pasar el NULL, por eso va primero esta condición).
      shop_link_label is not null
      and shop_link_url is not null
      -- Texto: de 1 a 24 caracteres y no solo espacios.
      and char_length(shop_link_label) between 1 and 24
      and btrim(shop_link_label) <> ''
      -- Dirección: https:// y algo después, sin espacios ni saltos de línea, máximo 500.
      and shop_link_url ~ '^https://[^[:space:]]+$'
      and char_length(shop_link_url) <= 500
    )
  );

comment on column public.game_settings.shop_link_label is
  'Texto del botón externo de la Tienda (1 a 24 caracteres). Nulo = sin botón; va junto con shop_link_url.';
comment on column public.game_settings.shop_link_url is
  'Dirección (https://, máximo 500) del botón externo de la Tienda. Nulo = sin botón; va junto con shop_link_label.';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo. Cada intento inválido se prueba con un
-- UPDATE dentro de su propio bloque (deben fallar por la restricción) y al final la fila queda igual.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_malo text;
  v_largo_url text := 'https://ejemplo.test/' || repeat('a', 500);
begin
  if (select shop_link_label is not null or shop_link_url is not null from public.game_settings where id = true) then
    raise exception 'Las columnas nuevas deben empezar en nulo. Se deshace todo.';
  end if;

  -- Casos inválidos: cada uno tiene que ser rechazado por la restricción.
  foreach v_malo in array array[
    $$shop_link_label = 'Solo texto'$$,
    $$shop_link_url = 'https://ejemplo.test'$$,
    $$shop_link_label = '', shop_link_url = 'https://ejemplo.test'$$,
    $$shop_link_label = '   ', shop_link_url = 'https://ejemplo.test'$$,
    $$shop_link_label = 'Texto de veinticinco carac', shop_link_url = 'https://ejemplo.test'$$,
    $$shop_link_label = 'Apoyo', shop_link_url = 'http://ejemplo.test'$$,
    $$shop_link_label = 'Apoyo', shop_link_url = 'https://'$$,
    $$shop_link_label = 'Apoyo', shop_link_url = 'https://ejemplo test'$$,
    $$shop_link_label = 'Apoyo', shop_link_url = 'ftp://ejemplo.test'$$,
    $$shop_link_label = 'Apoyo', shop_link_url = 'javascript:alert(1)'$$,
    $$shop_link_label = 'Apoyo', shop_link_url = $$ || quote_literal(v_largo_url)
  ] loop
    begin
      execute 'update public.game_settings set ' || v_malo || ' where id = true';
      raise exception 'Se aceptó un botón externo inválido (%). Se deshace todo.', v_malo;
    exception when check_violation then
      null;
    end;
  end loop;

  -- Casos válidos: el mínimo, el máximo de texto y una dirección larga (500 exactos).
  update public.game_settings set shop_link_label = 'A', shop_link_url = 'https://a.b' where id = true;
  update public.game_settings set shop_link_label = 'Texto de veinticuatro ca', shop_link_url = 'https://ejemplo.test/ruta?x=1#y' where id = true;
  update public.game_settings
  set shop_link_label = 'Apóyanos ✨',
      shop_link_url = 'https://' || repeat('a', 492)
  where id = true;
  if char_length((select shop_link_url from public.game_settings where id = true)) <> 500 then
    raise exception 'La prueba de los 500 caracteres no cuadra. Se deshace todo.';
  end if;

  -- Vuelve a quedar sin botón.
  update public.game_settings set shop_link_label = null, shop_link_url = null where id = true;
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

commit;
