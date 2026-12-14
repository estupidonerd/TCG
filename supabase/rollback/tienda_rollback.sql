-- ============================================================================
-- ROLLBACK de 20261022000000_shop.sql (la tienda del juego): borra TODO lo nuevo: las nueve
-- funciones (y las seis del día 2, al final), las dos tablas (shop_purchases y shop_items) y la columna legendary_cycle_start de
-- game_settings. No toca nada que existiera antes (ni redeem_code, open_pack_for_user,
-- grant_cards_to_user, las monedas, el inventario, la forja, el escudo o la semana).
--
-- OJO: se pierden los artículos y el historial de compras. Lo que ya se entregó a los jugadores
-- NO se devuelve: los sobres abiertos, las cartas, los escudos y las forjas extra siguen en sus
-- cuentas, y las monedas gastadas (movimientos con el motivo shop_purchase) siguen en su historial.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop function if exists public.buy_shop_item(uuid);
drop function if exists public.get_shop();
drop function if exists public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer);
drop function if exists public.admin_delete_shop_item(uuid);
drop function if exists public.admin_shop_overview();
drop function if exists public.admin_economy_check();
drop function if exists public.draw_shop_random_card(uuid, jsonb);
drop function if exists public.shop_period_range(text, date);

-- Usa el tipo de la tabla shop_items: se borra antes que la tabla.
do $borrar$
begin
  if to_regtype('public.shop_items') is not null then
    execute 'drop function if exists public.shop_item_status(public.shop_items, uuid, date, integer)';
  end if;
end
$borrar$;

drop table if exists public.shop_purchases;
drop table if exists public.shop_items;

alter table public.game_settings drop column if exists legendary_cycle_start;

-- ----------------------------------------------------------------------------
-- DÍA 2 (20261024000000_shop_legendary): la legendaria por ciclos. Seis funciones nuevas. (Las tres
-- que reemplazó —buy_shop_item, get_shop y admin_economy_check— ya se borran arriba.) Lo que se
-- compró (cartas y monedas) NO se devuelve. Para quitar SOLO el día 2 y dejar la tienda del día 1 en
-- pie, no uses este archivo: vuelve a correr las definiciones de esas tres funciones de
-- 20261022000000_shop.sql y 20261023000000_shop_random_legendary.sql y borra estas seis.
-- ----------------------------------------------------------------------------
drop function if exists public.get_my_legendary();
drop function if exists public.legendary_state(uuid);
drop function if exists public.admin_list_legendary_cycles(integer, integer);
drop function if exists public.admin_set_legendary_cycle(integer, uuid, integer, text);
drop function if exists public.legendary_cycle_window(integer);
drop function if exists public.legendary_cycle_index(date);

commit;
