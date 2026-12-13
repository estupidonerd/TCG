-- ============================================================================
-- CONSULTA (solo lectura) para ver qué pasó con la semana y los escudos. Para el SQL Editor de
-- PRUEBAS. No cambia nada y NO necesita correo: muestra todas las cuentas que tengan retos
-- completados en los últimos 21 días, días cubiertos con escudo o entregas de la semana.
-- ============================================================================
with relevantes as (
  select user_id from public.daily_attempts
  where completed_at is not null and day >= public.game_day() - 21
  union select user_id from public.shield_uses
  union select user_id from public.weekly_claims
)
select 0 as orden, '(todas)' as cuenta, 'reloj de pruebas: hoy es' as que, public.game_day()::text as dato
union all
select 2, u.email::text, 'reto diario completado', a.day::text
from public.daily_attempts a join auth.users u on u.id = a.user_id
where a.completed_at is not null and a.day >= public.game_day() - 21 and a.user_id in (select user_id from relevantes)
union all
select 3, u.email::text, 'día cubierto con un escudo', s.day::text
from public.shield_uses s join auth.users u on u.id = s.user_id
union all
select 4, u.email::text, 'entrega de la semana (semana · monedas · ya la vio)',
       c.week_start::text || ' · ' || c.credits_granted || ' · ' || (c.revealed_at is not null)::text
from public.weekly_claims c join auth.users u on u.id = c.user_id
union all
select 5, u.email::text, 'escudos que le quedan', coalesce(i.quantity, 0)::text
from relevantes r join auth.users u on u.id = r.user_id
left join public.user_items i on i.user_id = r.user_id and i.item_key = 'shield'
order by cuenta, orden, dato;
