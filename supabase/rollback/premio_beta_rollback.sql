-- ============================================================================
-- ROLLBACK de 20261128000000_beta_reward.
--
-- ¡NO LO CORRAS DESPUÉS DE EJECUTAR EL PREMIO! Borra las tablas donde quedó guardado lo que se quitó a cada jugador.
-- Este archivo es solo para deshacer la migración mientras el premio no se haya ejecutado, y se detiene solo si ya
-- hay registros.
--
-- ANTES de correrlo hay que volver a desplegar la versión anterior del juego. Los escudos de bienvenida ya entregados
-- no se quitan.
-- ============================================================================

begin;

do $$
begin
  if exists (select 1 from public.beta_reward_log) then
    raise exception 'El premio ya se ejecutó: este rollback borraría lo guardado. No se hace nada.';
  end if;
end
$$;

drop function if exists public.claim_welcome_shield();
drop function if exists public.player_beta_reward();
drop function if exists public.beta_reward_run(uuid, uuid, integer, integer, integer, integer);
drop function if exists public.beta_reward_preview(uuid, integer, integer, integer, integer);
drop function if exists public.beta_reward_blockers(uuid);
drop function if exists public.beta_reward_pack_problem(uuid);
drop function if exists public.beta_reward_accounts(integer, integer, integer, integer);
drop function if exists public.beta_reward_cutoff();
drop table if exists public.beta_reward_backup, public.beta_reward_released, public.beta_reward_removed, public.beta_reward_log;
alter table public.game_settings drop column if exists beta_reward_armed;
delete from public.coin_reasons r
where r.reason in ('beta_reward', 'beta_reset') and not exists (select 1 from public.coin_ledger l where l.reason = r.reason);

commit;
