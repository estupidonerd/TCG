-- Rollback de 20261031000000_card_set_icon_color.sql: borra card_sets.icon_color_hex (y con ella su CHECK).
-- Se pierden los colores de íconos configurados por expansión; los marcos no se tocan.
-- Primero se vuelve a desplegar el código anterior y después se corre esto. Se puede correr más de una vez.

begin;

alter table public.card_sets
  drop column if exists icon_color_hex;

commit;
