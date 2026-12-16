-- ============================================================================
-- MARCOS, segunda parte: color de los íconos por expansión.
--
-- Una columna aditiva y su CHECK. Ninguna función nueva ni modificada.
--
--   card_sets.icon_color_hex   texto opcional (#rrggbb): color de los íconos de género y de rasgo, del Poder y del
--                              Puntaje en las cartas de la expansión, solo cuando frame_mode es 'color' u 'own'.
--                              null = el color del género de cada carta, como siempre.
--
-- Va después de 20261030000000_card_frames y ANTES de desplegar el código que escribe esta columna.
-- Rollback: supabase/rollback/marcos_iconos_rollback.sql (marcos_rollback.sql también la borra).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- Foto de políticas, RLS y permisos de la tabla, para comprobar al final que siguen igual.
create temp table _iconos_antes on commit drop as
select 'politica' as que,
       policyname || ':' || cmd || ':' || roles::text || ':' || coalesce(qual, '') || ':' || coalesce(with_check, '') as valor
from pg_policies
where schemaname = 'public' and tablename = 'card_sets'
union all
select 'rls', relrowsecurity::text
from pg_class
where oid = 'public.card_sets'::regclass
union all
select 'permiso', grantee || ':' || privilege_type
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'card_sets' and grantee in ('anon', 'authenticated', 'service_role');

alter table public.card_sets
  add column icon_color_hex text
    constraint card_sets_icon_color_hex_check check (icon_color_hex ~ '^#[0-9A-Fa-f]{6}$');

comment on column public.card_sets.icon_color_hex is
  'Color de los íconos, el Poder y el Puntaje (#rrggbb) en las cartas de la expansión, solo con frame_mode color u own. null = el color del género de cada carta.';

-- ----------------------------------------------------------------------------
-- Autoverificación: si algo falla, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'card_sets' and column_name = 'icon_color_hex'
      and data_type = 'text' and is_nullable = 'YES' and column_default is null
  ) then
    raise exception 'Falta card_sets.icon_color_hex (texto, opcional, sin valor por defecto). Se deshace todo.';
  end if;

  if not exists (
    select 1 from pg_constraint
    where contype = 'c' and conname = 'card_sets_icon_color_hex_check' and conrelid = 'public.card_sets'::regclass
  ) then
    raise exception 'Falta el CHECK card_sets_icon_color_hex_check. Se deshace todo.';
  end if;

  -- Ninguna expansión queda con los íconos cambiados por correr la migración.
  if exists (select 1 from public.card_sets where icon_color_hex is not null) then
    raise exception 'Alguna expansión quedó con color de íconos sin que nadie lo configure. Se deshace todo.';
  end if;

  -- Políticas, RLS y permisos, idénticos a la foto de antes.
  if exists (
    select que, valor from _iconos_antes
    except
    (select 'politica', policyname || ':' || cmd || ':' || roles::text || ':' || coalesce(qual, '') || ':' || coalesce(with_check, '')
     from pg_policies where schemaname = 'public' and tablename = 'card_sets'
     union all
     select 'rls', relrowsecurity::text
     from pg_class where oid = 'public.card_sets'::regclass
     union all
     select 'permiso', grantee || ':' || privilege_type
     from information_schema.role_table_grants
     where table_schema = 'public' and table_name = 'card_sets' and grantee in ('anon', 'authenticated', 'service_role'))
  ) or (select count(*) from _iconos_antes) <> (
    (select count(*) from pg_policies where schemaname = 'public' and tablename = 'card_sets')
    + 1
    + (select count(*) from information_schema.role_table_grants
       where table_schema = 'public' and table_name = 'card_sets' and grantee in ('anon', 'authenticated', 'service_role'))
  ) then
    raise exception 'Cambiaron las políticas, el RLS o los permisos de card_sets. Se deshace todo.';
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
