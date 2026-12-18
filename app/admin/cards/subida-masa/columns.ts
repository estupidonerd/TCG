// Columnas de la tabla de subida en masa. En pantalla ancha cada fila es un grid con este mismo molde (también
// la barra "aplicar a todas" y los títulos), así todo queda alineado; en celular cada fila se apila como tarjeta.
// El orden es: miniatura, nombre, slug, expansión, rareza, género, rasgo, poder, puntaje, artista, fecha, orden,
// activa, Fandom, secreta, "Es variante de", acciones.
export const COLUMNS_CLASS =
  "lg:grid-cols-[88px_190px_170px_160px_120px_130px_130px_72px_84px_140px_150px_84px_64px_64px_64px_240px_130px]";

export const GRID_MIN_WIDTH_CLASS = "lg:min-w-[2210px]";

export const inputBase =
  "w-full rounded border bg-white px-2 py-1.5 text-sm text-marca-noche focus:border-marca-violeta focus:outline-none";

export const inputClass = (invalid: boolean) =>
  `${inputBase} ${invalid ? "border-marca-rojo" : "border-marca-noche/20"}`;
