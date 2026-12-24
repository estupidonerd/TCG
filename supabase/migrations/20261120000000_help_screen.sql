-- ============================================================================
-- AYUDA (2.17), primera parte: se corre ANTES de publicar el código.
--
--   feedback.device_info               navegador, sistema y tipo de dispositivo (máximo 300).
--   send_feedback                      la única forma de enviar un reporte: valida y limita a 5 por jugador y día
--                                      (día de Colombia). Sin sesión se puede enviar, sin límite por jugador.
--   game_settings.contact_email        correo de contacto que se muestra en /ayuda.
--   game_settings.guide_pdf_url        PDF de la guía (card-images/guide). Vacío: no sale el botón.
--
-- game_settings sigue siendo de lectura pública; se le quitan los demás permisos a anon y authenticated (nadie del
-- navegador la escribe). La tabla feedback NO se cierra todavía: el botón publicado hoy inserta directo. La cierra
-- 20261121000000_help_close_feedback, después de publicar.
-- Rollback: supabase/rollback/ayuda_rollback.sql.
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

alter table public.feedback
  add column device_info text,
  add constraint feedback_device_info_len check (device_info is null or char_length(device_info) <= 300);
comment on column public.feedback.device_info is 'Navegador, sistema y tipo de dispositivo. Lo arma la app; nunca el modelo exacto.';

alter table public.game_settings
  add column contact_email text,
  add column guide_pdf_url text,
  add constraint game_settings_contact_email check (
    contact_email is null or (char_length(contact_email) <= 200 and contact_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')),
  add constraint game_settings_guide_pdf check (
    guide_pdf_url is null or (char_length(guide_pdf_url) <= 500
      and guide_pdf_url ~ '^https?://[^[:space:]]+/storage/v1/object/public/card-images/guide/[0-9a-f-]{36}\.pdf$'));
comment on column public.game_settings.contact_email is 'Correo de contacto de la pantalla de Ayuda.';
comment on column public.game_settings.guide_pdf_url is 'PDF de la guía del juego físico (bucket card-images, carpeta guide).';

revoke all on table public.game_settings from public, anon, authenticated;
grant select on table public.game_settings to anon, authenticated;
grant all on table public.game_settings to service_role;

create or replace function public.send_feedback(p_type text, p_message text, p_page_path text, p_device_info text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_message text := regexp_replace(coalesce(p_message, ''), '^\s+|\s+$', '', 'g');
  v_path text := left(btrim(coalesce(p_page_path, '')), 300);
  v_device text := nullif(left(btrim(coalesce(p_device_info, '')), 300), '');
begin
  if p_type is null or p_type not in ('falla', 'sugerencia', 'otro') then
    raise exception 'Elige el tipo de reporte.';
  end if;
  if v_message = '' then
    raise exception 'Escribe un mensaje antes de enviar.';
  end if;
  if char_length(v_message) > 1000 then
    raise exception 'El mensaje puede tener hasta 1.000 caracteres.';
  end if;

  if v_uid is not null then
    -- Con el candado, dos envíos a la vez no se cuelan por encima del límite.
    perform pg_advisory_xact_lock(hashtextextended('feedback:' || v_uid::text, 0));
    if (select count(*) from public.feedback f
        where f.user_id = v_uid
          and f.created_at >= (public.game_day()::timestamp at time zone 'America/Bogota')) >= 5 then
      raise exception 'Ya enviaste 5 reportes hoy. Mañana puedes enviar más.';
    end if;
  end if;

  insert into public.feedback (user_id, type, page_path, message, device_info, created_at)
  values (v_uid, p_type, case when v_path = '' then '/' else v_path end, v_message, v_device, public.game_now());
end;
$$;

revoke execute on function public.send_feedback(text, text, text, text) from public;
grant execute on function public.send_feedback(text, text, text, text) to anon, authenticated;

do $verificar$
declare
  f regprocedure := 'public.send_feedback(text, text, text, text)'::regprocedure;
begin
  if not has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute')
     or exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                where p.oid = f and x.grantee = 0 and x.privilege_type = 'EXECUTE')
     or not exists (select 1 from pg_proc p where p.oid = f and p.prosecdef and p.proconfig = array['search_path=public']) then
    raise exception 'send_feedback no quedó como debe. Se deshace todo.';
  end if;
  if not has_table_privilege('anon', 'public.game_settings', 'select')
     or not has_table_privilege('authenticated', 'public.game_settings', 'select')
     or has_table_privilege('anon', 'public.game_settings', 'insert') or has_table_privilege('anon', 'public.game_settings', 'update')
     or has_table_privilege('authenticated', 'public.game_settings', 'insert')
     or has_table_privilege('authenticated', 'public.game_settings', 'update') then
    raise exception 'game_settings no quedó de solo lectura para el navegador. Se deshace todo.';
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

commit;

notify pgrst, 'reload schema';
