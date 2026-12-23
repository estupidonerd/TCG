// Los errores del admin de medallas que se muestran tal cual (son los mensajes de las funciones de la base); el resto,
// uno genérico para no soltar detalles internos.
const KNOWN = [
  "Faltan los datos de la medalla.",
  "El nombre es obligatorio y puede tener hasta 60 letras.",
  "La descripción puede tener hasta 300 letras.",
  "El ícono tiene que ser un archivo subido a la carpeta de medallas.",
  "Elige si la medalla es automática o manual.",
  "La regla de la medalla no es válida.",
  "Una de las cartas de la regla no existe.",
  "La carta de recompensa no existe.",
  "El orden tiene que ser un número entre 0 y 10000.",
  "Esa medalla no existe.",
  "Ese jugador no existe.",
  "Esa medalla está desactivada.",
  "Esa medalla es automática: no se otorga a mano.",
  "Esa medalla es automática: no se quita a mano.",
  "La nota puede tener hasta 300 letras.",
  "Ese jugador ya tiene esa medalla.",
  "Ese jugador no tiene esa medalla.",
  "No se pudo otorgar la medalla.",
  "Esa medalla se revisa sola: no hace falta volver a evaluarla.",
  "Esa medalla es un nivel de una familia: edítala desde su familia.",
  "Faltan los datos de la familia.",
  "Esa familia no existe.",
  "Ese tipo de regla no existe.",
  "Agrega al menos un nivel.",
  "Una familia puede tener hasta 100 niveles.",
  "Con ese tipo de regla la familia tiene un solo nivel.",
  "Faltan los datos de un nivel.",
  "Ese nivel no es de esta familia.",
  "Cada nivel necesita un número entero mayor que cero.",
  "Hay dos niveles con el mismo valor.",
  "Ese título no existe.",
  "Un título solo puede empezar una vez en la familia.",
  "Guardar no borra niveles: usa «Borrar nivel».",
  "Ese nivel no existe.",
  "Alguien tiene ese nivel: para borrarlo escribe su nombre tal como aparece.",
  "Esa carta no existe.",
  "Esa carta todavía es la recompensa de una medalla: quítasela primero.",
  "Esa familia está desactivada.",
  "Las medallas manuales no se revisan: se otorgan a mano.",
  "Faltan los datos del título.",
  "El nombre del título es obligatorio y puede tener hasta 30 letras.",
  "Ya hay un título con ese nombre.",
  "La marca tiene que ser un archivo subido a la carpeta de medallas.",
  "Elige un color de la lista.",
  "El color personalizado va como #RRGGBB.",
  "La intensidad va de 0 a 100.",
  "Ese título lo usa una familia: quítalo de sus niveles primero.",
  "«Sin título» no se puede borrar.",
];

// Este mensaje dice cuáles nombres se pasan: se muestra entero.
const WITH_DETAIL = "Hay un nombre de medalla que pasa de 60 letras";

export function adminMedalError(message: string | null | undefined, fallback = "No se pudo guardar. Intenta de nuevo."): string {
  const t = message ?? "";
  if (t.startsWith(WITH_DETAIL)) return t;
  return KNOWN.find((k) => t.includes(k)) ?? fallback;
}

export const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
