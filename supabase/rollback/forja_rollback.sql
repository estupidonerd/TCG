-- ============================================================================
-- ROLLBACK de 20261021000000_forge.sql (la forja de cartas): borra TODO lo nuevo: las nueve
-- funciones, las dos tablas (forge_runs y forge_consolation_values) y las cuatro columnas de
-- game_settings (forge_min_cards, forge_max_cards, forge_keep_copies y forge_odds) con sus
-- restricciones. No toca nada que existiera antes (ni accept_trade, create_trade, open_pack_for_user,
-- ni las monedas, los objetos, el reto diario o la semana).
--
-- OJO: se pierde el historial de forjas. Lo que ya se entregó NO se devuelve: las cartas que
-- salieron siguen en las colecciones, las cartas puestas no vuelven y las monedas de consuelo
-- siguen en el saldo (motivo forge_consolation en su historial). Las forjas extra gastadas no
-- vuelven.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop function if exists public.forge_cards(jsonb);
drop function if exists public.get_forge_preview(jsonb);
drop function if exists public.get_my_forge_cards();
drop function if exists public.admin_forge_simulate(jsonb, integer);
drop function if exists public.admin_forge_stats(integer);
drop function if exists public.forge_compute_weights(jsonb);
drop function if exists public.forge_validate_inputs(uuid, jsonb, boolean, boolean);
drop function if exists public.forge_spare_copies(uuid, uuid);

drop table if exists public.forge_runs;
drop table if exists public.forge_consolation_values;

alter table public.game_settings
  drop constraint if exists game_settings_forge_odds_valid,
  drop constraint if exists game_settings_forge_cards_range;

drop function if exists public.forge_odds_is_valid(jsonb);

alter table public.game_settings
  drop constraint if exists game_settings_forge_min_cards,
  drop constraint if exists game_settings_forge_max_cards,
  drop constraint if exists game_settings_forge_keep_copies,
  drop column if exists forge_min_cards,
  drop column if exists forge_max_cards,
  drop column if exists forge_keep_copies,
  drop column if exists forge_odds;

commit;
