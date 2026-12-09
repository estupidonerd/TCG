-- ============================================================================
-- ROLLBACK de 20261007000000_coins_review_fixes.sql: deja get_my_coin_history y
-- admin_adjust_coins exactamente como estaban en 20261006000000_coins_base
-- (get_my_coin_history cuenta todo el libro para saber si hay otra página;
-- admin_adjust_coins sin la revisión del rango extremo). No toca datos ni tablas.
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

create or replace function public.get_my_coin_history(p_limit integer default 30, p_before bigint default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 100);
  v_rows jsonb;
  v_count integer;
  v_last bigint;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;

  with page as (
    select l.id, l.amount, l.reason, r.label, l.created_at
    from public.coin_ledger l
    join public.coin_reasons r on r.reason = l.reason
    where l.user_id = v_user_id
      and (p_before is null or l.id < p_before)
    order by l.id desc
    limit v_limit + 1
  ),
  shown as (select * from page order by id desc limit v_limit)
  select
    coalesce(jsonb_agg(
      jsonb_build_object('id', id, 'amount', amount, 'reason', reason, 'label', label, 'created_at', created_at)
      order by id desc
    ), '[]'::jsonb),
    count(*),
    min(id)
  into v_rows, v_count, v_last
  from shown;

  return jsonb_build_object(
    'items', v_rows,
    -- Si había uno más que el límite, hay otra página: se pide con este id.
    'next_before', case
      when (select count(*) from public.coin_ledger l
            where l.user_id = v_user_id and (p_before is null or l.id < p_before)) > v_limit
      then v_last
    end
  );
end;
$$;

create or replace function public.admin_adjust_coins(p_user_id uuid, p_amount integer, p_note text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note text := btrim(coalesce(p_note, ''));
begin
  if p_amount is null or p_amount = 0 then
    raise exception 'monto_invalido';
  end if;
  if char_length(v_note) = 0 then
    raise exception 'nota_obligatoria';
  end if;
  if char_length(v_note) > 300 then
    raise exception 'nota_muy_larga';
  end if;

  if p_amount > 0 then
    return public.grant_coins(p_user_id, p_amount, 'admin_adjust', 'admin', v_note, null);
  end if;
  return public.spend_coins(p_user_id, -p_amount, 'admin_adjust', 'admin', v_note, null);
end;
$$;

revoke execute on function public.get_my_coin_history(integer, bigint) from public, anon, authenticated;
grant execute on function public.get_my_coin_history(integer, bigint) to authenticated, service_role;
revoke execute on function public.admin_adjust_coins(uuid, integer, text) from public, anon, authenticated;
grant execute on function public.admin_adjust_coins(uuid, integer, text) to service_role;

commit;

notify pgrst, 'reload schema';
