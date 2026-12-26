-- ============================================================================
-- ROLLBACK de 20261127000000_pick_one_of_three («Elegir 1 de 3 sobres»): borra las tres funciones, la tabla
-- pack_offers y la casilla de las reglas. No toca cartas, sobres guardados ni reclamos: lo que cada jugador ya abrió
-- se queda, y los sobres sin abrir se abren como antes.
--
-- ANTES de correrlo hay que volver a desplegar la versión anterior del juego: la versión nueva llama a estas funciones
-- y sin ellas «Abrir sobre» falla.
-- ============================================================================

begin;

drop function if exists public.choose_pack_offer(uuid, integer);
drop function if exists public.get_pack_offer(uuid);
drop function if exists public.draw_bonus_card(uuid, uuid);
drop table if exists public.pack_offers;
alter table public.pack_rules drop column if exists pick_one_of_three;

commit;
