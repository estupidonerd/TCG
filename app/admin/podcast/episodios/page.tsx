import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { EPISODE_EXAMPLE, EPISODE_HEADERS } from "@/lib/podcast/import-parse";
import { applyEpisodesCsv, reviewEpisodesCsv } from "../actions";
import { ImportPanel } from "../import-panel";

export const metadata = { title: "Podcast · Importar episodios" };

export default async function ImportEpisodesPage() {
  await requireAdminOrRedirect();
  return (
    <ImportPanel
      intro="Sube un CSV con los episodios. Una obra de un episodio que ya existe se actualiza; si no existe, se crea."
      rules={[
        "Solo la columna «obra» es obligatoria. Las demás pueden ir vacías, y una celda vacía no borra lo que ya estaba guardado.",
        "Cada fila es una OBRA comentada en un episodio. Se reconoce por su temporada, su número de episodio y su obra («temporada», «episodio» y «obra»): la numeración puede reiniciarse en cada temporada, así que el mismo número puede repetirse en temporadas distintas. Sin número, se reconoce por la obra más la fecha.",
        "Si un episodio habla de varias obras, pon una fila por obra con el mismo número de episodio y títulos distintos (por ejemplo, Scott Pilgrim (cómic) y Scott Pilgrim (película)). Si comparten número pero sus fechas difieren, verás una advertencia: se guardan igual, pero revisa que sea el mismo episodio.",
        "Separador: coma o punto y coma. Las notas llevan coma o punto decimal, de 0 a 10 y con un solo decimal (7,5).",
        "Fechas: AAAA-MM-DD o DD/MM/AAAA. Guarda el archivo como CSV UTF-8.",
        "Si el nombre de la obra coincide con el de una sola carta, el episodio nuevo queda vinculado a ella.",
        "Máximo 5.000 filas y 2 MB por archivo.",
      ]}
      templateName="plantilla-episodios.csv"
      headers={EPISODE_HEADERS}
      example={EPISODE_EXAMPLE}
      review={reviewEpisodesCsv}
      apply={applyEpisodesCsv}
    />
  );
}
