-- ============================================================================
-- BASE DEL SISTEMA DE MONEDAS. Todo es nuevo y se suma: seis tablas, once
-- funciones del sistema y tres de día/semana, una columna en game_settings y un
-- bucket de Storage. No renombra, elimina ni cambia el tipo de nada existente,
-- y NO toca redeem_code, open_pack_for_user ni grant_cards_to_user.
--
-- La moneda no tiene nombre: solo se guarda su ícono (game_settings.currency_icon_url).
--
--   Tablas (RLS activado en todas):
--     coin_reasons   motivos de un movimiento (clave de texto, etiqueta legible
--                    y si cuenta para la temporada). Lectura para autenticados.
--     coin_ledger    libro de movimientos: positivo gana, negativo gasta, nunca 0.
--                    SIN acceso directo para jugadores (se lee por función).
--     user_wallets   saldo de cada jugador (nunca negativo). Cada jugador lee el suyo.
--     item_catalog   objetos del juego (escudo de racha, forja extra) y su máximo.
--     user_items     cantidad de cada objeto por jugador. Cada jugador lee las suyas.
--     item_ledger    historial de objetos, solo para depurar. SIN acceso para jugadores.
--
--   Funciones internas (EXECUTE solo service_role; jamás desde el navegador):
--     grant_coins, spend_coins        idempotentes por (jugador, idem_key); el saldo
--                                     se bloquea (FOR UPDATE) antes de cambiarlo.
--     grant_item, consume_item        respetan el máximo del catálogo / lo que hay.
--   Día y semana de juego (hora de Colombia, basadas en game_now()):
--     game_day, game_week_start, next_game_day_start
--   Para el jugador (EXECUTE a authenticated; usan auth.uid(), nunca reciben el
--   usuario como dato):
--     get_my_wallet, get_my_coin_history
--   Para el admin (EXECUTE solo service_role; se llaman desde Server Actions con
--   requireAdmin()):
--     admin_adjust_coins, admin_get_user_wallet, admin_grant_item
--
-- Cambios respecto a lo pedido (para que no sorprendan):
--   * item_ledger lleva además `idem_key` (para que grant_item sea idempotente
--     como pide su firma) y `note` (la nota del admin).
--   * consume_item recibe un cuarto parámetro opcional p_reason (por defecto
--     'consume') para que el historial diga por qué se gastó.
--   * game_day, game_week_start y next_game_day_start no tienen datos de nadie:
--     las puede ejecutar authenticated y service_role (nunca anon).
--
-- Hora: usa game_now() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/monedas_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- TABLAS
-- ----------------------------------------------------------------------------
create table public.coin_reasons (
  reason text primary key,
  label text not null check (char_length(btrim(label)) > 0),
  counts_for_season boolean not null
);

comment on table public.coin_reasons is 'Motivos de los movimientos de monedas. label es el texto que ve el jugador.';
comment on column public.coin_reasons.counts_for_season is 'Si lo que se gana por este motivo cuenta para el ranking de la temporada.';

insert into public.coin_reasons (reason, label, counts_for_season) values
  ('daily_correct',       'Reto diario acertado',             true),
  ('daily_perfect',       'Reto diario perfecto',             true),
  ('weekly_streak_bonus', 'Bono de racha semanal',            true),
  ('medal',               'Medalla',                          true),
  ('admin_gift',          'Regalo del equipo',                false),
  ('admin_adjust',        'Ajuste del equipo',                false),
  ('forge_consolation',   'Consuelo de la forja',             false),
  ('shop_purchase',       'Compra en la tienda',              false),
  ('refund',              'Reembolso',                        false);

create table public.coin_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  -- Positivo gana, negativo gasta; nunca 0.
  amount integer not null check (amount <> 0),
  reason text not null references public.coin_reasons (reason),
  ref_type text,
  ref_id text,
  idem_key text,
  created_at timestamptz not null default public.game_now()
);

comment on table public.coin_ledger is 'Libro de movimientos de monedas. Los jugadores no lo leen directo: get_my_coin_history.';
comment on column public.coin_ledger.idem_key is 'Clave de idempotencia por jugador: repetir una operación con la misma clave no la repite.';
comment on column public.coin_ledger.ref_id is 'Referencia opcional (por ejemplo, la nota del admin en un ajuste).';

-- Una clave de idempotencia solo puede existir una vez por jugador.
create unique index coin_ledger_user_idem_key
  on public.coin_ledger (user_id, idem_key)
  where idem_key is not null;
create index idx_coin_ledger_user_created on public.coin_ledger (user_id, created_at);
create index idx_coin_ledger_reason_created on public.coin_ledger (reason, created_at);

create table public.user_wallets (
  user_id uuid primary key references auth.users (id) on delete cascade,
  balance integer not null default 0 check (balance >= 0),
  updated_at timestamptz not null default public.game_now()
);

comment on table public.user_wallets is 'Saldo de monedas de cada jugador. Solo cambia con grant_coins / spend_coins.';

create table public.item_catalog (
  item_key text primary key,
  label text not null check (char_length(btrim(label)) > 0),
  -- null = sin máximo.
  max_quantity integer check (max_quantity is null or max_quantity > 0)
);

comment on table public.item_catalog is 'Objetos del juego. max_quantity null = sin máximo por jugador.';

insert into public.item_catalog (item_key, label, max_quantity) values
  ('shield',      'Escudo de racha', 2),
  ('forge_token', 'Forja extra',     3);

create table public.user_items (
  user_id uuid not null references auth.users (id) on delete cascade,
  item_key text not null references public.item_catalog (item_key),
  quantity integer not null default 0 check (quantity >= 0),
  primary key (user_id, item_key)
);

comment on table public.user_items is 'Cantidad de cada objeto que tiene cada jugador.';

create table public.item_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  item_key text not null references public.item_catalog (item_key),
  delta integer not null check (delta <> 0),
  reason text not null,
  idem_key text,
  note text,
  created_at timestamptz not null default public.game_now()
);

comment on table public.item_ledger is 'Historial de objetos, solo para depuración. Los jugadores no lo leen.';

create unique index item_ledger_user_idem_key
  on public.item_ledger (user_id, idem_key)
  where idem_key is not null;
create index idx_item_ledger_user_created on public.item_ledger (user_id, created_at);

-- ----------------------------------------------------------------------------
-- game_settings: ícono de la moneda (opcional; vacío = ícono por defecto de la app).
-- game_settings ya tiene sus GRANT y su política de lectura pública: la columna
-- nueva queda cubierta por los mismos.
-- ----------------------------------------------------------------------------
alter table public.game_settings add column currency_icon_url text;

comment on column public.game_settings.currency_icon_url is
  'Dirección pública del ícono de la moneda (bucket currency). Null = se usa /currency-default.svg.';

-- ----------------------------------------------------------------------------
-- Storage: bucket del ícono. Lectura pública; NINGUNA política de escritura para
-- anon ni authenticated (como card-images): sube el admin desde una Server Action
-- con service_role, después de requireAdmin().
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('currency', 'currency', true, 524288, array['image/webp', 'image/png', 'image/svg+xml'])
on conflict (id) do nothing;

create policy currency_select_public
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'currency');

-- ----------------------------------------------------------------------------
-- RLS + GRANTS (desde el 30 de octubre de 2026 las tablas nuevas no quedan
-- accesibles solas). RLS en todas; los jugadores solo leen lo suyo.
-- ----------------------------------------------------------------------------
alter table public.coin_reasons enable row level security;
alter table public.coin_ledger enable row level security;
alter table public.user_wallets enable row level security;
alter table public.item_catalog enable row level security;
alter table public.user_items enable row level security;
alter table public.item_ledger enable row level security;

-- Catálogos: lectura para todos los autenticados.
create policy coin_reasons_select_authenticated
  on public.coin_reasons for select to authenticated using (true);
create policy item_catalog_select_authenticated
  on public.item_catalog for select to authenticated using (true);

-- Saldo y objetos: cada jugador solo ve sus filas.
create policy user_wallets_select_own
  on public.user_wallets for select to authenticated using (user_id = auth.uid());
create policy user_items_select_own
  on public.user_items for select to authenticated using (user_id = auth.uid());

-- coin_ledger e item_ledger: sin políticas (nadie las lee directo salvo service_role).

revoke all on table public.coin_reasons, public.coin_ledger, public.user_wallets,
  public.item_catalog, public.user_items, public.item_ledger
  from public, anon, authenticated;
grant all on table public.coin_reasons, public.coin_ledger, public.user_wallets,
  public.item_catalog, public.user_items, public.item_ledger
  to service_role;
grant select on table public.user_wallets, public.user_items,
  public.coin_reasons, public.item_catalog
  to authenticated;
-- Las secuencias de las columnas identity las usa el propio sistema (service_role
-- al ejecutar las funciones SECURITY DEFINER, que corren como su dueño).

-- ----------------------------------------------------------------------------
-- DÍA Y SEMANA DE JUEGO (hora de Colombia, sin horario de verano)
-- ----------------------------------------------------------------------------

-- La fecha de juego en hora de Colombia.
create or replace function public.game_day(p_ts timestamptz default public.game_now())
returns date
language sql
stable
security definer
set search_path = public
as $$
  select (p_ts at time zone 'America/Bogota')::date;
$$;

-- El jueves que abre la semana de juego a la que pertenece p_day.
create or replace function public.game_week_start(p_day date)
returns date
language sql
stable
security definer
set search_path = public
as $$
  select p_day - ((extract(dow from p_day)::int - 4 + 7) % 7);
$$;

-- El instante exacto en que empieza el siguiente día de juego (para una cuenta
-- regresiva).
create or replace function public.next_game_day_start(p_ts timestamptz default public.game_now())
returns timestamptz
language sql
stable
security definer
set search_path = public
as $$
  select ((public.game_day(p_ts) + 1)::timestamp at time zone 'America/Bogota');
$$;

revoke execute on function public.game_day(timestamptz) from public, anon, authenticated;
revoke execute on function public.game_week_start(date) from public, anon, authenticated;
revoke execute on function public.next_game_day_start(timestamptz) from public, anon, authenticated;
grant execute on function public.game_day(timestamptz) to authenticated, service_role;
grant execute on function public.game_week_start(date) to authenticated, service_role;
grant execute on function public.next_game_day_start(timestamptz) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- FUNCIONES INTERNAS DE MONEDAS (solo service_role)
-- ----------------------------------------------------------------------------

-- Suma monedas. Idempotente: si (p_user_id, p_idem_key) ya existe, no hace nada y
-- devuelve el saldo actual. Devuelve el saldo nuevo.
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

-- Gasta monedas. Bloquea el saldo (FOR UPDATE); si no alcanza, lanza
-- saldo_insuficiente y no cambia nada. Idempotente igual que grant_coins.
create or replace function public.spend_coins(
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

  insert into public.user_wallets (user_id) values (p_user_id) on conflict (user_id) do nothing;
  select balance into v_balance from public.user_wallets where user_id = p_user_id for update;

  if p_idem_key is not null
     and exists (select 1 from public.coin_ledger where user_id = p_user_id and idem_key = p_idem_key) then
    return v_balance;
  end if;

  if v_balance < p_amount then
    raise exception 'saldo_insuficiente';
  end if;

  insert into public.coin_ledger (user_id, amount, reason, ref_type, ref_id, idem_key)
  values (p_user_id, -p_amount, p_reason, p_ref_type, p_ref_id, p_idem_key);

  update public.user_wallets
  set balance = balance - p_amount, updated_at = public.game_now()
  where user_id = p_user_id
  returning balance into v_balance;

  return v_balance;
end;
$$;

-- Entrega objetos respetando el máximo del catálogo. Si el jugador ya está en el
-- máximo lanza limite_alcanzado; si solo cabe parte, entrega lo que cabe. Devuelve
-- cuánto entregó (con la misma idem_key repetida: lo que se entregó la primera vez).
create or replace function public.grant_item(
  p_user_id uuid,
  p_item_key text,
  p_qty integer,
  p_reason text,
  p_idem_key text default null,
  p_note text default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_max integer;
  v_current integer;
  v_fit integer;
  v_prev integer;
begin
  if p_qty is null or p_qty <= 0 or p_qty > 1000 then
    raise exception 'cantidad_invalida';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) = 0 then
    raise exception 'motivo_invalido';
  end if;
  if p_user_id is null or not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'usuario_inexistente';
  end if;
  select max_quantity into v_max from public.item_catalog where item_key = p_item_key;
  if not found then
    raise exception 'objeto_inexistente';
  end if;

  insert into public.user_items (user_id, item_key, quantity) values (p_user_id, p_item_key, 0)
  on conflict (user_id, item_key) do nothing;
  select quantity into v_current from public.user_items
  where user_id = p_user_id and item_key = p_item_key for update;

  if p_idem_key is not null then
    select delta into v_prev from public.item_ledger where user_id = p_user_id and idem_key = p_idem_key;
    if found then
      return greatest(v_prev, 0);
    end if;
  end if;

  if v_max is not null and v_current >= v_max then
    raise exception 'limite_alcanzado';
  end if;
  v_fit := case when v_max is null then p_qty else least(p_qty, v_max - v_current) end;

  update public.user_items set quantity = quantity + v_fit
  where user_id = p_user_id and item_key = p_item_key;

  insert into public.item_ledger (user_id, item_key, delta, reason, idem_key, note)
  values (p_user_id, p_item_key, v_fit, p_reason, p_idem_key, p_note);

  return v_fit;
end;
$$;

-- Gasta objetos: bloquea la fila; si no hay suficientes, lanza item_insuficiente.
-- Devuelve lo que queda.
create or replace function public.consume_item(
  p_user_id uuid,
  p_item_key text,
  p_qty integer,
  p_reason text default 'consume'
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_current integer;
begin
  if p_qty is null or p_qty <= 0 or p_qty > 1000 then
    raise exception 'cantidad_invalida';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) = 0 then
    raise exception 'motivo_invalido';
  end if;

  select quantity into v_current from public.user_items
  where user_id = p_user_id and item_key = p_item_key for update;

  if not found or v_current < p_qty then
    raise exception 'item_insuficiente';
  end if;

  update public.user_items set quantity = quantity - p_qty
  where user_id = p_user_id and item_key = p_item_key
  returning quantity into v_current;

  insert into public.item_ledger (user_id, item_key, delta, reason)
  values (p_user_id, p_item_key, -p_qty, p_reason);

  return v_current;
end;
$$;

revoke execute on function public.grant_coins(uuid, integer, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.spend_coins(uuid, integer, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.grant_item(uuid, text, integer, text, text, text) from public, anon, authenticated;
revoke execute on function public.consume_item(uuid, text, integer, text) from public, anon, authenticated;
grant execute on function public.grant_coins(uuid, integer, text, text, text, text) to service_role;
grant execute on function public.spend_coins(uuid, integer, text, text, text, text) to service_role;
grant execute on function public.grant_item(uuid, text, integer, text, text, text) to service_role;
grant execute on function public.consume_item(uuid, text, integer, text) to service_role;

-- ----------------------------------------------------------------------------
-- PARA EL JUGADOR (usan auth.uid(); nunca reciben el usuario como dato)
-- ----------------------------------------------------------------------------

-- Saldo, ícono y objetos del jugador que llama.
create or replace function public.get_my_wallet()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_icon text;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;

  select currency_icon_url into v_icon from public.game_settings where id = true;

  return jsonb_build_object(
    'balance', coalesce((select balance from public.user_wallets where user_id = v_user_id), 0),
    'icon_url', coalesce(nullif(btrim(v_icon), ''), '/currency-default.svg'),
    'items', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'item_key', c.item_key,
          'label', c.label,
          'quantity', coalesce(ui.quantity, 0),
          'max_quantity', c.max_quantity
        ) order by c.item_key
      )
      from public.item_catalog c
      left join public.user_items ui on ui.item_key = c.item_key and ui.user_id = v_user_id
    ), '[]'::jsonb)
  );
end;
$$;

-- Los últimos movimientos del jugador (más recientes primero), paginados con
-- p_before = el id del último que ya tienes.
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

revoke execute on function public.get_my_wallet() from public, anon, authenticated;
revoke execute on function public.get_my_coin_history(integer, bigint) from public, anon, authenticated;
grant execute on function public.get_my_wallet() to authenticated, service_role;
grant execute on function public.get_my_coin_history(integer, bigint) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- PARA EL ADMIN (solo service_role; las llaman Server Actions con requireAdmin())
-- ----------------------------------------------------------------------------

-- Suma o resta monedas con motivo admin_adjust. La nota (obligatoria) se guarda en
-- ref_id. Si resta y no alcanza el saldo, lanza saldo_insuficiente.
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

-- Saldo, objetos y los últimos 50 movimientos de un jugador (con las notas).
create or replace function public.admin_get_user_wallet(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if p_user_id is null or not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'usuario_inexistente';
  end if;

  return jsonb_build_object(
    'balance', coalesce((select balance from public.user_wallets where user_id = p_user_id), 0),
    'items', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'item_key', c.item_key,
          'label', c.label,
          'quantity', coalesce(ui.quantity, 0),
          'max_quantity', c.max_quantity
        ) order by c.item_key
      )
      from public.item_catalog c
      left join public.user_items ui on ui.item_key = c.item_key and ui.user_id = p_user_id
    ), '[]'::jsonb),
    'history', coalesce((
      select jsonb_agg(h order by (h ->> 'id')::bigint desc)
      from (
        select jsonb_build_object(
          'id', l.id, 'amount', l.amount, 'reason', l.reason, 'label', r.label,
          'ref_type', l.ref_type, 'ref_id', l.ref_id, 'created_at', l.created_at
        ) as h
        from public.coin_ledger l
        join public.coin_reasons r on r.reason = l.reason
        where l.user_id = p_user_id
        order by l.id desc
        limit 50
      ) t
    ), '[]'::jsonb)
  );
end;
$$;

-- Da objetos (escudo, forja extra) a un jugador, con motivo admin_adjust y una nota
-- obligatoria. Devuelve cuánto entregó (respeta el máximo del catálogo).
create or replace function public.admin_grant_item(
  p_user_id uuid,
  p_item_key text,
  p_qty integer,
  p_note text
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note text := btrim(coalesce(p_note, ''));
begin
  if char_length(v_note) = 0 then
    raise exception 'nota_obligatoria';
  end if;
  if char_length(v_note) > 300 then
    raise exception 'nota_muy_larga';
  end if;
  return public.grant_item(p_user_id, p_item_key, p_qty, 'admin_adjust', null, v_note);
end;
$$;

revoke execute on function public.admin_adjust_coins(uuid, integer, text) from public, anon, authenticated;
revoke execute on function public.admin_get_user_wallet(uuid) from public, anon, authenticated;
revoke execute on function public.admin_grant_item(uuid, text, integer, text) from public, anon, authenticated;
grant execute on function public.admin_adjust_coins(uuid, integer, text) to service_role;
grant execute on function public.admin_get_user_wallet(uuid) to service_role;
grant execute on function public.admin_grant_item(uuid, text, integer, text) to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  t text;
  f text;
  v_abierta text;
  v_internas text[] := array[
    'public.grant_coins(uuid, integer, text, text, text, text)',
    'public.spend_coins(uuid, integer, text, text, text, text)',
    'public.grant_item(uuid, text, integer, text, text, text)',
    'public.consume_item(uuid, text, integer, text)',
    'public.admin_adjust_coins(uuid, integer, text)',
    'public.admin_get_user_wallet(uuid)',
    'public.admin_grant_item(uuid, text, integer, text)'
  ];
  v_jugador text[] := array[
    'public.get_my_wallet()',
    'public.get_my_coin_history(integer, bigint)',
    'public.game_day(timestamptz)',
    'public.game_week_start(date)',
    'public.next_game_day_start(timestamptz)'
  ];
begin
  foreach t in array array['coin_reasons','coin_ledger','user_wallets','item_catalog','user_items','item_ledger'] loop
    if not (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass) then
      raise exception 'La tabla % no tiene RLS activado. Se deshace todo.', t;
    end if;
    if has_table_privilege('anon', 'public.' || t, 'select') then
      raise exception 'anon puede leer %. Se deshace todo.', t;
    end if;
    if not has_table_privilege('service_role', 'public.' || t, 'select') then
      raise exception 'service_role no puede leer %. Se deshace todo.', t;
    end if;
  end loop;

  foreach t in array array['user_wallets','user_items','coin_reasons','item_catalog'] loop
    if not has_table_privilege('authenticated', 'public.' || t, 'select')
       or has_table_privilege('authenticated', 'public.' || t, 'insert')
       or has_table_privilege('authenticated', 'public.' || t, 'update')
       or has_table_privilege('authenticated', 'public.' || t, 'delete') then
      raise exception 'authenticated debe poder SOLO leer %. Se deshace todo.', t;
    end if;
  end loop;
  foreach t in array array['coin_ledger','item_ledger'] loop
    if has_table_privilege('authenticated', 'public.' || t, 'select') then
      raise exception 'authenticated puede leer % directo. Se deshace todo.', t;
    end if;
  end loop;

  foreach f in array v_internas || v_jugador loop
    select p.oid::regprocedure::text into v_abierta
    from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
    if v_abierta is not null or has_function_privilege('anon', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % no quedó cerrada para PUBLIC y anon y abierta a service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_internas loop
    if has_function_privilege('authenticated', f, 'execute') then
      raise exception 'La función interna % la puede ejecutar authenticated. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if not has_function_privilege('authenticated', f, 'execute') then
      raise exception 'La función % debe poder ejecutarla authenticated. Se deshace todo.', f;
    end if;
  end loop;

  if (select count(*) from public.coin_reasons) <> 9 or (select count(*) from public.item_catalog) <> 2 then
    raise exception 'No quedaron los 9 motivos y los 2 objetos iniciales. Se deshace todo.';
  end if;
  if not exists (select 1 from storage.buckets where id = 'currency' and public) then
    raise exception 'No quedó el bucket público currency. Se deshace todo.';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'game_settings' and column_name = 'currency_icon_url'
  ) then
    raise exception 'No quedó game_settings.currency_icon_url. Se deshace todo.';
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE
-- CASCADE ni SET NULL.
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

commit;

notify pgrst, 'reload schema';
