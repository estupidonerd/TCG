-- ============================================================================
-- ROLLBACK de Ayuda (20261120000000_help_screen y 20261121000000_help_close_feedback).
-- Borra lo nuevo y deja los permisos como estaban. Se pierden el dispositivo de los reportes, el correo de contacto y la
-- dirección del PDF (el archivo queda en Storage). Los reportes se quedan. Primero vuelve a publicar el código anterior.
-- ============================================================================

begin;

-- La inserción directa vuelve, como la usaba el código anterior.
drop policy if exists feedback_insert_any on public.feedback;
create policy feedback_insert_any
  on public.feedback for insert
  to anon, authenticated
  with check (user_id is null or user_id = auth.uid());
grant all on table public.feedback to anon, authenticated;

drop function if exists public.send_feedback(text, text, text, text);

alter table public.feedback drop constraint if exists feedback_device_info_len;
alter table public.feedback drop column if exists device_info;

alter table public.game_settings drop constraint if exists game_settings_contact_email;
alter table public.game_settings drop constraint if exists game_settings_guide_pdf;
alter table public.game_settings drop column if exists contact_email;
alter table public.game_settings drop column if exists guide_pdf_url;
grant all on table public.game_settings to anon, authenticated;

commit;

notify pgrst, 'reload schema';
