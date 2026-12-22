-- ============================================================================
-- TEMPORADAS (2.11.B): dos interruptores por temporada y el premio de cartas aparte del personalizado.
--
--   seasons.grant_cards    «Entregar cartas al top 10» (true). Encendido, el anuncio las entrega SIEMPRE, haya o no
--                          premio personalizado. Se puede cambiar hasta que se anuncien los ganadores.
--   seasons.prize_visible  «Mostrar el premio a los jugadores» (false). Mientras esté apagado, el premio personalizado
--                          es un borrador y no viaja al jugador. Encendido no se puede apagar. Las temporadas que ya
--                          tenían un premio configurado (ya revelado) quedan en true.
--   season_winners.won_custom_prize  quién ganó el premio personalizado (manual), guardado al anunciar.
--
--   Anunciar con un premio configurado y oculto lo vuelve visible; y el premio visible de la temporada anunciada se
--   revela en el bloque del anuncio, mientras dura.
--
--   Ganadores al anunciar: sin premio, 10; con premio para N, el mayor entre 10 y N (o N si las cartas están
--   apagadas). Las cartas, del 1.º al 10.º. La legendaria del 1.º solo excluye la del ciclo de la tienda EN CURSO
--   (y las de medalla). Ya no hay barras rojas de «sin premio».
--
-- Aditiva: columnas nuevas, una función nueva y las siguientes reemplazadas, con la misma firma y los mismos permisos.
-- El código anterior sigue funcionando entre la migración y el despliegue.
-- Rollback: supabase/rollback/temporadas_opciones_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

alter table public.seasons
  add column grant_cards boolean not null default true,
  add column prize_visible boolean not null default false;

-- Lo que los jugadores ya veían sigue visible.
update public.seasons set prize_visible = true where prize_set_at is not null;

alter table public.seasons
  add constraint seasons_visible_needs_prize check (not prize_visible or prize_set_at is not null);

comment on column public.seasons.grant_cards is 'Al anunciar, entregar las cartas por defecto a los 10 primeros.';
comment on column public.seasons.prize_visible is 'El premio personalizado se muestra a los jugadores. De true no vuelve a false.';

alter table public.season_winners add column won_custom_prize boolean not null default false;

update public.season_winners w set won_custom_prize = true
from public.seasons s
where s.id = w.season_id and s.prize_set_at is not null and w.rank <= s.winners_count;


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
              and (si.starts_at is null or si.starts_at <= public.game_now())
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
  v_listed public.season_winners;
  v_awards jsonb;
  v_prev_prize jsonb := null;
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
      'mode', case when s.ends_at is null then 'ritmo' else 'temporada' end,
      -- El premio de cartas al top 10 (nunca cuáles cartas).
      'cards_prize', s.grant_cards
    );

    -- Premio personalizado: solo si el admin lo hizo visible. Si no, ni imagen ni texto: solo el cofre de adorno.
    if s.prize_visible then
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

    -- Con los ganadores anunciados, qué le tocó a este jugador.
    v_awards := null;
    if p.announced_at is not null then
      select * into v_listed from public.season_winners where season_id = p.id and user_id = v_uid;
      v_awards := jsonb_build_object(
        'listed', v_listed.user_id is not null,
        'prize', coalesce(v_listed.won_custom_prize, false),
        'card', v_listed.prize_card_id is not null);
    end if;

    v_previous := jsonb_build_object(
      'id', p.id, 'name', p.name, 'cover_url', p.cover_url, 'ended_at', p.ends_at,
      'announced', p.announced_at is not null,
      'my_final', jsonb_build_object('total', v_my_total, 'band', v_my_band),
      'end_window', coalesce(v_end_window, false),
      'my_awards', v_awards
    );
    if v_announced_recent then
      select coalesce(jsonb_agg(jsonb_build_object('rank', w.rank, 'display_name', w.display_name_snapshot) order by w.rank), '[]'::jsonb)
        into v_winners from public.season_winners w where w.season_id = p.id;
      select * into v_my_winner from public.season_winners where season_id = p.id and user_id = v_uid;
      -- El premio de la temporada anunciada, si es visible: se revela igual que el de la temporada en curso.
      if p.prize_visible then
        select version_seen into v_seen_version from public.season_prize_seen where season_id = p.id and user_id = v_uid;
        v_prev_prize := jsonb_build_object(
          'configured', true, 'image_url', p.prize_image_url, 'text', p.prize_text, 'winners_count', p.winners_count,
          'seen', coalesce(v_seen_version = p.prize_version, false));
      end if;
      v_previous := v_previous || jsonb_build_object('announcement', jsonb_build_object(
        'text', p.announcement_text,
        'announced_at', p.announced_at,
        'winners', v_winners,
        'prize', v_prev_prize,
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
      'cards_prize', s.grant_cards,
      -- «configured» para el jugador es «visible»: un premio oculto no viaja.
      'prize_configured', s.prize_visible,
      'prize_image_url', case when s.prize_visible then s.prize_image_url end,
      'prize_text', case when s.prize_visible then s.prize_text end,
      'chest_image_url', case when not s.prize_visible then v_gs.season_chest_image_url end) end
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
  select prize_version into v_version from public.seasons where id = p_season_id and prize_visible;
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

  if s.prize_visible then
    -- Premio que los jugadores ya ven: no se quita, los ganadores solo suben.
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
        -- Oculto es un borrador: se puede cambiar o quitar, y la versión no sube.
        prize_set_at = case when v_text is not null and p_winners_count >= 1
                            then coalesce(s.prize_set_at, public.game_now()) end,
        prize_version = case when v_text is not null and p_winners_count >= 1 then greatest(s.prize_version, 1) else 0 end
    where id = p_season_id
    returning * into v_row;
  end if;
  return to_jsonb(v_row);
end;
$$;

create or replace function public.admin_set_season_options(
  p_season_id uuid,
  p_grant_cards boolean,
  p_show_prize boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
begin
  -- Un valor nulo deja ese interruptor como está. El bloqueo es el mismo del anuncio: no se cambia a mitad de él.
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if p_grant_cards is not null and p_grant_cards <> s.grant_cards and s.announced_at is not null then
    raise exception 'Los ganadores ya se anunciaron: el interruptor de cartas no se puede cambiar.';
  end if;
  if p_show_prize is false and s.prize_visible then
    raise exception 'El premio ya se mostró a los jugadores: no se puede ocultar.';
  end if;
  if p_show_prize is true and s.prize_set_at is null then
    raise exception 'Primero configura el premio (texto y ganadores) para mostrarlo.';
  end if;

  update public.seasons
  set grant_cards = coalesce(p_grant_cards, grant_cards),
      prize_visible = prize_visible or coalesce(p_show_prize, false)
  where id = p_season_id
  returning * into s;
  return to_jsonb(s);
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
  v_prize integer;
  v_count integer;
begin
  select * into s from public.seasons where id = p_season_id;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  -- A cuántos les toca el premio personalizado (0 si no hay) y cuántos salen como ganadores.
  v_prize := case when s.prize_set_at is not null then s.winners_count else 0 end;
  v_count := case when v_prize = 0 then 10 when s.grant_cards then greatest(10, v_prize) else v_prize end;
  return jsonb_build_object(
    'grant_cards', s.grant_cards,
    'prize_winners', v_prize,
    'prize_visible', s.prize_visible,
    'winners_count', v_count,
    'winners', coalesce((
      select jsonb_agg(jsonb_build_object(
               'position', r.pos, 'user_id', r.user_id, 'email', u.email,
               'display_name', coalesce(p.display_name, p.player_code), 'total', r.total,
               'custom_prize', r.pos <= v_prize,
               'group', case when s.grant_cards and r.pos <= 10 then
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
  v_prize integer;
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

  -- A cuántos les toca el premio personalizado (manual, esté visible o no) y cuántos salen como ganadores.
  v_prize := case when s.prize_set_at is not null then s.winners_count else 0 end;
  v_count := case when v_prize = 0 then 10 when s.grant_cards then greatest(10, v_prize) else v_prize end;

  for r in
    select rk.user_id, rk.pos, rk.total from public.season_ranking(p_season_id) rk where rk.pos <= v_count order by rk.pos
  loop
    v_card := null;
    -- Las cartas van siempre del 1.º al 10.º si el interruptor está encendido, haya o no premio personalizado.
    if s.grant_cards and r.pos <= 10 then
      v_group := case when r.pos = 1 then 'legendaria' when r.pos <= 5 then 'alta' else 'rara' end;
      v_card := public.draw_default_season_prize_card(
        r.user_id, v_group,
        case v_group when 'legendaria' then v_ex_leg when 'alta' then v_ex_alta else v_ex_rara end);
      if v_card is null then
        raise exception 'No hay cartas elegibles para el premio por defecto del grupo «%». Agrega cartas o apaga «Entregar cartas al top 10» y vuelve a intentarlo.',
          case v_group when 'legendaria' then 'legendaria' when 'alta' then 'épica, variante o secreta' else 'rara' end;
      end if;
      if v_group = 'legendaria' then v_ex_leg := v_ex_leg || v_card;
      elsif v_group = 'alta' then v_ex_alta := v_ex_alta || v_card;
      else v_ex_rara := v_ex_rara || v_card;
      end if;
      perform public.grant_cards_to_user(r.user_id, jsonb_build_array(jsonb_build_object('card_id', v_card, 'quantity', 1)));
    end if;

    select coalesce(display_name, player_code, 'Jugador') into v_name from public.profiles where id = r.user_id;
    insert into public.season_winners (season_id, user_id, rank, total, display_name_snapshot, prize_card_id, won_custom_prize)
    values (p_season_id, r.user_id, r.pos, r.total, coalesce(v_name, 'Jugador'), v_card, r.pos <= v_prize);
    v_out := v_out || jsonb_build_array(jsonb_build_object('position', r.pos, 'user_id', r.user_id, 'prize_card_id', v_card,
                                                           'custom_prize', r.pos <= v_prize));
  end loop;

  update public.seasons
  set announced_at = public.game_now(), announcement_text = nullif(btrim(coalesce(p_announcement_text, '')), ''),
      -- Un premio configurado que seguía oculto se muestra al anunciar (con su revelado normal).
      prize_visible = prize_set_at is not null
  where id = p_season_id;

  if coalesce(p_show_prize_banner, false) then
    update public.challenge_banners set show_alt = true where slot = 'season';
  end if;

  return jsonb_build_object('season_id', p_season_id, 'grant_cards', s.grant_cards, 'prize_winners', v_prize, 'prize_revealed', v_prize > 0 and not s.prize_visible, 'winners', v_out);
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
  r record;
  v_out jsonb := '[]'::jsonb;
begin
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
revoke execute on function public.admin_set_season_options(uuid, boolean, boolean) from public, anon, authenticated;
grant execute on function public.admin_set_season_options(uuid, boolean, boolean) to service_role;
revoke execute on function public.get_my_season_progress() from public, anon, authenticated;
grant execute on function public.get_my_season_progress() to authenticated, service_role;
revoke execute on function public.mark_season_prize_seen(uuid) from public, anon, authenticated;
grant execute on function public.mark_season_prize_seen(uuid) to authenticated, service_role;
-- ----------------------------------------------------------------------------
-- Autoverificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_solo_servicio text[] := array[
    'public.draw_default_season_prize_card(uuid, text, uuid[])',
    'public.admin_update_season(uuid, text, text, text, text, integer)',
    'public.admin_preview_winners(uuid)',
    'public.admin_announce_season(uuid, text, boolean)',
    'public.admin_season_warnings()',
    'public.admin_set_season_options(uuid, boolean, boolean)'];
  v_jugador text[] := array[
    'public.get_my_season_progress()',
    'public.mark_season_prize_seen(uuid)'];
begin
  foreach f in array v_solo_servicio || v_jugador loop
    if has_function_privilege('anon', f, 'execute') or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'Los permisos de % no quedaron como deben. Se deshace todo.', f;
    end if;
    if not (select prosecdef from pg_proc where oid = f::regprocedure)
       or exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                  where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
      raise exception '% tiene EXECUTE para PUBLIC o no es SECURITY DEFINER. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_solo_servicio loop
    if has_function_privilege('authenticated', f, 'execute') then
      raise exception '% quedó abierta al navegador. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if not has_function_privilege('authenticated', f, 'execute') then
      raise exception 'El jugador no puede ejecutar %. Se deshace todo.', f;
    end if;
  end loop;
  if has_table_privilege('anon', 'public.seasons', 'select') or has_table_privilege('authenticated', 'public.seasons', 'select')
     or has_table_privilege('authenticated', 'public.season_winners', 'select') then
    raise exception 'seasons o season_winners quedaron legibles desde el navegador. Se deshace todo.';
  end if;
  if exists (select 1 from public.seasons where prize_set_at is not null and not prize_visible) then
    raise exception 'Quedó un premio ya configurado sin marcar como visible. Se deshace todo.';
  end if;
end
$verificar$;

do $verificar_on_delete$
declare v_malas text;
begin
  select string_agg(c.conrelid::regclass::text || '.' || a.attname, ', ')
    into v_malas
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.contype = 'f'
    and c.connamespace = 'public'::regnamespace
    and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
    and c.confdeltype not in ('c', 'n');
  if v_malas is not null then
    raise exception 'Columnas que apuntan a usuarios sin ON DELETE CASCADE ni SET NULL: %. Decláralo en la migración (CASCADE si son datos del propio jugador, SET NULL si es historial compartido). Se deshace todo.', v_malas;
  end if;
end
$verificar_on_delete$;

notify pgrst, 'reload schema';

commit;
