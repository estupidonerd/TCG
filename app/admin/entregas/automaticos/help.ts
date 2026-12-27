// Las ayudas de cada campo, juntas: qué significa y qué pasa si se deja vacío. Sirven también para el manual de
// administración.
export const HELP = {
  name: "Solo lo ves tú; aparece en la lista de reglas y de jugadores. No puede quedar vacío.",
  packType: "El sobre que llega. No puede quedar vacío. Los tipos archivados no se pueden elegir.",
  audience: "Quién recibe: todos los jugadores, los Patreons de un nivel o una lista de correos que pegas al guardar.",
  patronTier: "Solo les llega a quienes tengan exactamente este nivel. No se puede cambiar cuando la regla ya tiene jugadores.",
  extra: "Sobres de más solo para esa fecha de reparto, a quienes tengan este nivel. Después vuelve a 0 solo.",
  emails:
    "Uno por línea o separados por comas, espacios o punto y coma (máximo 500). Al guardar se crean sus programaciones. Si lo dejas vacío no se agrega a nadie. Borrar un correo de aquí no quita a quien ya está: eso se hace en Jugadores.",
  cadence: "Cada cuánto llega: un día fijo de cada mes o cada cierta cantidad de días.",
  day: "Del 1 al 28, o el último día del mes. Llega a las 00:00, hora de Bogotá.",
  every: "De 1 a 3650. Se cuenta desde que al jugador le empieza a corresponder. No puede quedar vacío.",
  quantity: "Cuántos sobres llegan en cada fecha (1 a 1000; en las de nivel de Patreon puede ser 0). Si lo dejas vacío, es 1.",
  max: "Tope de sobres sin abrir: al llegar al tope, los siguientes se pierden. Con «Sin límite» no hay tope; sin marcarla, no puede quedar vacío.",
  firstImmediately:
    "El primer sobre llega apenas se crea la programación (al guardar la regla o al registrarse una cuenta nueva). Si la regla empieza en el futuro, llega ese día. Sin marcar, llega en la primera fecha.",
  applyToExisting: "Marcada, también la reciben las cuentas que ya existen. Sin marcar, solo las que se registren después de crear la regla.",
  startsOn: "Desde qué día rige. Antes de esa fecha el jugador no ve nada de la regla. Si lo dejas vacío, rige ya.",
  isActive: "Apagada, deja de acumular y conserva lo guardado; al encenderla no se repone el tiempo apagado.",
  pickOneOfThree: "El sobre bueno trae una carta más que los otros.",
  sortOrder: "Posición en la lista de reglas (menor primero). Si lo dejas vacío, es 0.",
  editRule: "Editar una regla no cambia las programaciones que ya existen: para eso usa la pestaña Jugadores. En las de nivel de Patreon, la cantidad sí se les copia.",
  player: "Busca por nombre, código de jugador o correo y elige de la lista. No puede quedar vacío.",
  first: "Cuándo llega el primer sobre de esta programación.",
  firstDays: "De 1 a 3650 días contados desde ahora. No puede quedar vacío.",
  note: "Solo la ven los admins, el jugador no. Puede quedar vacía. Hasta 300 caracteres.",
  bulkEmails:
    "Pega los correos como quieras, también lo copiado de una hoja de cálculo (máximo 500). Se pasan a minúsculas y se quitan los repetidos. No puede quedar vacío.",
  existing:
    "Para quien ya tiene una programación de ese tipo de sobre. «Actualizar» le cambia cadencia, cantidad y máximo (no el primer sobre). «Omitir» la deja como está.",
  scope: "Sobre cuáles programaciones de los correos pegados actúan estos botones: todas o solo las de un tipo de sobre.",
  removed:
    "Programaciones que quitaste. Con «Devolver», cada una vuelve sin sobres guardados y con el primero en la siguiente fecha: quitar y devolver no regala sobres.",
  removedSearch: "Busca por nombre o código de jugador. Si lo dejas vacío, salen todos.",
} as const;
