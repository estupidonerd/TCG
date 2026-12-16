-- ============================================================================
-- MARCOS recoloreables por género y por expansión.
--
-- Solo columnas (aditivas) y sus CHECK. Ninguna función nueva ni modificada. El marco se resuelve en la app
-- (lib/cards/frame.ts) y se dibuja por CSS: nunca se genera una imagen.
--
--   genres.frame_recolor        boolean no nulo, false: las cartas de este género llevan el marco genérico recoloreado
--   genres.frame_color_hex      texto opcional (#rrggbb): ese color
--   card_sets.frame_mode        texto no nulo, 'generic': 'generic' | 'color' | 'own' | 'none'
--   card_sets.frame_color_hex   texto opcional (#rrggbb): color del modo 'color'
--   card_sets.frame_url         texto opcional: imagen del modo 'own'
--
-- Con los valores por defecto nada cambia. El CHECK de formato va solo en las columnas nuevas (genres.color_hex no se toca).
-- IMPORTANTE: esta migración va ANTES de desplegar el código que lee estas columnas.
-- Rollback: supabase/rollback/marcos_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- Foto de políticas, RLS y permisos de las dos tablas, para comprobar al final que siguen igual.
create temp table _marcos_antes on commit drop as
select 'politica' as que,
       tablename || ':' || policyname || ':' || cmd || ':' || roles::text || ':' || coalesce(qual, '') || ':' || coalesce(with_check, '') as valor
from pg_policies
where schemaname = 'public' and tablename in ('genres', 'card_sets')
union all
select 'rls', relname || ':' || relrowsecurity::text
from pg_class
where oid in ('public.genres'::regclass, 'public.card_sets'::regclass)
union all
select 'permiso', table_name || ':' || grantee || ':' || privilege_type
from information_schema.role_table_grants
where table_schema = 'public' and table_name in ('genres', 'card_sets') and grantee in ('anon', 'authenticated', 'service_role');

alter table public.genres
  add column frame_recolor boolean not null default false,
  add column frame_color_hex text
    constraint genres_frame_color_hex_check check (frame_color_hex ~ '^#[0-9A-Fa-f]{6}$');

comment on column public.genres.frame_recolor is
  'Si es true y hay frame_color_hex, las cartas de este género llevan el marco genérico recoloreado (salvo que su expansión diga otra cosa).';
comment on column public.genres.frame_color_hex is
  'Color del marco genérico (#rrggbb) para las cartas de este género. Solo se usa con frame_recolor en true.';

alter table public.card_sets
  add column frame_mode text not null default 'generic'
    constraint card_sets_frame_mode_check check (frame_mode in ('generic', 'color', 'own', 'none')),
  add column frame_color_hex text
    constraint card_sets_frame_color_hex_check check (frame_color_hex ~ '^#[0-9A-Fa-f]{6}$'),
  add column frame_url text;

comment on column public.card_sets.frame_mode is
  'Marco de las cartas de la expansión: generic (el del juego, con el color del género si lo tiene), color (el del juego con frame_color_hex), own (la imagen de frame_url) o none (sin marco).';
comment on column public.card_sets.frame_color_hex is
  'Color del marco genérico (#rrggbb) cuando frame_mode es color.';
comment on column public.card_sets.frame_url is
  'Imagen del marco propio de la expansión cuando frame_mode es own. Se dibuja tal cual, sin recolorear.';

-- ----------------------------------------------------------------------------
-- Autoverificación: si algo falla, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_n integer;
begin
  select count(*) into v_n from information_schema.columns
  where table_schema = 'public'
    and ((table_name = 'genres' and column_name = 'frame_recolor' and data_type = 'boolean' and is_nullable = 'NO' and column_default = 'false')
      or (table_name = 'genres' and column_name = 'frame_color_hex' and data_type = 'text' and is_nullable = 'YES')
      or (table_name = 'card_sets' and column_name = 'frame_mode' and data_type = 'text' and is_nullable = 'NO' and column_default = '''generic''::text')
      or (table_name = 'card_sets' and column_name = 'frame_color_hex' and data_type = 'text' and is_nullable = 'YES')
      or (table_name = 'card_sets' and column_name = 'frame_url' and data_type = 'text' and is_nullable = 'YES'));
  if v_n <> 5 then
    raise exception 'Se esperaban 5 columnas nuevas con su tipo, nulidad y valor por defecto; hay %. Se deshace todo.', v_n;
  end if;

  select count(*) into v_n from pg_constraint
  where contype = 'c'
    and conname in ('genres_frame_color_hex_check', 'card_sets_frame_mode_check', 'card_sets_frame_color_hex_check')
    and conrelid in ('public.genres'::regclass, 'public.card_sets'::regclass);
  if v_n <> 3 then
    raise exception 'Se esperaban 3 CHECK nuevos; hay %. Se deshace todo.', v_n;
  end if;

  -- Nadie queda con un marco distinto al de hoy por correr la migración.
  if exists (select 1 from public.genres where frame_recolor or frame_color_hex is not null)
     or exists (select 1 from public.card_sets where frame_mode <> 'generic' or frame_color_hex is not null or frame_url is not null) then
    raise exception 'Algún género o expansión quedó con un marco configurado sin que nadie lo configure. Se deshace todo.';
  end if;

  -- Políticas, RLS y permisos de las dos tablas, idénticos a la foto de antes.
  if exists (
    (select que, valor from _marcos_antes
     except
     (select 'politica', tablename || ':' || policyname || ':' || cmd || ':' || roles::text || ':' || coalesce(qual, '') || ':' || coalesce(with_check, '')
      from pg_policies where schemaname = 'public' and tablename in ('genres', 'card_sets')
      union all
      select 'rls', relname || ':' || relrowsecurity::text
      from pg_class where oid in ('public.genres'::regclass, 'public.card_sets'::regclass)
      union all
      select 'permiso', table_name || ':' || grantee || ':' || privilege_type
      from information_schema.role_table_grants
      where table_schema = 'public' and table_name in ('genres', 'card_sets') and grantee in ('anon', 'authenticated', 'service_role')))
  ) or (select count(*) from _marcos_antes) <> (
    (select count(*) from pg_policies where schemaname = 'public' and tablename in ('genres', 'card_sets'))
    + 2
    + (select count(*) from information_schema.role_table_grants
       where table_schema = 'public' and table_name in ('genres', 'card_sets') and grantee in ('anon', 'authenticated', 'service_role'))
  ) then
    raise exception 'Cambiaron las políticas, el RLS o los permisos de genres o card_sets. Se deshace todo.';
  end if;
end
$verificar$;

-- Toda columna que apunta a usuarios declara su ON DELETE (CASCADE o SET NULL).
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
