-- ============================================================================
-- ROLLBACK de la PARTE 2 del reto diario (migración 20261014000000_daily_challenge_types2):
-- quita los 7 generadores nuevos y la ayuda daily_pair_fact, y deja el despachador
-- daily_generate como quedó en la parte 1 (solo los 7 tipos primeros). La parte 1
-- queda intacta. No borra tablas ni datos.
--
-- Para borrar TODO el reto diario, usa supabase/rollback/reto_diario_rollback.sql
-- (sirve igual con o sin esta parte).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

create or replace function public.daily_generate(p_kind text, p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return case p_kind
    when 'true_false' then public.daily_gen_true_false(p_day, p_used)
    when 'who_said' then public.daily_gen_who_said(p_day, p_used)
    when 'who_scored_more' then public.daily_gen_who_scored(p_day, p_used, true)
    when 'who_scored_less' then public.daily_gen_who_scored(p_day, p_used, false)
    when 'score_threshold' then public.daily_gen_score_threshold(p_day, p_used)
    when 'season_of_work' then public.daily_gen_season_of_work(p_day, p_used)
    when 'season_of_quote' then public.daily_gen_season_of_quote(p_day, p_used)
    else null
  end;
end;
$$;

drop function if exists public.daily_gen_host_vs_podcast(date, uuid[]);
drop function if exists public.daily_gen_hosts_agree(date, uuid[]);
drop function if exists public.daily_gen_genre_two(date, uuid[]);
drop function if exists public.daily_gen_date_threshold(date, uuid[]);
drop function if exists public.daily_gen_quote_work(date, uuid[]);
drop function if exists public.daily_gen_which_first(date, uuid[]);
drop function if exists public.daily_gen_compare_scores(date, uuid[]);
drop function if exists public.daily_pair_fact(uuid, uuid);

revoke execute on function public.daily_generate(text, date, uuid[]) from public, anon, authenticated;
grant execute on function public.daily_generate(text, date, uuid[]) to service_role;

commit;
