-- ============================================================================
-- ROLLBACK de 20261006000000_coins_base.sql: borra TODO lo nuevo del sistema de
-- monedas (funciones, tablas, la columna game_settings.currency_icon_url, la
-- política y el bucket del ícono). No toca nada que existiera antes.
--
-- OJO: al borrar las tablas se pierden los saldos, los movimientos y los objetos
-- de los jugadores. Si ya hay datos reales, haz antes un respaldo.
--
-- El bucket `currency` solo se puede borrar si está vacío: Supabase no deja borrar
-- sus archivos con SQL. Si el admin ya subió un ícono, quítalo antes desde
-- /admin/monedas («Quitar ícono») o bórralo en Storage; si no, este rollback se
-- detiene sin cambiar nada y lo dice.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

do $revisar$
begin
  if exists (select 1 from storage.objects where bucket_id = 'currency') then
    raise exception 'El bucket currency todavía tiene archivos. Quita el ícono desde /admin/monedas (o bórralo en Storage) y vuelve a correr este rollback. No se cambió nada.';
  end if;
end
$revisar$;

drop function if exists public.admin_grant_item(uuid, text, integer, text);
drop function if exists public.admin_get_user_wallet(uuid);
drop function if exists public.admin_adjust_coins(uuid, integer, text);
drop function if exists public.get_my_coin_history(integer, bigint);
drop function if exists public.get_my_wallet();
drop function if exists public.consume_item(uuid, text, integer, text);
drop function if exists public.grant_item(uuid, text, integer, text, text, text);
drop function if exists public.spend_coins(uuid, integer, text, text, text, text);
drop function if exists public.grant_coins(uuid, integer, text, text, text, text);
drop function if exists public.next_game_day_start(timestamptz);
drop function if exists public.game_week_start(date);
drop function if exists public.game_day(timestamptz);

drop table if exists public.item_ledger;
drop table if exists public.user_items;
drop table if exists public.item_catalog;
drop table if exists public.user_wallets;
drop table if exists public.coin_ledger;
drop table if exists public.coin_reasons;

alter table public.game_settings drop column if exists currency_icon_url;

drop policy if exists currency_select_public on storage.objects;
delete from storage.buckets where id = 'currency';

commit;

notify pgrst, 'reload schema';
