-- ============================================================================
-- ROLLBACK de 20260930000000_account_deletion.sql: quita delete_user_account y
-- account_deletions, y deja trades.sender_id, trades.receiver_id y
-- trade_items.user_id como estaban: NOT NULL y ON DELETE CASCADE.
--
-- OJO, LIMITACIÓN: NOT NULL no se puede volver a poner mientras existan filas
-- con esas columnas en null, y eso pasa en cuanto se borra alguna cuenta que
-- tenía intercambios (quedan anónimos en el historial del otro jugador). Si hay
-- filas así, este rollback SE DETIENE SIN CAMBIAR NADA y dice cuántas son.
-- Para poder seguir hay que decidir qué hacer con esos intercambios. La única
-- salida es borrarlos (con eso el otro jugador los pierde de su historial): el
-- bloque comentado al final hace exactamente eso; descoméntalo solo si estás de
-- acuerdo y vuelve a correr este archivo.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

do $revisar$
declare
  v_trades integer;
  v_items integer;
begin
  select count(*) into v_trades from public.trades where sender_id is null or receiver_id is null;
  select count(*) into v_items from public.trade_items where user_id is null;
  if v_trades > 0 or v_items > 0 then
    raise exception 'No se puede restaurar NOT NULL: hay % intercambios y % cartas de intercambio de cuentas eliminadas. No se cambió nada. Lee el bloque comentado al final de este archivo.',
      v_trades, v_items;
  end if;
end
$revisar$;

drop function if exists public.delete_user_account(uuid, text);
drop table if exists public.account_deletions;

alter table public.trades drop constraint if exists trades_sender_id_fkey;
alter table public.trades
  add constraint trades_sender_id_fkey
  foreign key (sender_id) references auth.users (id) on delete cascade;

alter table public.trades drop constraint if exists trades_receiver_id_fkey;
alter table public.trades
  add constraint trades_receiver_id_fkey
  foreign key (receiver_id) references auth.users (id) on delete cascade;

alter table public.trade_items drop constraint if exists trade_items_user_id_fkey;
alter table public.trade_items
  add constraint trade_items_user_id_fkey
  foreign key (user_id) references auth.users (id) on delete cascade;

alter table public.trades
  alter column sender_id set not null,
  alter column receiver_id set not null;
alter table public.trade_items alter column user_id set not null;

comment on column public.trades.sender_id is null;
comment on column public.trades.receiver_id is null;
comment on column public.trade_items.user_id is null;

commit;

notify pgrst, 'reload schema';

-- ----------------------------------------------------------------------------
-- SOLO SI DECIDES PERDER ESE HISTORIAL: borra los intercambios en los que una
-- de las dos cuentas ya no existe (sus cartas de intercambio se van en
-- cascada). Córrelo aparte, y después vuelve a correr este rollback completo.
-- ----------------------------------------------------------------------------
-- begin;
-- delete from public.trades where sender_id is null or receiver_id is null;
-- delete from public.trade_items where user_id is null;
-- commit;
