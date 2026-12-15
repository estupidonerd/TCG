-- ============================================================================
-- ROLLBACK de 20261027000000_seasons.sql (las temporadas, parte 1): devuelve grant_coins a su definición
-- ANTERIOR (la de 20261006000000_coins_base, sin el bloque de la temporada) y borra TODO lo nuevo: las 19
-- funciones, las cinco tablas (season_end_seen, season_prize_seen, season_winners, season_user_totals y
-- seasons) y las cinco columnas nuevas de game_settings. No toca nada que existiera antes.
--
-- OJO: se pierden las temporadas, los totales, los ganadores y lo que los jugadores vieron. Lo que ya se
-- entregó (las cartas del premio por defecto) NO se devuelve, y si el anuncio puso show_alt en el banner de
-- la subpestaña de temporada, ese interruptor tampoco se revierte (es un dato del banner).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

-- 1. grant_coins como estaba (misma firma, mismos permisos): sin la suma a la temporada.
create or replace function public.grant_coins(
  p_user_id uuid,
  p_amount integer,
  p_reason text,
  p_ref_type text default null,
  p_ref_id text default null,
  p_idem_key text default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_balance integer;
begin
  if p_amount is null or p_amount <= 0 or p_amount > 100000000 then
    raise exception 'monto_invalido';
  end if;
  if p_user_id is null or not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'usuario_inexistente';
  end if;
  if not exists (select 1 from public.coin_reasons where reason = p_reason) then
    raise exception 'motivo_invalido';
  end if;

  -- La fila del saldo se crea si no existe y se bloquea: dos operaciones del mismo
  -- jugador se hacen una detrás de la otra (la idempotencia y el saldo quedan a salvo).
  insert into public.user_wallets (user_id) values (p_user_id) on conflict (user_id) do nothing;
  select balance into v_balance from public.user_wallets where user_id = p_user_id for update;

  if p_idem_key is not null
     and exists (select 1 from public.coin_ledger where user_id = p_user_id and idem_key = p_idem_key) then
    return v_balance;
  end if;

  insert into public.coin_ledger (user_id, amount, reason, ref_type, ref_id, idem_key)
  values (p_user_id, p_amount, p_reason, p_ref_type, p_ref_id, p_idem_key);

  update public.user_wallets
  set balance = balance + p_amount, updated_at = public.game_now()
  where user_id = p_user_id
  returning balance into v_balance;

  return v_balance;
end;
$$;


-- 2. Las funciones nuevas.
drop function if exists public.get_my_season_progress();
drop function if exists public.mark_season_prize_seen(uuid);
drop function if exists public.mark_season_end_seen(uuid);
drop function if exists public.get_my_past_seasons();
drop function if exists public.admin_create_season(text, text, timestamptz, timestamptz, text, text);
drop function if exists public.admin_update_season(uuid, text, text, text, text, integer);
drop function if exists public.admin_set_season_end(uuid, timestamptz, text, text);
drop function if exists public.admin_season_leaderboard(uuid, integer);
drop function if exists public.admin_set_season_exclusion(uuid, uuid, boolean, text);
drop function if exists public.admin_close_season(uuid);
drop function if exists public.admin_preview_winners(uuid);
drop function if exists public.admin_announce_season(uuid, text, boolean);
drop function if exists public.admin_season_warnings();
drop function if exists public.admin_rebuild_season_totals(uuid);
drop function if exists public.draw_default_season_prize_card(uuid, text, uuid[]);
drop function if exists public.season_ranking(uuid);
drop function if exists public.season_band(integer, integer);
drop function if exists public.season_band_list();

-- 3. Las tablas (la política de season_winners se va con ella; después, su función auxiliar).
drop table if exists public.season_end_seen;
drop table if exists public.season_prize_seen;
drop table if exists public.season_winners;
drop table if exists public.season_user_totals;
drop table if exists public.seasons;
drop function if exists public.season_is_announced(uuid);

-- 4. Las columnas de game_settings (con sus restricciones).
alter table public.game_settings
  drop column if exists season_min_players_for_bands,
  drop column if exists season_band_thresholds,
  drop column if exists season_warning_days,
  drop column if exists season_chest_image_url,
  drop column if exists season_announcement_days;

commit;
