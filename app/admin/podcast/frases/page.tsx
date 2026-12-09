import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { QUOTE_EXAMPLE, QUOTE_HEADERS } from "@/lib/podcast/import-parse";
import { applyQuotesCsv, reviewQuotesCsv } from "../actions";
import { ImportPanel } from "../import-panel";

export const metadata = { title: "Podcast · Importar frases" };

export default async function ImportQuotesPage() {
  await requireAdminOrRedirect();
  return (
    <ImportPanel
      intro="Sube un CSV con las frases. Cada frase se une a un episodio ya cargado, así que primero tienes que importar los episodios."
      rules={[
        "Columnas obligatorias: «obra», «quien» (juan o diego) y «frase». Opcionales: «episodio» y «temporada» (con los mismos nombres que en el CSV de episodios).",
        "El episodio se busca por la obra (sin importar mayúsculas ni espacios de más) y, si la fila trae temporada y/o episodio, también tienen que coincidir. Una sola coincidencia: se guarda. Ninguna: error «sin coincidencia». Varias: error «obra ambigua: agrega temporada y episodio».",
        "La frase puede tener hasta 280 caracteres. Si lleva comas, comillas o saltos de línea, ponla entre comillas.",
        "Una frase idéntica del mismo episodio no se repite: se omite.",
        "Separador: coma o punto y coma. Guarda el archivo como CSV UTF-8. Máximo 5.000 filas y 2 MB.",
      ]}
      templateName="plantilla-frases.csv"
      headers={QUOTE_HEADERS}
      example={QUOTE_EXAMPLE}
      review={reviewQuotesCsv}
      apply={applyQuotesCsv}
    />
  );
}
