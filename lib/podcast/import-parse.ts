// Lee y valida los CSV de episodios y de frases del podcast. Solo revisa el
// formato de cada fila (notas, fechas, obra vacía...) y deja los errores con su
// número de fila. El cruce con lo que ya está guardado (¿nuevo o existente?, ¿la
// obra existe?) lo hacen las funciones de Postgres.

import { parseCsv } from "../utils/csv-parse.ts";

export const MAX_ROWS = 5000;
export const MAX_FILE_BYTES = 2 * 1024 * 1024;
export const MAX_QUOTE_CHARS = 280;

export type RowError = { row: number; message: string };

// Lo que se manda a admin_import_podcast_episodes (las claves son las que lee la función).
export type EpisodeInputRow = {
  row: number;
  episode_number: number | null;
  work_title: string;
  air_date: string | null; // AAAA-MM-DD
  season_label: string | null;
  juan_score: string | null; // "7.5"
  diego_score: string | null;
  podcast_score: string | null;
  genre: string | null;
  trait: string | null;
};

export type QuoteInputRow = {
  row: number;
  // Opcionales: si vienen, el episodio también tiene que coincidir en esto.
  episode_number: number | null;
  season_label: string | null;
  work_title: string;
  speaker: "juan" | "diego";
  quote_text: string;
};

export type ParsedImport<T> = {
  rows: T[];
  errors: RowError[];
  ignoredColumns: string[];
  // Texto en español si el archivo entero no sirve (falta una columna, está vacío...).
  fatal: string | null;
};

// Plantillas: solo el encabezado. La fila de ejemplo se muestra en pantalla.
export const EPISODE_HEADERS = [
  "episodio",
  "obra",
  "fecha",
  "temporada",
  "nota_juan",
  "nota_diego",
  "nota_podcast",
  "genero",
  "rasgo",
];
export const EPISODE_EXAMPLE = [
  "12",
  "Matrix",
  "2024-05-01",
  "Temporada 2",
  "8,5",
  "7",
  "7,5",
  "Ciencia ficción",
  "Rápido",
];
export const QUOTE_HEADERS = ["episodio", "temporada", "obra", "quien", "frase"];
export const QUOTE_EXAMPLE = ["12", "Temporada 2", "Matrix", "juan", "Esa película cambió mi manera de ver las cosas."];

// «Género» -> "genero", «Nota Juan» -> "nota_juan".
function normalizeHeader(h: string): string {
  return h
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .trim()
    .toLowerCase()
    .replace(/[\s\-.]+/g, "_")
    .replace(/^_+|_+$/g, "");
}

type FieldAliases<K extends string> = Record<K, string[]>;

const EPISODE_ALIASES: FieldAliases<
  "episode" | "work" | "date" | "season" | "juan" | "diego" | "podcast" | "genre" | "trait"
> = {
  episode: ["episodio", "numero", "numero_episodio", "numero_de_episodio", "n_episodio", "episode_number"],
  work: ["obra", "titulo", "titulo_de_la_obra", "work_title"],
  date: ["fecha", "fecha_emision", "fecha_de_emision", "air_date"],
  season: ["temporada", "season_label"],
  juan: ["nota_juan", "juan", "juan_score"],
  diego: ["nota_diego", "diego", "diego_score"],
  podcast: ["nota_podcast", "nota_del_podcast", "podcast", "podcast_score"],
  genre: ["genero", "genre"],
  trait: ["rasgo", "trait"],
};

const QUOTE_ALIASES: FieldAliases<"episode" | "season" | "work" | "speaker" | "quote"> = {
  episode: ["episodio", "numero", "numero_episodio", "numero_de_episodio", "n_episodio", "episode_number"],
  season: ["temporada", "season_label"],
  work: ["obra", "titulo", "titulo_de_la_obra", "work_title"],
  speaker: ["quien", "hablante", "host", "dicho_por", "speaker"],
  quote: ["frase", "cita", "quote", "quote_text"],
};

// Para cada campo, en qué columna del archivo está; y qué columnas sobran.
function mapColumns<K extends string>(
  headers: string[],
  aliases: FieldAliases<K>,
): { index: Partial<Record<K, number>>; ignored: string[] } {
  const index: Partial<Record<K, number>> = {};
  const ignored: string[] = [];
  headers.forEach((raw, i) => {
    const h = normalizeHeader(raw);
    const field = (Object.keys(aliases) as K[]).find((k) => aliases[k].includes(h));
    if (field && index[field] === undefined) index[field] = i;
    else if (raw.trim() !== "") ignored.push(raw.trim());
  });
  return { index, ignored };
}

const cell = (cells: string[], i: number | undefined): string => (i === undefined ? "" : (cells[i] ?? "").trim());

// ---------------------------------------------------------------------------
// Fechas: AAAA-MM-DD o DD/MM/AAAA (también D/M/AAAA). Devuelve AAAA-MM-DD o null.
// ---------------------------------------------------------------------------
export function parseDateCell(value: string): string | null {
  let y: number, m: number, d: number;
  let match = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(value);
  if (match) {
    y = Number(match[1]);
    m = Number(match[2]);
    d = Number(match[3]);
  } else if ((match = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/.exec(value))) {
    d = Number(match[1]);
    m = Number(match[2]);
    y = Number(match[3]);
  } else {
    return null;
  }
  const date = new Date(Date.UTC(y, m - 1, d));
  if (date.getUTCFullYear() !== y || date.getUTCMonth() !== m - 1 || date.getUTCDate() !== d) return null;
  if (y < 1900) return null;
  return `${String(y).padStart(4, "0")}-${String(m).padStart(2, "0")}-${String(d).padStart(2, "0")}`;
}

// ---------------------------------------------------------------------------
// Notas: de 0 a 10, un decimal, con punto o con coma. Devuelve "7.5" o un error.
// ---------------------------------------------------------------------------
export function parseScoreCell(value: string, who: string): { value: string } | { error: string } {
  const m = /^(\d+)(?:[.,](\d+))?$/.exec(value);
  if (!m) {
    return { error: `La nota de ${who} «${value}» no es un número. Usa un número de 0 a 10, por ejemplo 7,5.` };
  }
  const int = Number(m[1]);
  const dec = (m[2] ?? "").replace(/0+$/, "");
  if (dec.length > 1) {
    return { error: `La nota de ${who} «${value}» tiene más de un decimal. Usa uno solo, por ejemplo 7,5.` };
  }
  const n = Number(`${int}.${dec || "0"}`);
  if (n < 0 || n > 10) {
    return { error: `La nota de ${who} «${value}» está fuera de 0 a 10.` };
  }
  return { value: `${int}.${dec || "0"}` };
}

function tooManyColumns(extra: number, expected: number): string {
  return `La fila tiene ${extra} ${extra === 1 ? "columna" : "columnas"} de más (el encabezado tiene ${expected}). Si una nota o una frase lleva coma, ponla entre comillas o usa punto y coma como separador.`;
}

function readTable(text: string) {
  const parsed = parseCsv(text);
  if (parsed.error) return { fatal: parsed.error as string | null, header: null, body: [] as typeof parsed.records };
  if (parsed.records.length === 0) {
    return { fatal: "El archivo está vacío." as string | null, header: null, body: [] as typeof parsed.records };
  }
  const [header, ...body] = parsed.records;
  if (body.length === 0) {
    return { fatal: "El archivo solo tiene el encabezado: falta al menos una fila de datos." as string | null, header, body };
  }
  if (body.length > MAX_ROWS) {
    return {
      fatal: `El archivo tiene ${body.length.toLocaleString("es-CO")} filas y el máximo es ${MAX_ROWS.toLocaleString("es-CO")}. Divídelo en varios archivos.` as string | null,
      header,
      body,
    };
  }
  return { fatal: null as string | null, header, body };
}

// ---------------------------------------------------------------------------
// Episodios
// ---------------------------------------------------------------------------
export function parseEpisodesCsv(text: string): ParsedImport<EpisodeInputRow> {
  const empty = (fatal: string): ParsedImport<EpisodeInputRow> => ({ rows: [], errors: [], ignoredColumns: [], fatal });
  const { fatal, header, body } = readTable(text);
  if (fatal || !header) return empty(fatal ?? "El archivo está vacío.");

  const { index, ignored } = mapColumns(header.cells, EPISODE_ALIASES);
  if (index.work === undefined) {
    return empty("Falta la columna «obra» en el encabezado. Descarga la plantilla para ver cómo se llaman las columnas.");
  }

  const rows: EpisodeInputRow[] = [];
  const errors: RowError[] = [];
  for (const rec of body) {
    const problems: string[] = [];
    const extra = rec.cells.slice(header.cells.length).filter((c) => c.trim() !== "").length;
    if (extra > 0) problems.push(tooManyColumns(extra, header.cells.length));

    const work = cell(rec.cells, index.work).replace(/\s+/g, " ");
    if (work === "") problems.push("La obra está vacía.");

    let episode: number | null = null;
    const rawEpisode = cell(rec.cells, index.episode);
    if (rawEpisode !== "") {
      if (/^\d+$/.test(rawEpisode) && Number(rawEpisode) >= 1 && Number(rawEpisode) <= 100000) episode = Number(rawEpisode);
      else problems.push(`El número de episodio «${rawEpisode}» no sirve: tiene que ser un entero de 1 en adelante.`);
    }

    let date: string | null = null;
    const rawDate = cell(rec.cells, index.date);
    if (rawDate !== "") {
      date = parseDateCell(rawDate);
      if (date === null) problems.push(`La fecha «${rawDate}» no se entiende. Usa AAAA-MM-DD o DD/MM/AAAA.`);
    }

    const scores: Record<"juan" | "diego" | "podcast", string | null> = { juan: null, diego: null, podcast: null };
    const who = { juan: "Juan", diego: "Diego", podcast: "el podcast" } as const;
    for (const key of ["juan", "diego", "podcast"] as const) {
      const raw = cell(rec.cells, index[key]);
      if (raw === "") continue;
      const result = parseScoreCell(raw, who[key]);
      if ("error" in result) problems.push(result.error);
      else scores[key] = result.value;
    }

    if (problems.length > 0) {
      for (const message of problems) errors.push({ row: rec.row, message });
      continue;
    }
    rows.push({
      row: rec.row,
      episode_number: episode,
      work_title: work,
      air_date: date,
      season_label: cell(rec.cells, index.season) || null,
      juan_score: scores.juan,
      diego_score: scores.diego,
      podcast_score: scores.podcast,
      genre: cell(rec.cells, index.genre) || null,
      trait: cell(rec.cells, index.trait) || null,
    });
  }
  return { rows, errors, ignoredColumns: ignored, fatal: null };
}

// ---------------------------------------------------------------------------
// Frases
// ---------------------------------------------------------------------------
export function parseQuotesCsv(text: string): ParsedImport<QuoteInputRow> {
  const empty = (fatal: string): ParsedImport<QuoteInputRow> => ({ rows: [], errors: [], ignoredColumns: [], fatal });
  const { fatal, header, body } = readTable(text);
  if (fatal || !header) return empty(fatal ?? "El archivo está vacío.");

  const { index, ignored } = mapColumns(header.cells, QUOTE_ALIASES);
  const missing = (
    [
      ["work", "obra"],
      ["speaker", "quien"],
      ["quote", "frase"],
    ] as const
  )
    .filter(([k]) => index[k] === undefined)
    .map(([, name]) => `«${name}»`);
  if (missing.length > 0) {
    return empty(
      `Falta ${missing.length === 1 ? "la columna" : "las columnas"} ${missing.join(", ")} en el encabezado. Descarga la plantilla para ver cómo se llaman.`,
    );
  }

  const rows: QuoteInputRow[] = [];
  const errors: RowError[] = [];
  for (const rec of body) {
    const problems: string[] = [];
    const extra = rec.cells.slice(header.cells.length).filter((c) => c.trim() !== "").length;
    if (extra > 0) problems.push(tooManyColumns(extra, header.cells.length));

    const work = cell(rec.cells, index.work).replace(/\s+/g, " ");

    let episode: number | null = null;
    const rawEpisode = cell(rec.cells, index.episode);
    if (rawEpisode !== "") {
      if (/^\d+$/.test(rawEpisode) && Number(rawEpisode) >= 1 && Number(rawEpisode) <= 100000) episode = Number(rawEpisode);
      else problems.push(`El número de episodio «${rawEpisode}» no sirve: tiene que ser un entero de 1 en adelante.`);
    }
    const season = cell(rec.cells, index.season).replace(/\s+/g, " ") || null;
    // La obra puede ir vacía si la fila trae el número de episodio: la frase se enlaza sola
    // cuando ese episodio tiene una sola obra (y si tiene varias, la base dice «obra ambigua»).
    if (work === "" && episode === null) problems.push("Falta la obra: escríbela, o pon la temporada y el episodio.");

    const speaker = cell(rec.cells, index.speaker).toLowerCase();
    if (speaker !== "juan" && speaker !== "diego") {
      problems.push(
        speaker === "" ? "Falta quién dijo la frase: escribe juan o diego." : `«quien» dice «${cell(rec.cells, index.speaker)}»; tiene que ser juan o diego.`,
      );
    }

    const quote = cell(rec.cells, index.quote).replace(/\r\n?/g, "\n");
    const length = Array.from(quote).length;
    if (quote === "") problems.push("La frase está vacía.");
    else if (length > MAX_QUOTE_CHARS) problems.push(`La frase tiene ${length} caracteres y el máximo es ${MAX_QUOTE_CHARS}.`);

    if (problems.length > 0) {
      for (const message of problems) errors.push({ row: rec.row, message });
      continue;
    }
    rows.push({
      row: rec.row,
      episode_number: episode,
      season_label: season,
      work_title: work,
      speaker: speaker as "juan" | "diego",
      quote_text: quote,
    });
  }
  return { rows, errors, ignoredColumns: ignored, fatal: null };
}
