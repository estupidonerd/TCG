-- ============================================================================
-- ROLLBACK de 20261117000000_medal_history_rules (1.3.B).
-- Las familias con reglas nuevas (o card_count con rareza): si nadie tiene ninguno de sus niveles, se borran; si alguien
-- tiene alguno, quedan como manuales y desactivadas, para que nadie pierda una medalla. Después vuelven las funciones de
-- antes y se quitan la tabla y las columnas nuevas (se pierde la cuenta de sobres abiertos). Se puede correr más de una vez.
-- ============================================================================

begin;

do $familias$
declare
  v_familia record;
begin
  for v_familia in
    select id from public.medal_families
    where rule_type in ('forge_successes', 'forge_failures', 'streak_best', 'season_rank', 'packs_opened', 'trade_partners', 'gift_recipients', 'coins_earned', 'shop_purchases', 'daily_completed')
       or (rule_type = 'card_count' and rule_params ? 'rarity')
  loop
    if exists (select 1 from public.user_medals um join public.medals m on m.id = um.medal_id where m.family_id = v_familia.id) then
      update public.medals
      set is_automatic = false, auto_rule = null, is_active = false, level_active = false
      where family_id = v_familia.id;
      update public.medal_families
      set rule_type = null, rule_params = '{}'::jsonb, level_field = null, is_active = false
      where id = v_familia.id;
    else
      delete from public.medals where family_id = v_familia.id;
      delete from public.medal_families where id = v_familia.id;
    end if;
  end loop;
end
$familias$;

drop function if exists public.evaluate_my_medals();
drop function if exists public.admin_reset_packs_opened();

create or replace function public.open_pack_for_user(p_user_id uuid, p_pack_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pack public.pack_types%rowtype;
  v_selected_card_ids uuid[] := '{}';
  v_awarded jsonb := '[]'::jsonb;
  v_card_json jsonb;
  v_rarity public.card_rarity;
  v_card_id uuid;
  v_is_new boolean;
  v_current_qty integer;
  v_new_qty integer;
  v_base_pack_image_url text;
  v_pack_image_url text;
  v_trade_default text;
  v_variant_weight numeric;
  v_weekly_multiplier numeric;
  v_weekly_card_id uuid;
  i integer;
begin
  select * into v_pack from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'El tipo de sobre de este código ya no existe. Contacta a un admin.';
  end if;

  -- Los pesos de dentro de la rareza (1 = neutro si faltara la fila) y la carta de la semana en curso. Solo se lee:
  -- si la semana todavía no tiene carta, el multiplicador no actúa.
  select coalesce(variant_draw_weight, 1), coalesce(weekly_featured_multiplier, 1)
    into v_variant_weight, v_weekly_multiplier
  from public.game_settings where id = true;
  v_variant_weight := coalesce(v_variant_weight, 1);
  v_weekly_multiplier := coalesce(v_weekly_multiplier, 1);

  select card_id into v_weekly_card_id
  from public.weekly_cards
  where week_start = public.game_week_start(public.game_day());

  for i in 1..v_pack.cards_count loop
    if i = 1 and v_pack.guaranteed_rarity is not null then
      v_rarity := v_pack.guaranteed_rarity;
    else
      v_rarity := public.pick_weighted_rarity(v_pack.rarity_weights);
    end if;

    -- Muestreo ponderado: gana la carta con la menor -ln(1 - u) / peso (u = random()). Las de peso 0 no entran.
    select c.id into v_card_id
    from public.cards c
    where c.is_active
      and c.set_id = any(v_pack.allowed_set_ids)
      and not c.is_medal_reward
      and c.rarity = v_rarity
      and (c.variant_of is null or v_variant_weight > 0)
    order by -ln(1 - random()) / (
      (case when c.variant_of is not null then v_variant_weight else 1 end)
      * (case when c.id = v_weekly_card_id then v_weekly_multiplier else 1 end)
    )::double precision
    limit 1;

    -- Reserva 1: la rareza sorteada no tiene candidatas; cualquier rareza, con los mismos pesos.
    if v_card_id is null then
      select c.id into v_card_id
      from public.cards c
      where c.is_active
        and c.set_id = any(v_pack.allowed_set_ids)
        and not c.is_medal_reward
        and (c.variant_of is null or v_variant_weight > 0)
      order by -ln(1 - random()) / (
        (case when c.variant_of is not null then v_variant_weight else 1 end)
        * (case when c.id = v_weekly_card_id then v_weekly_multiplier else 1 end)
      )::double precision
      limit 1;
    end if;

    -- Reserva 2 (red de seguridad): si los pesos dejaron sin candidatas, sorteo uniforme sin pesos.
    if v_card_id is null then
      select c.id into v_card_id
      from public.cards c
      where c.is_active
        and c.set_id = any(v_pack.allowed_set_ids)
        and not c.is_medal_reward
      order by random()
      limit 1;
    end if;

    if v_card_id is null then
      raise exception 'No hay cartas disponibles para este sobre. Contacta a un admin.';
    end if;

    v_selected_card_ids := array_append(v_selected_card_ids, v_card_id);
  end loop;

  for i in 1..array_length(v_selected_card_ids, 1) loop
    v_card_id := v_selected_card_ids[i];

    select quantity into v_current_qty
    from public.user_cards
    where user_id = p_user_id and card_id = v_card_id;

    v_is_new := v_current_qty is null;

    select public.increase_user_card(p_user_id, v_card_id, 1) into v_new_qty;

    select jsonb_build_object(
      'card_id', c.id,
      'slug', c.slug,
      'name', c.name,
      'rarity', c.rarity,
      'image_front_url', c.image_front_url,
      'is_new', v_is_new,
      'quantity', v_new_qty,
      'genre_id', c.genre_id,
      'trait_id', c.trait_id,
      'power', c.power,
      'score', c.score,
      'use_card_name_as_display', c.use_card_name_as_display,
      'display_line_1', c.display_line_1,
      'display_line_2', c.display_line_2,
      'display_line_3', c.display_line_3,
      'apply_art_template', c.apply_art_template,
      'name_shadow_intensity', c.name_shadow_intensity,
      'name_font_size', c.name_font_size,
      'name_line_height', c.name_line_height,
      'variant_of', c.variant_of
    ) into v_card_json
    from public.cards c
    where c.id = v_card_id;

    v_awarded := v_awarded || jsonb_build_array(v_card_json);
  end loop;

  -- Medallas automáticas de colección: se revisa tras entregar las cartas. El evaluador nunca propaga un error.
  perform public.evaluate_collection_medals(p_user_id);

  select pack_image_url into v_base_pack_image_url from public.game_settings where id = true;
  v_pack_image_url := coalesce(v_pack.image_url, v_base_pack_image_url);

  select trade_default into v_trade_default from public.profiles where id = p_user_id;

  return jsonb_build_object(
    'pack_type_name', v_pack.name,
    'pack_image_url', v_pack_image_url,
    'skin', v_pack.skin,
    'trade_default', v_trade_default,
    'cards', v_awarded
  );
end;
$$;

create or replace function public.medal_rule_met(p_user_id uuid, p_rule jsonb)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_type text;
  v_start text;
  v_end text;
  v_created timestamptz;
begin
  if p_user_id is null or not public.medal_rule_valid(p_rule) then
    return false;
  end if;
  v_type := p_rule ->> 'type';

  if v_type = 'card_count' then
    return (select count(*) from public.user_cards uc where uc.user_id = p_user_id and uc.quantity > 0)
           >= (p_rule ->> 'threshold')::integer;

  elsif v_type = 'specific_cards' then
    return not exists (
      select 1
      from jsonb_array_elements_text(p_rule -> 'card_ids') e (card_id)
      where not exists (
        select 1 from public.user_cards uc
        where uc.user_id = p_user_id and uc.card_id = e.card_id::uuid and uc.quantity > 0
      )
    );

  elsif v_type = 'time_window' then
    select p.created_at into v_created from public.profiles p where p.id = p_user_id;
    if v_created is null then return false; end if;
    v_start := case when jsonb_typeof(p_rule -> 'start') = 'string' then p_rule ->> 'start' else null end;
    v_end := case when jsonb_typeof(p_rule -> 'end') = 'string' then p_rule ->> 'end' else null end;
    -- Inicio: desde las 00:00 de Colombia de ese día. Fin: el día completo, hasta las 23:59:59 de Colombia.
    if v_start is not null and v_created < (v_start::date::timestamp at time zone 'America/Bogota') then
      return false;
    end if;
    if v_end is not null and v_created >= ((v_end::date + 1)::timestamp at time zone 'America/Bogota') then
      return false;
    end if;
    return true;
  end if;

  return false;
end;
$$;

create or replace function public.medal_rule_valid(p_rule jsonb)
returns boolean
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_type text;
  v_start text;
  v_end text;
  v_d1 date;
  v_d2 date;
  v_ids jsonb;
  v_n integer;
begin
  if p_rule is null or jsonb_typeof(p_rule) <> 'object' then
    return false;
  end if;
  v_type := p_rule ->> 'type';

  if v_type = 'card_count' then
    -- coalesce: con el umbral ausente las comparaciones dan nulo, y un nulo nunca debe pasar por una regla válida.
    return coalesce(
      jsonb_typeof(p_rule -> 'threshold') = 'number'
      and (p_rule ->> 'threshold') ~ '^[0-9]{1,6}$'
      and (p_rule ->> 'threshold')::integer >= 1,
      false);

  elsif v_type = 'time_window' then
    v_start := case when jsonb_typeof(p_rule -> 'start') = 'string' then p_rule ->> 'start' else null end;
    v_end := case when jsonb_typeof(p_rule -> 'end') = 'string' then p_rule ->> 'end' else null end;
    -- Un extremo ausente o nulo no tiene límite; si viene, tiene que ser una fecha AAAA-MM-DD válida.
    if p_rule ? 'start' and jsonb_typeof(p_rule -> 'start') not in ('string', 'null') then return false; end if;
    if p_rule ? 'end' and jsonb_typeof(p_rule -> 'end') not in ('string', 'null') then return false; end if;
    if v_start is not null then
      if v_start !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
      v_d1 := v_start::date;
    end if;
    if v_end is not null then
      if v_end !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
      v_d2 := v_end::date;
    end if;
    return v_d1 is null or v_d2 is null or v_d1 <= v_d2;

  elsif v_type = 'specific_cards' then
    v_ids := p_rule -> 'card_ids';
    if jsonb_typeof(v_ids) is distinct from 'array' then return false; end if;
    v_n := jsonb_array_length(v_ids);
    if v_n < 1 or v_n > 200 then return false; end if;
    -- Todos son textos con forma de uuid y no se repiten.
    if exists (select 1 from jsonb_array_elements(v_ids) e where jsonb_typeof(e) <> 'string') then return false; end if;
    if (select count(distinct (e #>> '{}')::uuid) from jsonb_array_elements(v_ids) e) <> v_n then return false; end if;
    return true;
  end if;

  return false;
exception when others then
  return false;
end;
$$;

create or replace function public.medal_rule_trigger(p_type text)
returns text
language sql
immutable
security definer
set search_path = public
as $$
  select case p_type
           when 'card_count' then 'collection'
           when 'specific_cards' then 'collection'
           when 'time_window' then 'on_demand'
           else 'none'
         end;
$$;

create or replace function public.medal_rule_level_field(p_type text)
returns text
language sql
immutable
security definer
set search_path = public
as $$
  select case p_type when 'card_count' then 'threshold' else null end;
$$;

drop function if exists public.medal_metric(uuid, text);
drop function if exists public.medal_metric_meets(integer, jsonb);

drop table if exists public.medal_player_state;
alter table public.game_settings drop column if exists medals_count_since;
alter table public.coin_reasons drop column if exists counts_for_medals;

commit;

notify pgrst, 'reload schema';
