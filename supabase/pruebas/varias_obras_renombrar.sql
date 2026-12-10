-- ============================================================================
-- VARIAS OBRAS POR EPISODIO — RENOMBRAR FILAS EXISTENTES (script de un solo uso).
--
-- Cambia el título de unas pocas filas ya cargadas (por ejemplo «Scott Pilgrim» pasa a
-- «Scott Pilgrim (cómic)») CONSERVANDO todo lo demás: notas, fecha, género, carta
-- vinculada y frases. Lo hace en UNA transacción y con comprobaciones: si algo no cuadra,
-- no cambia nada y dice por qué.
--
-- CÓMO SE USA
--   1. Corre antes varias_obras_listar_filas.sql (solo lee) y mira los títulos actuales.
--   2. Llena la lista `cambios` de abajo: temporada, episodio, título actual EXACTO (como
--      sale en el listado) y título nuevo. Una línea por fila. Borra las de ejemplo.
--   3. Corre todo el script. Al final muestra una tabla con lo que cambió.
--
-- COMPROBACIONES (cualquier fallo deshace todo):
--   - cada línea encuentra exactamente UNA fila (temporada + episodio + título actual);
--   - el título nuevo no está vacío y es distinto del actual;
--   - no queda otra fila en ese mismo episodio con el título nuevo;
--   - ningún título nuevo se repite dentro de la lista.
--
-- Solo toca work_title y updated_at. No borra nada. Los conteos de frases quedan iguales
-- (la tabla final los muestra antes y después).
-- ============================================================================

-- Las dos tablas temporales viven solo en tu sesión; se borran las de una corrida anterior.
-- (El editor avisará de «operaciones destructivas»: es este DROP de tablas temporales; acepta.)
drop table if exists pg_temp.cambios;
drop table if exists pg_temp.antes;

begin;

create temp table cambios (temporada text, episodio integer, titulo_actual text, titulo_nuevo text);
insert into cambios (temporada, episodio, titulo_actual, titulo_nuevo) values
  -- ('Temporada 2', 14, 'Scott Pilgrim', 'Scott Pilgrim (cómic)'),   -- ← ejemplo: reemplázalo por tus filas
  (null, null, null, null);
delete from cambios where titulo_actual is null;   -- borra la línea vacía de arriba

create temp table antes as
select e.id, e.season_label, e.episode_number, e.work_title,
       (select count(*) from public.podcast_quotes q where q.episode_id = e.id) as frases,
       e.juan_score, e.diego_score, e.podcast_score, e.air_date, e.card_id
from public.podcast_episodes e;

do $validar$
declare
  r record;
  v_n integer;
  v_norm constant text := '\s+';
begin
  if not exists (select 1 from cambios) then
    raise exception 'La lista «cambios» está vacía: llénala con las filas que quieres renombrar.';
  end if;
  for r in select * from cambios loop
    if btrim(coalesce(r.titulo_nuevo, '')) = '' then
      raise exception 'El título nuevo de «%» está vacío.', r.titulo_actual;
    end if;
    if lower(regexp_replace(btrim(r.titulo_nuevo), v_norm, ' ', 'g')) = lower(regexp_replace(btrim(r.titulo_actual), v_norm, ' ', 'g')) then
      raise exception 'El título nuevo de «%» es igual al actual.', r.titulo_actual;
    end if;
    select count(*) into v_n
    from public.podcast_episodes e
    where e.episode_number = r.episodio
      and lower(regexp_replace(btrim(coalesce(e.season_label, '')), v_norm, ' ', 'g')) = lower(regexp_replace(btrim(coalesce(r.temporada, '')), v_norm, ' ', 'g'))
      and lower(regexp_replace(btrim(e.work_title), v_norm, ' ', 'g')) = lower(regexp_replace(btrim(r.titulo_actual), v_norm, ' ', 'g'));
    if v_n <> 1 then
      raise exception 'La línea «% / % / %» encuentra % filas (tiene que ser exactamente 1). Revisa temporada, episodio y título actual con el listado.',
        coalesce(r.temporada, '(sin temporada)'), r.episodio, r.titulo_actual, v_n;
    end if;
    if exists (
      select 1 from public.podcast_episodes e
      where e.episode_number = r.episodio
        and lower(regexp_replace(btrim(coalesce(e.season_label, '')), v_norm, ' ', 'g')) = lower(regexp_replace(btrim(coalesce(r.temporada, '')), v_norm, ' ', 'g'))
        and lower(regexp_replace(btrim(e.work_title), v_norm, ' ', 'g')) = lower(regexp_replace(btrim(r.titulo_nuevo), v_norm, ' ', 'g'))
    ) then
      raise exception 'Ya hay otra fila en ese episodio con el título nuevo «%».', r.titulo_nuevo;
    end if;
  end loop;
  if exists (
    select 1 from cambios c1 join cambios c2
      on c1.ctid <> c2.ctid and c1.temporada is not distinct from c2.temporada and c1.episodio = c2.episodio
     and lower(regexp_replace(btrim(c1.titulo_nuevo), v_norm, ' ', 'g')) = lower(regexp_replace(btrim(c2.titulo_nuevo), v_norm, ' ', 'g'))
  ) then
    raise exception 'Dos líneas de la lista dejan el mismo título nuevo en el mismo episodio.';
  end if;
end
$validar$;

update public.podcast_episodes e
set work_title = regexp_replace(btrim(c.titulo_nuevo), '\s+', ' ', 'g'),
    updated_at = public.game_now()
from cambios c
where e.episode_number = c.episodio
  and lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) = lower(regexp_replace(btrim(coalesce(c.temporada, '')), '\s+', ' ', 'g'))
  and lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g')) = lower(regexp_replace(btrim(c.titulo_actual), '\s+', ' ', 'g'));

-- Verificación final dentro de la transacción: nada más cambió. Si falla, se deshace todo.
do $verificar$
declare
  v_malas integer;
begin
  select count(*) into v_malas
  from antes a join public.podcast_episodes e on e.id = a.id
  where a.season_label is distinct from e.season_label or a.episode_number is distinct from e.episode_number
     or a.juan_score is distinct from e.juan_score or a.diego_score is distinct from e.diego_score
     or a.podcast_score is distinct from e.podcast_score or a.air_date is distinct from e.air_date
     or a.card_id is distinct from e.card_id
     or a.frases <> (select count(*) from public.podcast_quotes q where q.episode_id = e.id);
  if v_malas > 0 then
    raise exception 'Cambió algo más que el título en % filas. Se deshace todo.', v_malas;
  end if;
  if (select count(*) from antes) <> (select count(*) from public.podcast_episodes) then
    raise exception 'Cambió la cantidad de filas. Se deshace todo.';
  end if;
end
$verificar$;

commit;

-- Lo que cambió (antes y después), con las frases que conserva cada fila. (Va después del
-- commit para que el editor muestre esta tabla como resultado.)
select a.season_label as temporada, a.episode_number as episodio,
       a.work_title as titulo_antes, e.work_title as titulo_ahora,
       a.frases as frases_antes, (select count(*) from public.podcast_quotes q where q.episode_id = e.id) as frases_ahora,
       e.juan_score as juan, e.diego_score as diego, e.id
from antes a join public.podcast_episodes e on e.id = a.id
where a.work_title is distinct from e.work_title
order by a.season_label, a.episode_number, e.work_title;
