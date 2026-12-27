// Nombres de los campos de los formularios de Géneros y Rasgos de /admin/coleccion/diseno. Los usan los componentes y las
// pruebas; updateGenres, updateTraits y parseGenreFrame leen estos mismos nombres.
//
//   Géneros: icon_<id> (archivo), color_<id> (#rrggbb o vacío), frame_recolor_<id> (casilla: "on" solo si está
//            marcada) y frame_color_<id> (solo existe si la casilla está marcada).
//   Rasgos:  icon_<id> (archivo).

export const genreFields = (id: string) => ({
  icon: `icon_${id}`,
  color: `color_${id}`,
  frameRecolor: `frame_recolor_${id}`,
  frameColor: `frame_color_${id}`,
});

export const traitFields = (id: string) => ({
  icon: `icon_${id}`,
});
