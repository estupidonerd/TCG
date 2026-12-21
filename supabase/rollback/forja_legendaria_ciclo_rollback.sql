-- ============================================================================
-- ROLLBACK de 20261111000000_forge_legendary_current_cycle: vuelve forge_pool_cards a como la dejó
-- 20261110000000_forge_items (reserva cualquier artículo legendario sin terminar, activo o no).
-- Para deshacer las dos, corre primero este y luego forja_objetos_rollback.sql.
-- ============================================================================

create or replace function public.forge_pool_cards(p_kind text, p_set_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select c.id
  from public.cards c join public.card_sets s on s.id = c.set_id
  where c.set_id = p_set_id and c.is_active and s.is_active and not public.is_card_secret(c.id)
    and c.rarity = (case p_kind when 'common' then 'comun' else 'legendaria' end)::public.card_rarity
    and (p_kind = 'common' or not exists (
          select 1 from public.shop_items i
          where i.kind = 'legendary' and i.ref_id = c.id and (i.ends_at is null or i.ends_at > public.game_now())));
$$;

revoke execute on function public.forge_pool_cards(text, uuid) from public, anon, authenticated;
grant execute on function public.forge_pool_cards(text, uuid) to service_role;

notify pgrst, 'reload schema';
