import test from "node:test";
import assert from "node:assert/strict";
import { parseDateCell, parseEpisodesCsv, parseQuotesCsv, parseScoreCell } from "./import-parse.ts";

// ----------------------------- frases -----------------------------

test("frases: frase con coma", () => {
  const r = parseQuotesCsv('obra,quien,frase\nMatrix,juan,"Hola, mundo"\n');
  assert.equal(r.fatal, null);
  assert.deepEqual(r.errors, []);
  assert.equal(r.rows[0].quote_text, "Hola, mundo");
  assert.equal(r.rows[0].speaker, "juan");
});

test("frases: frase con comillas", () => {
  const r = parseQuotesCsv('obra,quien,frase\nMatrix,DIEGO,"Dijo ""no"" y se fue"\n');
  assert.equal(r.rows[0].quote_text, 'Dijo "no" y se fue');
  assert.equal(r.rows[0].speaker, "diego");
});

test("frases: frase con salto de línea", () => {
  const r = parseQuotesCsv('obra,quien,frase\nMatrix,juan,"uno\r\ndos"\nOtra,diego,Chao\n');
  assert.equal(r.rows[0].quote_text, "uno\ndos");
  assert.deepEqual(r.rows.map((x) => x.row), [2, 3]);
});

test("frases: archivo con BOM", () => {
  const r = parseQuotesCsv("\uFEFFobra,quien,frase\nMatrix,juan,Hola\n");
  assert.equal(r.fatal, null);
  assert.equal(r.rows.length, 1);
});

test("frases: archivo con punto y coma", () => {
  const r = parseQuotesCsv("obra;quien;frase\nMatrix;juan;Hola, mundo\n");
  assert.equal(r.fatal, null);
  assert.equal(r.rows[0].quote_text, "Hola, mundo");
});

test("frases: errores con su número de fila", () => {
  const r = parseQuotesCsv(
    ["obra,quien,frase", "Matrix,juan,Hola", ",juan,sin obra", "Matrix,ana,otro", "Matrix,juan,", `Matrix,juan,${"x".repeat(281)}`].join("\n"),
  );
  assert.equal(r.rows.length, 1);
  assert.deepEqual(r.errors.map((e) => e.row), [3, 4, 5, 6]);
  assert.match(r.errors[0].message, /Falta la obra/);
  assert.match(r.errors[1].message, /juan o diego/);
  assert.match(r.errors[3].message, /281 caracteres/);
});

test("frases: la obra puede ir vacía si la fila trae el episodio (con o sin temporada)", () => {
  const r = parseQuotesCsv(
    ["episodio,temporada,obra,quien,frase", "14,Temporada 2,,juan,Sin obra", "14,,,diego,Solo episodio", ",Temporada 2,,juan,Solo temporada", ",,,juan,Nada"].join("\n"),
  );
  assert.equal(r.rows.length, 2);
  assert.deepEqual(r.rows.map((x) => [x.work_title, x.episode_number, x.season_label]), [["", 14, "Temporada 2"], ["", 14, null]]);
  assert.deepEqual(r.errors.map((e) => e.row), [4, 5]);
  assert.match(r.errors[0].message, /Falta la obra/);
});

test("frases: con obra y episodio no cambia nada de siempre", () => {
  const r = parseQuotesCsv("episodio,temporada,obra,quien,frase\n14,Temporada 2,Scott Pilgrim (cómic),juan,Hola\n");
  assert.deepEqual(r.errors, []);
  assert.equal(r.rows[0].work_title, "Scott Pilgrim (cómic)");
});

test("frases: 280 caracteres cabe", () => {
  const r = parseQuotesCsv(`obra,quien,frase\nM,juan,${"x".repeat(280)}\n`);
  assert.equal(r.errors.length, 0);
});

test("frases: los caracteres se cuentan como los cuenta Postgres (emoji = 1)", () => {
  const r = parseQuotesCsv(`obra,quien,frase\nM,juan,${"😀".repeat(280)}\n`);
  assert.equal(r.errors.length, 0);
});

test("frases: temporada y episodio son opcionales (el archivo viejo de tres columnas sigue sirviendo)", () => {
  const r = parseQuotesCsv("obra,quien,frase\nMatrix,juan,Hola\n");
  assert.equal(r.fatal, null);
  assert.equal(r.rows[0].episode_number, null);
  assert.equal(r.rows[0].season_label, null);
});

test("frases: la plantilla nueva (episodio, temporada, obra, quien, frase)", () => {
  const r = parseQuotesCsv("episodio,temporada,obra,quien,frase\n12,Temporada 2,Matrix,juan,\"Hola, mundo\"\n,,Alien,diego,Chao\n");
  assert.equal(r.fatal, null);
  assert.deepEqual(r.errors, []);
  assert.deepEqual(r.rows[0], {
    row: 2,
    episode_number: 12,
    season_label: "Temporada 2",
    work_title: "Matrix",
    speaker: "juan",
    quote_text: "Hola, mundo",
  });
  assert.equal(r.rows[1].episode_number, null);
  assert.equal(r.rows[1].season_label, null);
});

test("frases: con punto y coma y las columnas en otro orden", () => {
  const r = parseQuotesCsv("frase;quien;obra;temporada;episodio\nHola;juan;Matrix;T1;3\n");
  assert.equal(r.fatal, null);
  assert.equal(r.rows[0].season_label, "T1");
  assert.equal(r.rows[0].episode_number, 3);
});

test("frases: episodio que no es un entero positivo", () => {
  const r = parseQuotesCsv("episodio,obra,quien,frase\n0,A,juan,x\nuno,A,juan,x\n2.5,A,juan,x\n3,A,juan,x\n");
  assert.deepEqual(r.errors.map((e) => e.row), [2, 3, 4]);
  assert.equal(r.rows[0].episode_number, 3);
});

test("frases: falta una columna", () => {
  const r = parseQuotesCsv("obra,frase\nMatrix,Hola\n");
  assert.match(r.fatal ?? "", /«quien»/);
});

test("frases: encabezados con tilde, mayúsculas y otro nombre", () => {
  const r = parseQuotesCsv("Título,Hablante,Cita\nMatrix,juan,Hola\n");
  assert.equal(r.fatal, null);
  assert.equal(r.rows.length, 1);
});

test("frases: comillas sin cerrar", () => {
  const r = parseQuotesCsv('obra,quien,frase\nMatrix,juan,"sin cerrar\n');
  assert.match(r.fatal ?? "", /comillas/);
});

test("frases: archivo vacío o solo encabezado", () => {
  assert.match(parseQuotesCsv("").fatal ?? "", /vacío/);
  assert.match(parseQuotesCsv("obra,quien,frase\n").fatal ?? "", /encabezado/);
});

test("frases: una coma sin comillas deja columnas de más y se avisa", () => {
  const r = parseQuotesCsv("obra,quien,frase\nMatrix,juan,Hola, mundo\n");
  assert.equal(r.rows.length, 0);
  assert.match(r.errors[0].message, /entre comillas/);
});

// ----------------------------- notas y fechas -----------------------------

test("notas: coma decimal y punto decimal", () => {
  assert.deepEqual(parseScoreCell("7,5", "Juan"), { value: "7.5" });
  assert.deepEqual(parseScoreCell("7.5", "Juan"), { value: "7.5" });
  assert.deepEqual(parseScoreCell("8", "Juan"), { value: "8.0" });
  assert.deepEqual(parseScoreCell("7,50", "Juan"), { value: "7.5" });
  assert.deepEqual(parseScoreCell("10", "Juan"), { value: "10.0" });
  assert.deepEqual(parseScoreCell("0", "Juan"), { value: "0.0" });
  assert.deepEqual(parseScoreCell("10,0", "Juan"), { value: "10.0" });
});

test("notas: fuera de rango, más de un decimal y texto", () => {
  assert.match((parseScoreCell("10,5", "Juan") as { error: string }).error, /fuera de 0 a 10/);
  assert.match((parseScoreCell("11", "Juan") as { error: string }).error, /fuera de 0 a 10/);
  assert.match((parseScoreCell("7,55", "Juan") as { error: string }).error, /más de un decimal/);
  assert.match((parseScoreCell("-1", "Juan") as { error: string }).error, /no es un número/);
  assert.match((parseScoreCell("ocho", "Juan") as { error: string }).error, /no es un número/);
  assert.match((parseScoreCell("1.000,5", "Juan") as { error: string }).error, /no es un número/);
});

test("fechas: AAAA-MM-DD y DD/MM/AAAA", () => {
  assert.equal(parseDateCell("2024-05-01"), "2024-05-01");
  assert.equal(parseDateCell("01/05/2024"), "2024-05-01");
  assert.equal(parseDateCell("1/5/2024"), "2024-05-01");
  assert.equal(parseDateCell("29/02/2024"), "2024-02-29");
});

test("fechas: las que no existen o no se entienden", () => {
  assert.equal(parseDateCell("31/02/2024"), null);
  assert.equal(parseDateCell("2023-02-29"), null);
  assert.equal(parseDateCell("2024-13-01"), null);
  assert.equal(parseDateCell("mayo 2024"), null);
  assert.equal(parseDateCell("05/01/24"), null);
  assert.equal(parseDateCell(""), null);
});

// ----------------------------- episodios -----------------------------

test("episodios: archivo con punto y coma y coma decimal", () => {
  const r = parseEpisodesCsv("episodio;obra;fecha;nota_juan;nota_diego;nota_podcast;genero;rasgo\n12;Matrix;01/05/2024;8,5;7;7,5;Ciencia ficción;Rápido\n");
  assert.equal(r.fatal, null);
  assert.deepEqual(r.errors, []);
  assert.deepEqual(r.rows[0], {
    row: 2,
    episode_number: 12,
    work_title: "Matrix",
    air_date: "2024-05-01",
    season_label: null,
    juan_score: "8.5",
    diego_score: "7.0",
    podcast_score: "7.5",
    genre: "Ciencia ficción",
    trait: "Rápido",
  });
});

test("episodios: con BOM, comas y notas con coma entre comillas", () => {
  const r = parseEpisodesCsv('\uFEFFepisodio,obra,nota_juan\n3,"Hola, Mundo","8,5"\n');
  assert.equal(r.fatal, null);
  assert.equal(r.rows[0].work_title, "Hola, Mundo");
  assert.equal(r.rows[0].juan_score, "8.5");
});

test("episodios: errores por fila (nota, fecha y obra vacía)", () => {
  const r = parseEpisodesCsv(
    ["obra,fecha,nota_juan,nota_diego", "A,2024-05-01,8,7", ",2024-05-01,8,7", "B,31/02/2024,8,7", "C,2024-05-01,11,7", "D,2024-05-01,8,7,55"].join("\n"),
  );
  assert.deepEqual(r.rows.map((x) => x.work_title), ["A"]);
  assert.deepEqual(r.errors.map((e) => e.row), [3, 4, 5, 6]);
  assert.match(r.errors[0].message, /obra está vacía/);
  assert.match(r.errors[1].message, /fecha/);
  assert.match(r.errors[2].message, /fuera de 0 a 10/);
});

test("episodios: una fila con varios problemas los lista todos", () => {
  const r = parseEpisodesCsv("obra,fecha,nota_juan\n,mal,99\n");
  assert.equal(r.errors.length, 3);
  assert.ok(r.errors.every((e) => e.row === 2));
});

test("episodios: obra con espacios de más se limpia; celdas vacías quedan en null", () => {
  const r = parseEpisodesCsv("obra,episodio,temporada\n  Los   Simpson ,,\n");
  assert.equal(r.rows[0].work_title, "Los Simpson");
  assert.equal(r.rows[0].episode_number, null);
  assert.equal(r.rows[0].season_label, null);
});

test("episodios: número de episodio inválido", () => {
  const r = parseEpisodesCsv("obra,episodio\nA,0\nB,x\nC,12\n");
  assert.deepEqual(r.errors.map((e) => e.row), [2, 3]);
  assert.equal(r.rows[0].episode_number, 12);
});

test("episodios: columnas que no se reconocen se avisan", () => {
  const r = parseEpisodesCsv("obra,invitado,nota_juan\nMatrix,Ana,8\n");
  assert.deepEqual(r.ignoredColumns, ["invitado"]);
  assert.equal(r.rows.length, 1);
});

test("episodios: sin columna obra", () => {
  assert.match(parseEpisodesCsv("episodio,fecha\n1,2024-05-01\n").fatal ?? "", /«obra»/);
});

test("episodios: más de 5.000 filas", () => {
  const body = Array.from({ length: 5001 }, (_, i) => `Obra ${i}`).join("\n");
  assert.match(parseEpisodesCsv(`obra\n${body}`).fatal ?? "", /máximo/);
});

test("episodios: las filas en blanco no son error", () => {
  const r = parseEpisodesCsv("obra,nota_juan\nA,8\n\n,\nB,7\n");
  assert.deepEqual(r.errors, []);
  assert.deepEqual(r.rows.map((x) => x.row), [2, 5]);
});
