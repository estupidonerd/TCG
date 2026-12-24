-- Qué puede escribir el navegador en profiles (la huella no ve los permisos por columna). Solo lee.
-- Debe salir: las columnas has_seen_welcome y trade_default, y la política profiles_update_own (UPDATE). Sin políticas
-- de INSERT ni DELETE, nadie puede crear ni borrar filas desde el navegador; sin sesión, ninguna columna.
select 'el jugador puede modificar la columna' as que, column_name::text as detalle
from information_schema.columns
where table_schema = 'public' and table_name = 'profiles'
  and has_column_privilege('authenticated', 'public.profiles', column_name, 'update')
union all
select 'sin sesión se puede modificar la columna', column_name::text
from information_schema.columns
where table_schema = 'public' and table_name = 'profiles'
  and has_column_privilege('anon', 'public.profiles', column_name, 'update')
union all
select 'política que permite escribir en profiles', policyname::text || ' (' || cmd || ')'
from pg_policies
where schemaname = 'public' and tablename = 'profiles' and cmd <> 'SELECT'
order by 1, 2;
