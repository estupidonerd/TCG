-- ============================================================================
-- ROLLBACK del reto diario (2.6): borra TODO lo nuevo (funciones, tablas y las seis
-- columnas de game_settings). No toca nada que existiera antes. Cada parte de la
-- pieza agrega aquí lo suyo.
--
-- OJO: se pierden las rondas, las preguntas, los intentos de los jugadores y los
-- reportes. Las MONEDAS que ya se entregaron (motivos daily_correct y
-- daily_perfect en coin_ledger) NO se tocan: son de los jugadores.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

-- ---- Varias obras por episodio (migración 20261017000000_podcast_varias_obras) ----
-- Solo las ayudas del reto; el índice y la importación del podcast se deshacen con
-- supabase/rollback/podcast_varias_obras_rollback.sql.
drop function if exists public.daily_episode_siblings(uuid[]);
drop function if exists public.daily_same_episode(uuid, uuid);

-- ---- Cambio de pago (migración 20261016000000_daily_pay_on_completion) ----------
drop function if exists public.daily_pay_attempt(uuid, date);

-- ---- Parte 2 (migración 20261014000000_daily_challenge_types2) -------------
drop function if exists public.daily_gen_host_vs_podcast(date, uuid[]);
drop function if exists public.daily_gen_hosts_agree(date, uuid[]);
drop function if exists public.daily_gen_genre_two(date, uuid[]);
drop function if exists public.daily_gen_date_threshold(date, uuid[]);
drop function if exists public.daily_gen_quote_work(date, uuid[]);
drop function if exists public.daily_gen_which_first(date, uuid[]);
drop function if exists public.daily_gen_compare_scores(date, uuid[]);
drop function if exists public.daily_pair_fact(uuid, uuid);

-- ---- Parte 1 (migración 20261013000000_daily_challenge_base) ----------------
drop function if exists public.report_daily_question(date, integer, text);
drop function if exists public.get_my_daily_history(integer);
drop function if exists public.answer_daily_question(integer, integer);
drop function if exists public.start_daily_question();
drop function if exists public.get_daily_round();
drop function if exists public.admin_list_question_reports();
drop function if exists public.admin_daily_stats(integer);
drop function if exists public.admin_regenerate_round(date);
drop function if exists public.admin_preview_daily_round(date);
drop function if exists public.ensure_daily_round(date);
drop function if exists public.daily_state_json(uuid, date);
drop function if exists public.daily_settle_attempt(uuid, date);
drop function if exists public.daily_generate(text, date, uuid[]);
drop function if exists public.daily_gen_true_false(date, uuid[]);
drop function if exists public.daily_gen_season_of_quote(date, uuid[]);
drop function if exists public.daily_gen_season_of_work(date, uuid[]);
drop function if exists public.daily_gen_score_threshold(date, uuid[]);
drop function if exists public.daily_gen_who_said(date, uuid[]);
drop function if exists public.daily_gen_who_scored(date, uuid[], boolean);
drop function if exists public.daily_quote_use(date);
drop function if exists public.daily_episode_use(date);
drop function if exists public.daily_episode_fact(uuid);
drop function if exists public.daily_work_label(uuid, boolean);
drop function if exists public.daily_month_year(date);
drop function if exists public.daily_fmt_score(numeric);
drop function if exists public.daily_season_number(text);

drop table if exists public.daily_question_reports;
drop table if exists public.daily_attempts;
drop table if exists public.daily_questions;
drop table if exists public.daily_rounds;

alter table public.game_settings
  drop column if exists daily_kind_weights,
  drop column if exists daily_seconds_extra_long,
  drop column if exists daily_seconds_per_question,
  drop column if exists daily_perfect_bonus,
  drop column if exists daily_coins_per_correct,
  drop column if exists daily_question_count;

commit;
