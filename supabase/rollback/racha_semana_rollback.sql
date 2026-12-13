-- ============================================================================
-- ROLLBACK de 20261019000000_weekly_streak.sql (racha, escudo y carta de la semana, 2.7):
-- borra TODO lo nuevo: el trigger de daily_attempts, las funciones (nueve, más apply_auto_shields si ya se corrió el escudo automático), las tres tablas
-- (weekly_claims, shield_uses, weekly_cards) y la columna weekly_streak_bonus_credits de
-- game_settings. No toca nada que existiera antes (ni el reto diario, ni las monedas, ni
-- los objetos, ni open_pack_for_user, redeem_code o create_trade).
--
-- OJO: se pierden las entregas registradas (weekly_claims), los días cubiertos con
-- escudo (shield_uses) y las cartas elegidas por semana. Lo que ya se entregó a los
-- jugadores NO se devuelve: las cartas siguen en sus colecciones, las monedas en su saldo
-- (con el motivo weekly_streak_bonus en su historial) y los escudos gastados no vuelven.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop trigger if exists daily_attempts_settle_week on public.daily_attempts;

drop function if exists public.weekly_settle_on_daily_completed();
drop function if exists public.apply_auto_shields(uuid);
drop function if exists public.get_my_week();
drop function if exists public.use_shield(date);
drop function if exists public.mark_weekly_reveal_seen(date);
drop function if exists public.admin_set_weekly_card(date, uuid);
drop function if exists public.admin_week_overview(integer);
drop function if exists public.settle_week_if_complete(uuid, date);
drop function if exists public.ensure_weekly_card(date);
drop function if exists public.weekly_card_json(uuid, uuid, boolean);

drop table if exists public.weekly_claims;
drop table if exists public.shield_uses;
drop table if exists public.weekly_cards;

alter table public.game_settings
  drop constraint if exists game_settings_weekly_streak_bonus_credits,
  drop column if exists weekly_streak_bonus_credits;

commit;
