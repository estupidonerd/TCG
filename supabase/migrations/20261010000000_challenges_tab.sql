-- ============================================================================
-- SECCIÓN DE RETOS (2.5): banners editables y pestañas activas. Todo es nuevo y
-- se suma: una tabla y dos columnas en game_settings. No renombra, elimina ni
-- cambia el tipo de nada existente, y no crea funciones.
--
--   challenge_banners  una fila por subpestaña de /retos (la clave `slot`):
--                      daily = Diario, weekly = Semanal, cycle = Legendaria,
--                      season = Temporada, shop = Tienda, forge = Forja.
--                      Título, subtítulo, imagen y una segunda imagen «especial»
--                      que se puede mostrar en lugar de la primera (show_alt).
--                      Se crean las seis filas vacías. RLS activado; los
--                      jugadores (authenticated) solo la leen; anon nada.
--   game_settings.challenges_tab_label     nombre del elemento del menú principal
--                      ('Arcade' por defecto; nunca escrito a mano en el código).
--   game_settings.challenges_tabs_enabled  JSON con las seis subpestañas en true o
--                      false (todo en false por defecto: mientras no se enciende
--                      ninguna, el elemento del menú no aparece).
--
-- Las imágenes van en el bucket público card-images (el mismo de las portadas),
-- carpeta challenge-banners/: no hace falta bucket ni política nueva; escribe solo
-- el admin, con service_role desde una Server Action.
--
-- Hora: usa game_now() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/retos_pestana_rollback.sql
-- ============================================================================

begin;

create table public.challenge_banners (
  slot text primary key
    check (slot in ('daily', 'weekly', 'cycle', 'season', 'shop', 'forge')),
  title text check (title is null or char_length(title) <= 80),
  subtitle text check (subtitle is null or char_length(subtitle) <= 160),
  image_url text,
  alt_image_url text,
  show_alt boolean not null default false,
  updated_at timestamptz not null default public.game_now()
);

comment on table public.challenge_banners is
  'Banner de cada subpestaña de /retos. slot cycle = Legendaria. alt_image_url es la imagen especial que se muestra en lugar de image_url cuando show_alt es true.';

insert into public.challenge_banners (slot)
values ('daily'), ('weekly'), ('cycle'), ('season'), ('shop'), ('forge');

-- ----------------------------------------------------------------------------
-- game_settings: nombre del menú y pestañas activas.
-- game_settings ya tiene sus GRANT y su política de lectura pública: las columnas
-- nuevas quedan cubiertas por los mismos.
-- ----------------------------------------------------------------------------
alter table public.game_settings
  add column challenges_tab_label text not null default 'Arcade'
    constraint game_settings_challenges_label_len
    check (char_length(btrim(challenges_tab_label)) between 1 and 24),
  add column challenges_tabs_enabled jsonb not null
    default '{"daily": false, "weekly": false, "cycle": false, "season": false, "shop": false, "forge": false}'::jsonb
    constraint game_settings_challenges_tabs_shape
    check (
      jsonb_typeof(challenges_tabs_enabled) = 'object'
      -- Que estén las seis claves (si faltara una, lo de abajo daría NULL y un
      -- CHECK deja pasar el NULL).
      and challenges_tabs_enabled ?& array['daily', 'weekly', 'cycle', 'season', 'shop', 'forge']
      and jsonb_typeof(challenges_tabs_enabled -> 'daily') = 'boolean'
      and jsonb_typeof(challenges_tabs_enabled -> 'weekly') = 'boolean'
      and jsonb_typeof(challenges_tabs_enabled -> 'cycle') = 'boolean'
      and jsonb_typeof(challenges_tabs_enabled -> 'season') = 'boolean'
      and jsonb_typeof(challenges_tabs_enabled -> 'shop') = 'boolean'
      and jsonb_typeof(challenges_tabs_enabled -> 'forge') = 'boolean'
      and (challenges_tabs_enabled - 'daily' - 'weekly' - 'cycle' - 'season' - 'shop' - 'forge') = '{}'::jsonb
    );

comment on column public.game_settings.challenges_tab_label is
  'Nombre del elemento de la sección de retos en el menú principal.';
comment on column public.game_settings.challenges_tabs_enabled is
  'Qué subpestañas de /retos se muestran: daily, weekly, cycle (Legendaria), season, shop y forge, en true o false.';

-- ----------------------------------------------------------------------------
-- RLS + GRANTS (desde el 30 de octubre de 2026 las tablas nuevas no quedan
-- accesibles solas). Los jugadores solo leen; todo lo escribe el admin con
-- service_role desde una Server Action.
-- ----------------------------------------------------------------------------
alter table public.challenge_banners enable row level security;

create policy challenge_banners_select_authenticated
  on public.challenge_banners for select to authenticated using (true);

revoke all on table public.challenge_banners from public, anon, authenticated;
grant all on table public.challenge_banners to service_role;
grant select on table public.challenge_banners to authenticated;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_tabs jsonb;
  v_label text;
begin
  if not (select relrowsecurity from pg_class where oid = 'public.challenge_banners'::regclass) then
    raise exception 'challenge_banners no tiene RLS activado. Se deshace todo.';
  end if;
  if (select count(*) from pg_policies where schemaname = 'public' and tablename = 'challenge_banners') <> 1
     or not exists (
       select 1 from pg_policies
       where schemaname = 'public' and tablename = 'challenge_banners'
         and cmd = 'SELECT' and roles = '{authenticated}'
     ) then
    raise exception 'challenge_banners debe tener UNA sola política: lectura para authenticated. Se deshace todo.';
  end if;
  if has_table_privilege('anon', 'public.challenge_banners', 'select,insert,update,delete')
     or has_table_privilege('authenticated', 'public.challenge_banners', 'insert')
     or has_table_privilege('authenticated', 'public.challenge_banners', 'update')
     or has_table_privilege('authenticated', 'public.challenge_banners', 'delete')
     or not has_table_privilege('authenticated', 'public.challenge_banners', 'select') then
    raise exception 'Permisos de challenge_banners mal: anon nada, authenticated solo SELECT. Se deshace todo.';
  end if;
  if not has_table_privilege('service_role', 'public.challenge_banners', 'select,insert,update,delete') then
    raise exception 'service_role no tiene todos los permisos sobre challenge_banners. Se deshace todo.';
  end if;

  if (select count(*) from public.challenge_banners) <> 6
     or (select count(*) from public.challenge_banners
         where slot in ('daily', 'weekly', 'cycle', 'season', 'shop', 'forge') and show_alt = false
           and title is null and subtitle is null and image_url is null and alt_image_url is null) <> 6 then
    raise exception 'No quedaron las seis filas vacías de challenge_banners. Se deshace todo.';
  end if;

  select challenges_tab_label, challenges_tabs_enabled into v_label, v_tabs
  from public.game_settings where id = true;
  if v_label is distinct from 'Arcade'
     or v_tabs is distinct from '{"daily": false, "weekly": false, "cycle": false, "season": false, "shop": false, "forge": false}'::jsonb then
    raise exception 'game_settings no quedó con el nombre «Arcade» y las seis pestañas apagadas. Se deshace todo.';
  end if;

  -- Las restricciones tienen que rechazar lo que no sirve (si no lo rechazan, la
  -- excepción de abajo corta la migración).
  begin
    update public.game_settings set challenges_tabs_enabled = '{"daily": true}'::jsonb where id = true;
    raise exception 'Se aceptó un JSON incompleto de pestañas. Se deshace todo.';
  exception when check_violation then
    null;
  end;
  begin
    update public.game_settings
    set challenges_tabs_enabled = challenges_tabs_enabled || '{"extra": true}'::jsonb where id = true;
    raise exception 'Se aceptó una pestaña que no existe. Se deshace todo.';
  exception when check_violation then
    null;
  end;
  begin
    update public.game_settings set challenges_tab_label = '   ' where id = true;
    raise exception 'Se aceptó un nombre de menú vacío. Se deshace todo.';
  exception when check_violation then
    null;
  end;
  begin
    update public.challenge_banners set title = repeat('x', 81) where slot = 'daily';
    raise exception 'Se aceptó un título de más de 80 caracteres. Se deshace todo.';
  exception when check_violation then
    null;
  end;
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
