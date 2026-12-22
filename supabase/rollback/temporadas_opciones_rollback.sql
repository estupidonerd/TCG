-- ============================================================================
-- ROLLBACK de 20261112000000_season_options: vuelve las siete funciones a como estaban, borra la nueva y quita las
-- tres columnas. Si hay un premio configurado y OCULTO, se detiene: con las funciones de antes se volvería visible
-- solo. Primero quítalo o hazlo visible desde /admin/retos/temporada.
-- ============================================================================

begin;

do $revisar$
begin
  if exists (select 1 from public.seasons where prize_set_at is not null and not prize_visible) then
    raise exception 'Hay un premio configurado y oculto: con el código anterior se vería solo. Quítalo o hazlo visible antes de deshacer. No se cambió nada.';
  end if;
end
$revisar$;

drop function if exists public.admin_set_season_options(uuid, boolean, boolean);

create or replace function public.draw_default_season_prize_card(p_user_id uuid, p_group text, p_exclude_ids uuid[])
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_card uuid;
  v_exclude uuid[] := coalesce(p_exclude_ids, '{}');
begin
  if p_group not in ('legendaria', 'alta', 'rara') then
    raise exception 'El grupo del premio no es válido.';
  end if;

  for i in 1..2 loop
    select c.id into v_card
    from public.cards c
    join public.card_sets s on s.id = c.set_id
    where c.is_active and s.is_active
      -- Las cartas de medalla se ganan con la medalla: nunca son premio por defecto.
      and not c.is_medal_reward
      and (
        (p_group = 'legendaria' and c.rarity = 'legendaria'
          and not exists (
            select 1 from public.shop_items si
            where si.kind = 'legendary' and si.active and si.ref_id = c.id
              and (si.ends_at is null or si.ends_at > public.game_now())))
        or (p_group = 'alta' and c.rarity <> 'legendaria' and (c.rarity = 'epica' or public.is_card_secret(c.id)))
        or (p_group = 'rara' and c.rarity = 'rara' and not public.is_card_secret(c.id))
      )
      -- La primera vuelta evita las ya sorteadas; la segunda (si no quedó ninguna) las permite.
      and (i = 2 or c.id <> all (v_exclude))
    order by random()
    limit 1;
    exit when v_card is not null;
  end loop;

  return v_card;
end;
$$;

create or replace function public.get_my_season_progress()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_now timestamptz := public.game_now();
  v_today date := public.game_day(v_now);
  v_gs public.game_settings;
  s public.seasons;
  p public.seasons;
  v_total integer := 0;
  v_per_day integer;
  v_start_day date;
  v_days integer;
  v_wed integer;
  v_max_to_date integer;
  v_max_total integer;
  v_n integer := 0;
  v_pos integer;
  v_band integer;
  v_next integer;
  v_cut integer;
  v_cut_total integer;
  v_to_next integer;
  v_reason text;
  v_me jsonb;
  v_season jsonb;
  v_prize jsonb;
  v_previous jsonb := null;
  v_seconds_left integer;
  v_is_participant boolean;
  v_seen_version integer;
  v_winners jsonb;
  v_my_winner public.season_winners;
  v_my_total integer;
  v_my_band text;
  v_announced_recent boolean;
  v_end_window boolean;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select * into v_gs from public.game_settings where id = true;
  v_per_day := v_gs.daily_question_count * v_gs.daily_coins_per_correct + v_gs.daily_perfect_bonus;

  -- La temporada actual: la que contiene game_now().
  select * into s from public.seasons
  where starts_at <= v_now and (ends_at is null or ends_at > v_now)
  order by starts_at desc limit 1;

  if s.id is not null then
    select coalesce((select total from public.season_user_totals where season_id = s.id and user_id = v_uid), 0) into v_total;
    v_start_day := public.game_day(s.starts_at);
    v_days := greatest(1, v_today - v_start_day + 1);
    select count(*)::integer into v_wed
    from generate_series(v_start_day, v_today, interval '1 day') g where extract(isodow from g) = 3;
    v_max_to_date := v_days * v_per_day + v_gs.weekly_streak_bonus_credits * v_wed;

    if s.ends_at is not null then
      v_seconds_left := greatest(0, floor(extract(epoch from (s.ends_at - v_now)))::integer);
      v_days := greatest(1, public.game_day(s.ends_at - interval '1 microsecond') - v_start_day + 1);
      select count(*)::integer into v_wed
      from generate_series(v_start_day, public.game_day(s.ends_at - interval '1 microsecond'), interval '1 day') g
      where extract(isodow from g) = 3;
      v_max_total := v_days * v_per_day + v_gs.weekly_streak_bonus_credits * v_wed;
    end if;

    -- Franja: solo con suficientes jugadores con monedas y si el jugador está en el ranking.
    select count(*)::integer into v_n from public.season_ranking(s.id);
    select r.pos into v_pos from public.season_ranking(s.id) r where r.user_id = v_uid;
    v_is_participant := v_pos is not null;
    if v_n < v_gs.season_min_players_for_bands then
      v_reason := 'pocos_jugadores';
    elsif v_total = 0 then
      v_reason := 'sin_monedas';
    elsif not v_is_participant then
      v_reason := 'sin_franja';
    else
      v_band := public.season_band(v_n, v_pos);
      if v_band is null then
        v_reason := 'sin_franja';
      else
        -- Cuántas monedas le faltan para la franja mejor: el total del que está justo en ese corte, menos el suyo, más 1.
        select max(t) into v_next from unnest(public.season_band_list()) t
        where t < v_band and floor(v_n * t / 100.0) >= 1;
        if v_next is not null then
          v_cut := floor(v_n * v_next / 100.0)::integer;
          select r.total into v_cut_total from public.season_ranking(s.id) r where r.pos = v_cut;
          v_to_next := greatest(1, v_cut_total - v_total + 1);
        end if;
      end if;
    end if;

    v_me := jsonb_build_object(
      'total', v_total,
      'max_to_date', v_max_to_date,
      'below_pace', greatest(0, v_max_to_date - v_total),
      'band', jsonb_build_object(
        'threshold', v_band,
        'reason', case when v_band is null then v_reason end,
        'coins_to_next_band', v_to_next,
        'next_band', v_next
      )
    ) || case when s.ends_at is not null then jsonb_build_object('max_total', v_max_total) else '{}'::jsonb end;

    v_season := jsonb_build_object(
      'id', s.id, 'name', s.name, 'cover_url', s.cover_url, 'starts_at', s.starts_at, 'ends_at', s.ends_at,
      'days_left', case when s.ends_at is null then null else ceil(v_seconds_left / 86400.0)::integer end,
      'seconds_left', v_seconds_left,
      'status', 'activa',
      'mode', case when s.ends_at is null then 'ritmo' else 'temporada' end
    );

    -- Premio: revelado (configurado) o el cofre genérico.
    if s.prize_set_at is not null then
      select version_seen into v_seen_version from public.season_prize_seen where season_id = s.id and user_id = v_uid;
      v_prize := jsonb_build_object(
        'configured', true, 'image_url', s.prize_image_url, 'text', s.prize_text, 'winners_count', s.winners_count,
        'seen', coalesce(v_seen_version = s.prize_version, false));
    else
      v_prize := jsonb_build_object('configured', false, 'chest_image_url', v_gs.season_chest_image_url);
    end if;
  end if;

  -- La temporada anterior: la última que terminó.
  select * into p from public.seasons where ends_at is not null and ends_at <= v_now order by ends_at desc limit 1;
  if p.id is not null then
    v_announced_recent := p.announced_at is not null
      and p.announced_at > v_now - make_interval(days => v_gs.season_announcement_days);
    select coalesce(total, 0), final_band into v_my_total, v_my_band
    from public.season_user_totals where season_id = p.id and user_id = v_uid;
    v_my_total := coalesce(v_my_total, 0);
    v_end_window := p.announced_at is not null and v_my_total > 0
      and not exists (select 1 from public.season_end_seen where season_id = p.id and user_id = v_uid);

    v_previous := jsonb_build_object(
      'id', p.id, 'name', p.name, 'cover_url', p.cover_url, 'ended_at', p.ends_at,
      'announced', p.announced_at is not null,
      'my_final', jsonb_build_object('total', v_my_total, 'band', v_my_band),
      'end_window', coalesce(v_end_window, false)
    );
    if v_announced_recent then
      select coalesce(jsonb_agg(jsonb_build_object('rank', w.rank, 'display_name', w.display_name_snapshot) order by w.rank), '[]'::jsonb)
        into v_winners from public.season_winners w where w.season_id = p.id;
      select * into v_my_winner from public.season_winners where season_id = p.id and user_id = v_uid;
      v_previous := v_previous || jsonb_build_object('announcement', jsonb_build_object(
        'text', p.announcement_text,
        'announced_at', p.announced_at,
        'winners', v_winners,
        'is_winner', v_my_winner.user_id is not null,
        'my_prize_card', case when v_my_winner.prize_card_id is not null
                              then public.weekly_card_json(v_my_winner.prize_card_id, v_uid, false) end));
    end if;
  end if;

  return jsonb_build_object(
    'season', v_season,
    'me', v_me,
    'prize', v_prize,
    'previous', v_previous,
    -- Para la tercera pantalla de la ventana de fin: la temporada que sigue (la actual).
    'next', case when s.id is null then null else jsonb_build_object(
      'name', s.name, 'cover_url', s.cover_url, 'starts_at', s.starts_at,
      'prize_configured', s.prize_set_at is not null,
      'prize_image_url', case when s.prize_set_at is not null then s.prize_image_url end,
      'prize_text', case when s.prize_set_at is not null then s.prize_text end,
      'chest_image_url', case when s.prize_set_at is null then v_gs.season_chest_image_url end) end
  );
end;
$$;

create or replace function public.mark_season_prize_seen(p_season_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_version integer;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select prize_version into v_version from public.seasons where id = p_season_id and prize_set_at is not null;
  if not found then
    raise exception 'Esa temporada no tiene un premio para ver.';
  end if;
  insert into public.season_prize_seen (season_id, user_id, version_seen, seen_at)
  values (p_season_id, v_uid, v_version, public.game_now())
  on conflict (season_id, user_id) do update set version_seen = excluded.version_seen, seen_at = excluded.seen_at;
end;
$$;

create or replace function public.admin_update_season(
  p_season_id uuid,
  p_name text,
  p_cover_url text,
  p_prize_text text,
  p_prize_image_url text,
  p_winners_count integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
  v_text text := nullif(btrim(coalesce(p_prize_text, '')), '');
  v_image text := nullif(btrim(coalesce(p_prize_image_url, '')), '');
  v_row public.seasons;
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if p_name is not null and char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'El nombre es obligatorio y puede tener hasta 80 letras.';
  end if;
  if p_winners_count is not null and p_winners_count < 1 then
    raise exception 'La cantidad de ganadores tiene que ser 1 o más.';
  end if;
  if v_text is not null and char_length(v_text) > 1000 then
    raise exception 'El texto del premio puede tener hasta 1000 letras.';
  end if;

  if s.prize_set_at is not null then
    -- Premio ya configurado: no se quita, los ganadores solo suben.
    if v_text is null or p_winners_count is null then
      raise exception 'El premio ya configurado no se puede quitar.';
    end if;
    if p_winners_count < s.winners_count then
      raise exception 'La cantidad de ganadores solo puede subir (ahora es %).', s.winners_count;
    end if;
    update public.seasons
    set name = coalesce(btrim(p_name), name),
        cover_url = nullif(btrim(coalesce(p_cover_url, '')), ''),
        prize_text = v_text,
        prize_image_url = v_image,
        winners_count = p_winners_count,
        prize_version = prize_version + case when v_text is distinct from s.prize_text
                                              or v_image is distinct from s.prize_image_url then 1 else 0 end
    where id = p_season_id
    returning * into v_row;
  else
    update public.seasons
    set name = coalesce(btrim(p_name), name),
        cover_url = nullif(btrim(coalesce(p_cover_url, '')), ''),
        prize_text = v_text,
        prize_image_url = v_image,
        winners_count = p_winners_count,
        prize_set_at = case when v_text is not null and p_winners_count >= 1 then public.game_now() end,
        prize_version = case when v_text is not null and p_winners_count >= 1 then 1 else 0 end
    where id = p_season_id
    returning * into v_row;
  end if;
  return to_jsonb(v_row);
end;
$$;

create or replace function public.admin_preview_winners(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  s public.seasons;
  v_count integer;
begin
  select * into s from public.seasons where id = p_season_id;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  v_count := case when s.prize_set_at is not null then s.winners_count else 10 end;
  return jsonb_build_object(
    'default_prize', s.prize_set_at is null,
    'winners_count', v_count,
    'winners', coalesce((
      select jsonb_agg(jsonb_build_object(
               'position', r.pos, 'user_id', r.user_id, 'email', u.email,
               'display_name', coalesce(p.display_name, p.player_code), 'total', r.total,
               'group', case when s.prize_set_at is null then
                          case when r.pos = 1 then 'legendaria' when r.pos <= 5 then 'alta' else 'rara' end end)
             order by r.pos)
      from public.season_ranking(p_season_id) r
      join auth.users u on u.id = r.user_id
      left join public.profiles p on p.id = r.user_id
      where r.pos <= v_count
    ), '[]'::jsonb));
end;
$$;

create or replace function public.admin_announce_season(
  p_season_id uuid,
  p_announcement_text text,
  p_show_prize_banner boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
  r record;
  v_default boolean;
  v_count integer;
  v_group text;
  v_card uuid;
  v_ex_leg uuid[] := '{}';
  v_ex_alta uuid[] := '{}';
  v_ex_rara uuid[] := '{}';
  v_out jsonb := '[]'::jsonb;
  v_name text;
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if s.closed_at is null then
    raise exception 'La temporada tiene que estar cerrada para anunciarla.';
  end if;
  if s.announced_at is not null then
    raise exception 'Esta temporada ya se anunció.';
  end if;
  if p_announcement_text is not null and char_length(p_announcement_text) > 2000 then
    raise exception 'El anuncio puede tener hasta 2000 letras.';
  end if;

  v_default := s.prize_set_at is null;
  v_count := case when v_default then 10 else s.winners_count end;

  for r in
    select rk.user_id, rk.pos, rk.total from public.season_ranking(p_season_id) rk where rk.pos <= v_count order by rk.pos
  loop
    v_card := null;
    if v_default then
      v_group := case when r.pos = 1 then 'legendaria' when r.pos <= 5 then 'alta' else 'rara' end;
      v_card := public.draw_default_season_prize_card(
        r.user_id, v_group,
        case v_group when 'legendaria' then v_ex_leg when 'alta' then v_ex_alta else v_ex_rara end);
      if v_card is null then
        raise exception 'No hay cartas elegibles para el premio por defecto del grupo «%». Agrega cartas o configura un premio y vuelve a intentarlo.',
          case v_group when 'legendaria' then 'legendaria' when 'alta' then 'épica, variante o secreta' else 'rara' end;
      end if;
      if v_group = 'legendaria' then v_ex_leg := v_ex_leg || v_card;
      elsif v_group = 'alta' then v_ex_alta := v_ex_alta || v_card;
      else v_ex_rara := v_ex_rara || v_card;
      end if;
      perform public.grant_cards_to_user(r.user_id, jsonb_build_array(jsonb_build_object('card_id', v_card, 'quantity', 1)));
    end if;

    select coalesce(display_name, player_code, 'Jugador') into v_name from public.profiles where id = r.user_id;
    insert into public.season_winners (season_id, user_id, rank, total, display_name_snapshot, prize_card_id)
    values (p_season_id, r.user_id, r.pos, r.total, coalesce(v_name, 'Jugador'), v_card);
    v_out := v_out || jsonb_build_array(jsonb_build_object('position', r.pos, 'user_id', r.user_id, 'prize_card_id', v_card));
  end loop;

  update public.seasons
  set announced_at = public.game_now(), announcement_text = nullif(btrim(coalesce(p_announcement_text, '')), '')
  where id = p_season_id;

  if coalesce(p_show_prize_banner, false) then
    update public.challenge_banners set show_alt = true where slot = 'season';
  end if;

  return jsonb_build_object('season_id', p_season_id, 'default_prize', v_default, 'winners', v_out);
end;
$$;

create or replace function public.admin_season_warnings()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_now timestamptz := public.game_now();
  v_days integer;
  r record;
  v_out jsonb := '[]'::jsonb;
begin
  select season_warning_days into v_days from public.game_settings where id = true;

  for r in
    select id, name, ends_at from public.seasons
    where ends_at is not null and ends_at > v_now and prize_set_at is null
      and ends_at <= v_now + make_interval(days => v_days)
    order by ends_at
  loop
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'level', 'red', 'code', 'premio_sin_configurar', 'season_id', r.id, 'season_name', r.name, 'date', r.ends_at,
      'message', format('La temporada «%s» termina el %s y todavía no tiene premio configurado.',
                        r.name, to_char(r.ends_at at time zone 'America/Bogota', 'DD/MM/YYYY'))));
  end loop;

  for r in
    select id, name, ends_at from public.seasons
    where ends_at is not null and ends_at <= v_now and announced_at is null
    order by ends_at
  loop
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'level', 'yellow', 'code', 'sin_anunciar', 'season_id', r.id, 'season_name', r.name, 'date', r.ends_at,
      'message', format('La temporada «%s» ya terminó y todavía no se anunció.', r.name)));
  end loop;

  return v_out;
end;
$$;

revoke execute on function public.draw_default_season_prize_card(uuid, text, uuid[]) from public, anon, authenticated;
grant execute on function public.draw_default_season_prize_card(uuid, text, uuid[]) to service_role;
revoke execute on function public.admin_update_season(uuid, text, text, text, text, integer) from public, anon, authenticated;
grant execute on function public.admin_update_season(uuid, text, text, text, text, integer) to service_role;
revoke execute on function public.admin_preview_winners(uuid) from public, anon, authenticated;
grant execute on function public.admin_preview_winners(uuid) to service_role;
revoke execute on function public.admin_announce_season(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_announce_season(uuid, text, boolean) to service_role;
revoke execute on function public.admin_season_warnings() from public, anon, authenticated;
grant execute on function public.admin_season_warnings() to service_role;
revoke execute on function public.get_my_season_progress() from public, anon, authenticated;
grant execute on function public.get_my_season_progress() to authenticated, service_role;
revoke execute on function public.mark_season_prize_seen(uuid) from public, anon, authenticated;
grant execute on function public.mark_season_prize_seen(uuid) to authenticated, service_role;

alter table public.season_winners drop column won_custom_prize;
alter table public.seasons drop constraint seasons_visible_needs_prize;
alter table public.seasons drop column grant_cards, drop column prize_visible;

notify pgrst, 'reload schema';

commit;
