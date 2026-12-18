-- ============================================================================
-- ROLLBACK de 20261101000000_card_read_lockdown: devuelve las políticas y los permisos anteriores de cards y
-- user_cards y borra las tres funciones nuevas. Se puede correr más de una vez. No toca datos.
--
-- Ojo: reabre la lectura pública de cards (anon y authenticated) y de user_cards (authenticated). Úsalo solo si el
-- cierre rompe una pantalla y no hay otra salida inmediata.
-- ============================================================================

begin;

drop policy if exists cards_select_visible on public.cards;
drop policy if exists cards_select_public on public.cards;
create policy cards_select_public
  on public.cards for select
  to anon, authenticated
  using (true);

drop policy if exists user_cards_select_own on public.user_cards;
drop policy if exists user_cards_select_public on public.user_cards;
create policy user_cards_select_public
  on public.user_cards for select
  to authenticated
  using (true);

grant all on table public.cards to anon;
grant all on table public.user_cards to anon;
grant insert, update, delete, truncate on table public.cards to authenticated;
grant insert, update, delete, truncate on table public.user_cards to authenticated;

drop function if exists public.get_card_set_ids(uuid[]);
drop function if exists public.get_player_tradeable_cards(uuid);
drop function if exists public.is_current_user_admin();

commit;
