-- ============================================================================
-- ROLLBACK de 20261113000000_auto_packs (sobres automáticos).
--
-- BORRA las reglas, las programaciones, el registro de sobres reclamados y la
-- marca de patron. Las cartas que ya se entregaron se quedan en las colecciones.
-- Se DETIENE si algún jugador tiene sobres guardados sin abrir: antes hay que
-- quitarle esas programaciones (o dejar que los abra).
-- Restaura admin_pack_type_usage y admin_delete_pack_type tal como estaban en
-- 20261004000000.
-- Si la app desplegada ya usa los sobres automáticos, vuelve primero a la versión
-- anterior del código.
-- ============================================================================

begin;

do $guardia$
declare
  v_pendientes bigint;
begin
  select coalesce(sum(stored_count), 0) into v_pendientes from public.pack_rule_players where removed_at is null;
  if v_pendientes > 0 then
    raise exception 'Hay % sobres automáticos sin abrir. No se deshizo nada.', v_pendientes;
  end if;
end
$guardia$;

drop function if exists public.admin_apply_pack_schedules(uuid, uuid[], jsonb, text, boolean);
drop function if exists public.admin_create_pack_schedule(uuid, uuid, uuid, jsonb);
drop function if exists public.admin_remove_pack_schedules(uuid, uuid[], boolean);
drop function if exists public.admin_update_pack_schedules(uuid, uuid[], jsonb);
drop function if exists public.admin_list_pack_schedules(uuid);
drop function if exists public.admin_lookup_emails(uuid, text[], uuid);
drop function if exists public.admin_replace_patrons(uuid, uuid[], boolean);
drop function if exists public.set_patron(uuid, uuid[], boolean);
drop function if exists public.admin_save_pack_rule(uuid, uuid, jsonb, text[], boolean);
drop function if exists public.claim_scheduled_pack(uuid);
drop function if exists public.get_my_pack_schedules();
drop function if exists public.pack_clean_emails(text[]);
drop function if exists public.pack_schedule_check(uuid, boolean, text, integer, integer, integer, integer);
drop function if exists public.pack_admin_check(uuid);
drop function if exists public.pack_rule_create_rows(uuid, uuid, timestamptz, text);
drop function if exists public.pack_schedule_skip_past(uuid);
drop function if exists public.pack_schedule_accumulate(uuid);
drop function if exists public.pack_schedule_first(text, integer, integer, boolean, date, timestamptz);
drop function if exists public.pack_schedule_next(text, integer, integer, timestamptz);

create or replace function public.admin_pack_type_usage(p_pack_type_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_archived timestamptz;
  v_codes bigint;
  v_redemptions bigint;
  v_gifts bigint;
  v_active bigint;
begin
  select archived_at into v_archived from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'Ese tipo de sobre no existe.';
  end if;
  select
    (select count(*) from public.codes c where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.redemptions r join public.codes c on c.id = r.code_id where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.gift_batches b
       where b.pack_type_id = p_pack_type_id
          or exists (select 1 from public.gift_batch_packs gp where gp.batch_id = b.id and gp.pack_type_id = p_pack_type_id)),
    (select count(*) from public.codes c
       where c.pack_type_id = p_pack_type_id and c.is_active and c.uses_count < c.max_uses
         and (c.expires_at is null or c.expires_at > public.game_now()))
  into v_codes, v_redemptions, v_gifts, v_active;

  return jsonb_build_object(
    'archived_at', v_archived,
    'codes', v_codes,
    'redemptions', v_redemptions,
    'gift_batches', v_gifts,
    'active_unused_codes', v_active
  );
end;
$$;

revoke execute on function public.admin_pack_type_usage(uuid) from public, anon, authenticated;
grant execute on function public.admin_pack_type_usage(uuid) to service_role;

create or replace function public.admin_delete_pack_type(p_pack_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_image text;
  v_codes bigint;
  v_redemptions bigint;
  v_gifts bigint;
  v_active bigint;
begin
  -- Bloquea la fila: un código o regalo nuevo con este sobre tiene que esperar
  -- y, si el sobre se borra, falla en vez de quedar huérfano.
  select image_url into v_image from public.pack_types where id = p_pack_type_id for update;
  if not found then
    raise exception 'Ese tipo de sobre no existe.';
  end if;
  select
    (select count(*) from public.codes c where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.redemptions r join public.codes c on c.id = r.code_id where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.gift_batches b
       where b.pack_type_id = p_pack_type_id
          or exists (select 1 from public.gift_batch_packs gp where gp.batch_id = b.id and gp.pack_type_id = p_pack_type_id)),
    (select count(*) from public.codes c
       where c.pack_type_id = p_pack_type_id and c.is_active and c.uses_count < c.max_uses
         and (c.expires_at is null or c.expires_at > public.game_now()))
  into v_codes, v_redemptions, v_gifts, v_active;

  if v_codes > 0 or v_redemptions > 0 or v_gifts > 0 then
    return jsonb_build_object(
      'deleted', false,
      'codes', v_codes,
      'redemptions', v_redemptions,
      'gift_batches', v_gifts,
      'active_unused_codes', v_active
    );
  end if;

  delete from public.pack_types where id = p_pack_type_id;

  return jsonb_build_object('deleted', true, 'image_url', v_image);
end;
$$;

revoke execute on function public.admin_delete_pack_type(uuid) from public, anon, authenticated;
grant execute on function public.admin_delete_pack_type(uuid) to service_role;

drop table public.pack_rule_claims;
drop table public.pack_rule_players;
drop table public.pack_rules;

alter table public.profiles drop column is_patron;
alter table public.game_settings drop column schedule_timezone;

commit;

notify pgrst, 'reload schema';
