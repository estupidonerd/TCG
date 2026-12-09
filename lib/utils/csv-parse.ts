// Lector de CSV sin dependencias (el proyecto solo sabía escribir CSV).
//
// - Quita el BOM del inicio (Excel lo pone al guardar «CSV UTF-8»).
// - Detecta el separador mirando el encabezado: punto y coma si hay más «;» que
//   «,» fuera de comillas; si no, coma.
// - Campos entre comillas: pueden llevar el separador, comillas dobles escapadas
//   ("") y saltos de línea.
// - Saltos de línea \r\n, \n o \r. Una línea vacía no genera registro, pero sí
//   cuenta para la numeración.
//
// `row` es el número de fila como lo ve quien abre el archivo en una hoja de
// cálculo: el encabezado es la fila 1 y los datos empiezan en la 2.

export type CsvRecord = { row: number; cells: string[] };

export type CsvParsed = {
  delimiter: "," | ";";
  records: CsvRecord[];
  // Texto en español si el archivo no se pudo leer (por ejemplo, comillas sin cerrar).
  error: string | null;
};

function detectDelimiter(text: string): "," | ";" {
  let commas = 0;
  let semicolons = 0;
  let inQuotes = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (ch === '"') {
      inQuotes = !inQuotes;
    } else if (!inQuotes) {
      if (ch === "\n" || ch === "\r") break;
      if (ch === ",") commas++;
      else if (ch === ";") semicolons++;
    }
  }
  return semicolons > commas ? ";" : ",";
}

export function parseCsv(input: string): CsvParsed {
  const text = input.charCodeAt(0) === 0xfeff ? input.slice(1) : input;
  const delimiter = detectDelimiter(text);

  const records: CsvRecord[] = [];
  let cells: string[] = [];
  let field = "";
  let inQuotes = false;
  let quotedField = false; // el campo actual empezó con comillas
  let row = 1;
  let quoteStartRow = 1;
  let pendingAny = false; // hay algo en el registro actual (para no perder la última fila sin salto de línea)

  const endField = () => {
    cells.push(field);
    field = "";
    quotedField = false;
  };
  const endRecord = () => {
    endField();
    // Una fila con todas las celdas vacías (por ejemplo «,,» que deja Excel) es una
    // fila en blanco.
    const blank = cells.every((c) => c.trim() === "");
    if (!blank) records.push({ row, cells });
    cells = [];
    pendingAny = false;
  };

  for (let i = 0; i < text.length; i++) {
    const ch = text[i];

    if (inQuotes) {
      if (ch === '"') {
        if (text[i + 1] === '"') {
          field += '"';
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field += ch;
      }
      continue;
    }

    if (ch === '"' && field === "" && !quotedField) {
      inQuotes = true;
      quotedField = true;
      quoteStartRow = row;
      pendingAny = true;
    } else if (ch === delimiter) {
      pendingAny = true;
      endField();
    } else if (ch === "\n" || ch === "\r") {
      if (ch === "\r" && text[i + 1] === "\n") i++;
      endRecord();
      // Las filas dentro de un campo con saltos de línea cuentan como UNA sola
      // fila del archivo, así que el contador solo avanza aquí.
      row++;
    } else {
      field += ch;
      pendingAny = true;
    }
  }

  if (inQuotes) {
    return {
      delimiter,
      records: [],
      error: `Hay unas comillas que se abren en la fila ${quoteStartRow} y no se cierran. Revisa que cada frase entre comillas termine con comillas.`,
    };
  }
  // Último registro sin salto de línea al final.
  if (field !== "" || cells.length > 0 || pendingAny) endRecord();

  return { delimiter, records, error: null };
}
