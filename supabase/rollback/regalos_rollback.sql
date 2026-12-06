-- ============================================================================
-- ROLLBACK de 20260928000000_gifts.sql: borra TODO lo que esa migración creó
-- (las cinco funciones y las tres tablas de regalos). No toca nada más:
-- ni redeem_code, ni open_pack_for_user, ni user_cards.
--
-- OJO: borra también los regalos pendientes y el historial de regalos. Las
-- cartas que ya se entregaron al abrir un regalo se quedan en user_cards
-- (esto no las quita).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop function if exists public.open_gift(uuid);
drop function if exists public.get_my_gifts();
drop function if exists public.cancel_gift_batch(uuid, uuid);
drop function if exists public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean);
drop function if exists public.grant_cards_to_user(uuid, jsonb);

drop table if exists public.gifts;
drop table if exists public.gift_batch_cards;
drop table if exists public.gift_batches;

commit;

notify pgrst, 'reload schema';
