# Contexto del proyecto

Juego de cartas coleccionable en navegador. Los jugadores reciben códigos por
mail, los canjean por sobres aleatorios, arman su colección, intercambian
cartas con otros jugadores e imprimen sus cartas en casa.

## Stack
Next.js 15 App Router, TypeScript, Tailwind, Framer Motion, Supabase
(Auth con Google, Postgres, Storage, RLS), desplegado en Vercel.

## Dominio de producción
El juego se publica en tcg.estupidonerd.com (subdominio, vía CNAME en GoDaddy
apuntando a Vercel). El sitio principal del podcast en estupidonerd.com no se
toca.

## Reglas de diseño del juego (no negociables)
- Poder, Coste y Resistencia son el MISMO número por carta, escala 0-10. Nunca
  tres campos separados.
- Género (10 valores fijos) y Rasgo (5 valores fijos) son catálogos cerrados
  en las tablas genres y traits, cargados una sola vez. Nunca texto libre por
  carta. Cada carta referencia un genre_id y un trait_id, no más.
- La habilidad de cada carta no se escribe a mano: se deriva de su Género
  (base + versión Fandom con 3+ en mesa) y su Rasgo, leídas de genres/traits.
- El dorso de la carta es único para todo el juego (game_settings), nunca se
  sube por carta.

## Reglas innegociables
- Las cartas son datos en la base, nunca código. Agregar cartas o expansiones
  jamás debe requerir modificar el proyecto ni volver a desplegar.
- Toda lógica que otorgue o mueva cartas (canje, intercambio) vive en funciones
  de Postgres con SECURITY DEFINER y transacciones. Nunca en el cliente.
- La tabla codes no es legible por usuarios bajo ninguna condición.
- La service_role key nunca llega al navegador.
- Mobile-first siempre. Se prueba en celular antes de darlo por hecho.
- Todas las animaciones respetan prefers-reduced-motion.
- Textos de interfaz en español, tuteando (tú, tienes, puedes, haz clic), como
  se habla en Colombia. NUNCA voseo (nunca "vos", "tenés", "andá", "hacé clic").
  Si encontrás texto en voseo en el proyecto, es un error a corregir.

## Reglas de base de datos
- Desde el 30 de octubre de 2026, Supabase ya no da acceso automático a las
  tablas nuevas del esquema public. Toda migración que cree una tabla debe
  incluir, en el mismo archivo, sus GRANT con el mínimo permiso necesario:
  SELECT a anon solo si la tabla es de lectura pública; SELECT a authenticated
  en lo que el jugador debe leer (el RLS limita las filas); INSERT, UPDATE o
  DELETE a authenticated solo si el cliente escribe directo con una política
  de RLS; y todos los permisos a service_role. Si toda la escritura pasa por
  funciones SECURITY DEFINER, no des escritura directa a authenticated. El
  RLS sigue siendo obligatorio además del GRANT.
- Toda función nueva en public termina con `revoke execute ... from public` y
  con su `grant execute` explícito al rol que corresponda: `service_role`,
  `authenticated` o ambos, y `anon` solo si la usa la pantalla de entrada sin
  sesión (hoy: `get_public_access_state`, `get_active_splash` y `send_feedback`). Si es una
  función interna que solo llaman otras funciones (SECURITY DEFINER), solo
  `service_role`. El `revoke ... from public` es obligatorio aunque las
  funciones nuevas ya nazcan cerradas para anon y authenticated (migración
  `20260925000000_default_privileges_functions`): Postgres da EXECUTE a PUBLIC a
  toda función nueva y anon y authenticated lo heredan. Una función que recibe
  un id de usuario como parámetro nunca debe ser ejecutable por el navegador
  si no valida quién llama con `auth.uid()`.
- Toda tabla nueva con una columna que apunte a un usuario (`auth.users` o
  `public.profiles`) declara de forma explícita su ON DELETE: `CASCADE` para
  datos propios del jugador y sus listas (como `user_cards`, `decks`,
  `contacts` y `blocked_users`), o `SET NULL` para historial compartido con
  otro jugador (como `trades` y `trade_items`: la columna acepta null y las
  pantallas muestran "Cuenta eliminada"). Nunca `NO ACTION`, `RESTRICT`,
  `SET DEFAULT` ni sin declarar: `delete_user_account` se detiene si encuentra
  una columna así y ninguna cuenta se podría borrar. Para que el error salga al
  correr la migración en Pruebas y no al borrar una cuenta real, la
  autoverificación de cada migración incluye este bloque, tal cual:

  ```sql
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
  ```

- **Lectura de colecciones y cartas secretas (regla permanente).** Una pantalla NUNCA lee directamente filas de
  `user_cards` de otro jugador ni cartas secretas (según `is_card_secret`) o inactivas que el jugador no tiene; siempre
  pasa por una función SECURITY DEFINER. La RLS lo hace cumplir: `user_cards` solo deja leer las filas propias
  (`user_id = auth.uid()`); `cards` deja leer una carta si eres admin (`is_current_user_admin()`), si está activa y no es
  secreta, si la tienes, o si aparece en uno de tus intercambios; `anon` no lee ninguna de las dos; nadie con sesión
  escribe en ellas (solo `service_role` o funciones SECURITY DEFINER). Lo ajeno que sí se muestra (por ejemplo lo que
  otro jugador marcó como disponible para intercambio, `get_player_tradeable_cards`) sale de una función nueva con
  `search_path` fijo que recibe el id mínimo, valida que quien llama tiene derecho y devuelve solo lo que esa pantalla
  necesita. Lo que decide qué carta es secreta vive en `is_card_secret` (`variant_of`, `is_secret` e `is_medal_reward`, ya
  extendida por 1.3 medallas): nunca se copia esa condición en otra parte. Las piezas que vienen (1.4 sobres automáticos,
  1.5 Mercado) tienen que cumplirla.

## Cajas de pantalla con un mat equipado (regla permanente)
Cuando el jugador tiene un mat equipado (`html[data-mat]`, cosméticos 2.10), lo que va suelto sobre el fondo se lee mal.
Por eso, **toda pantalla del jugador, nueva o existente, agrupa lo que va sobre el fondo en cajas `mat-header`** (en
`app/globals.css`): una caja sólida de puntas redondeadas de 4 px, tan ancha como las demás cajas, que envuelve el bloque
COMPLETO que explica o agrupa:
- el título, el subtítulo, el texto explicativo y los controles que van con ellos (botón de la derecha, filtros, pestañas,
  búsqueda, anillos, código, aviso del máximo, botón de borrar), nunca una caja solo alrededor del título;
- cuando toda la pantalla (o un paso) es un solo bloque, la caja llega hasta su texto final: Ciclo y Temporada (del título
  al texto de cuándo termina y a los ganadores pasados), Amigos (del título a la lista y a su texto final) y cada paso de
  Nuevo intercambio (la pregunta, la lista y la búsqueda; o el jugador, lo que ofreces o pides y las cartas; o el resumen).
Lo que ya es una tarjeta sólida (`bg-surface`) no necesita caja. En Arcade, la caja del título y la del contenido se unen con
`mat-join` (ver `ChallengeTab`, prop `join`). Una caja nunca cambia el espaciado de quien no tiene mat (la clase no hace nada
sin `data-mat`), y nada de esto se aplica en `/admin`, `/imprimir`, paneles oscuros ni diálogos (`data-no-mat`). La lista de
pantallas y de elementos sueltos está en ESTADO.md (cosméticos, punto 65); al crear una pantalla nueva del jugador, agrégala ahí.

## Identidad de marca
Tipografía: Titillium Web (Google Fonts). Títulos y nombres de carta en peso 900
siempre en MAYÚSCULAS. Subtítulos en 300. Texto corrido en 400.

Paleta:
- #8100CC violeta, acento secundario y rareza rara
- #FF3333 rojo, títulos y acción principal
- #F2D80A amarillo, destacados y rareza legendaria
- #000021 azul casi negro, fondos inmersivos
- #EAEFF4 blanco azulado, fondo general

Interfaz general sobre #EAEFF4. Apertura de sobre y detalle de carta a pantalla
completa sobre #000021. Nunca uses colores fuera de esta paleta.

Tokens de color (definidos en `app/globals.css`, salen de las variables
`--marca-*`): `page` (#EAEFF4), `surface` (#FFFFFF), `surface-raised`
(#FFFFFF), `fg` (#000021), `muted` (fg al 60 %), `line` (fg al 10 %),
`line-strong` (fg al 20 %), `primary` (#FF3333), `on-primary` (#FFFFFF),
`on-primary-soft` (#EAEFF4), `accent` (#8100CC), `danger` (#FF3333) y
`highlight` (#F2D80A). Se usan como clases de Tailwind (`bg-surface`,
`text-muted`, `border-line`, `text-fg/70`...). El blanco de `surface`,
`surface-raised` y `on-primary` es el valor de esos tokens. Los valores del
modo oscuro están en el mismo archivo, apagados hasta que se active.
- Ningún componente nuevo escribe colores a mano; se usan los tokens.
- Única excepción a la paleta, con permiso expreso de Juan: el token `acierto`
  (verde #00D664) con `on-acierto` (texto azul casi negro), solo para el feedback de acierto del reto diario
  (`components/challenges/daily/`; el fallo usa el `danger` de la marca) y para el color «Verde de acierto» de los
  títulos de las medallas (por defecto, «Gran»).
- Las cartas, sus marcos, los íconos de género y rasgo, los colores de rareza,
  el foil, la apertura del sobre y el detalle oscuro siguen con sus colores
  propios (`--marca-*` o los que ya tienen); /admin también, por ahora.

## Menú del admin
El menú de `/admin` está agrupado: Inicio, Colección, Arcade, Mercado,
Entregas, Comunidad y Sitio. Las rutas, el menú, las pestañas, las tarjetas de
Inicio y las redirecciones salen de una sola lista, `lib/admin/routes.ts`:
ninguna ruta del admin se escribe a mano en otro sitio. Toda pantalla nueva del
admin se agrega a esa lista, en un grupo; si no encaja en ninguno, pregunta.
Pestañas: `AdminTabs`. Secciones plegables: `CollapsibleSection`. Grupos de
campos: `FieldGroup`. Botones: `SubmitButton` y `SecondaryButton`; lo que
guarda dice «Guardar» y «Aplicar» es solo para acciones en masa. Toda pantalla
que lea con la service_role comprueba el rol ella misma.

## Medidas de impresión
Carta final 63 x 88 mm. Bloque imprimible 63 x 176 mm: frente abajo en
orientación normal, dorso arriba rotado 180 grados, unidos por el borde
superior del frente. Se dobla por esa línea.

## Estado del proyecto
Al terminar cualquier tarea, actualiza ESTADO.md con lo que cambió.

## Entorno de pruebas y flujo de trabajo
- Toda función nueva de Postgres que dependa de la hora usa `game_now()`,
  nunca `now()`. `game_now()` devuelve `now()` exacto en producción y solo se
  desplaza en el proyecto de Pruebas (ver el reloj de pruebas en
  /admin/sitio/ajustes, visible únicamente con `NEXT_PUBLIC_APP_ENV=test`).
- Nunca se corrige nada a mano en el SQL Editor de Pruebas: una corrección es
  una migración nueva, igual que en producción. Los datos de ejemplo salen de
  `supabase/seed-pruebas.sql`, que solo se corre en Pruebas.
- Cada pieza de trabajo va en su propia rama. Después de probar una pieza,
  recuérdale SIEMPRE al usuario hacer commit local (sin push) y correr la
  consulta de huella del esquema en los dos SQL Editors (Pruebas y
  producción). Nunca hagas push sin que el usuario lo pida.
- Ninguna URL ni clave de Supabase va escrita en el código: salen siempre de
  variables de entorno (`NEXT_PUBLIC_SUPABASE_URL`,
  `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`), para que la
  vista previa de Vercel pueda apuntar a Pruebas.
