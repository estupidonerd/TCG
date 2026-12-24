-- ============================================================================
-- AYUDA (2.17), segunda parte: se corre DESPUÉS de publicar el código.
--
-- Cierra la tabla feedback al navegador: se quita la política de inserción directa y todos los permisos de anon y
-- authenticated. Desde aquí los reportes solo entran por send_feedback. El admin los lee con service_role, como antes.
-- Rollback: supabase/rollback/ayuda_rollback.sql.
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase.
-- ============================================================================

begin;

do $previo$
begin
  if to_regprocedure('public.send_feedback(text, text, text, text)') is null then
    raise exception 'Falta 20261120000000_help_screen. No se hizo nada.';
  end if;
end
$previo$;

drop policy if exists feedback_insert_any on public.feedback;
revoke all on table public.feedback from public, anon, authenticated;
grant all on table public.feedback to service_role;

do $verificar$
begin
  if has_table_privilege('anon', 'public.feedback', 'select') or has_table_privilege('anon', 'public.feedback', 'insert')
     or has_table_privilege('authenticated', 'public.feedback', 'select')
     or has_table_privilege('authenticated', 'public.feedback', 'insert')
     or has_any_column_privilege('anon', 'public.feedback', 'insert')
     or has_any_column_privilege('authenticated', 'public.feedback', 'insert')
     or exists (select 1 from pg_policy where polrelid = 'public.feedback'::regclass)
     or not (select relrowsecurity from pg_class where oid = 'public.feedback'::regclass) then
    raise exception 'La tabla feedback no quedó cerrada al navegador. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
