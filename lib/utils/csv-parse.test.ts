import test from "node:test";
import assert from "node:assert/strict";
import { parseCsv } from "./csv-parse.ts";

const cells = (text: string) => parseCsv(text).records.map((r) => r.cells);

test("coma simple", () => {
  const p = parseCsv("obra,quien,frase\nMatrix,juan,Hola\n");
  assert.equal(p.delimiter, ",");
  assert.equal(p.error, null);
  assert.deepEqual(cells("obra,quien,frase\nMatrix,juan,Hola\n"), [
    ["obra", "quien", "frase"],
    ["Matrix", "juan", "Hola"],
  ]);
});

test("frase con coma entre comillas", () => {
  assert.deepEqual(cells('obra,quien,frase\nMatrix,juan,"Hola, mundo"\n')[1], ["Matrix", "juan", "Hola, mundo"]);
});

test("frase con comillas dobles escapadas", () => {
  assert.deepEqual(cells('obra,quien,frase\nMatrix,diego,"Dijo ""cállate"" y se fue"\n')[1], [
    "Matrix",
    "diego",
    'Dijo "cállate" y se fue',
  ]);
});

test("frase con salto de línea dentro del campo", () => {
  const p = parseCsv('obra,quien,frase\nMatrix,juan,"Primera línea\nsegunda línea"\nOtra,diego,Chao\n');
  assert.deepEqual(p.records[1].cells, ["Matrix", "juan", "Primera línea\nsegunda línea"]);
  // Una celda con saltos de línea sigue siendo UNA fila: así la cuenta una hoja de cálculo.
  assert.deepEqual(p.records.map((r) => r.row), [1, 2, 3]);
});

test("salto de línea estilo Windows dentro del campo y entre filas", () => {
  const p = parseCsv('a,b\r\n1,"x\r\ny"\r\n2,z\r\n');
  assert.deepEqual(p.records.map((r) => r.cells), [["a", "b"], ["1", "x\r\ny"], ["2", "z"]]);
});

test("archivo con BOM al inicio", () => {
  const p = parseCsv("﻿obra,quien,frase\nMatrix,juan,Hola\n");
  assert.equal(p.records[0].cells[0], "obra");
  assert.equal(p.error, null);
});

test("archivo con punto y coma", () => {
  const p = parseCsv("episodio;obra;nota_juan\n12;Matrix;7,5\n");
  assert.equal(p.delimiter, ";");
  assert.deepEqual(p.records[1].cells, ["12", "Matrix", "7,5"]);
});

test("punto y coma con comas dentro de los campos", () => {
  const p = parseCsv('obra;quien;frase\nMatrix;juan;Hola, mundo; adiós\n'.replace("Hola, mundo; adiós", '"Hola, mundo; adiós"'));
  assert.equal(p.delimiter, ";");
  assert.deepEqual(p.records[1].cells, ["Matrix", "juan", "Hola, mundo; adiós"]);
});

test("coma como separador aunque la frase tenga punto y coma entre comillas", () => {
  const p = parseCsv('obra,quien,frase\nMatrix,juan,"uno; dos; tres"\n');
  assert.equal(p.delimiter, ",");
  assert.equal(p.records[1].cells[2], "uno; dos; tres");
});

test("BOM y punto y coma juntos", () => {
  const p = parseCsv("﻿obra;quien;frase\nMatrix;juan;Hola\n");
  assert.equal(p.delimiter, ";");
  assert.deepEqual(p.records[0].cells, ["obra", "quien", "frase"]);
});

test("las líneas en blanco no generan registro pero sí cuentan en la numeración", () => {
  const p = parseCsv("a,b\n\n1,2\n\n\n3,4");
  assert.deepEqual(p.records.map((r) => [r.row, r.cells]), [
    [1, ["a", "b"]],
    [3, ["1", "2"]],
    [6, ["3", "4"]],
  ]);
});

test("sin salto de línea al final", () => {
  assert.deepEqual(cells("a,b\n1,2"), [["a", "b"], ["1", "2"]]);
});

test("campos vacíos se conservan", () => {
  assert.deepEqual(cells("a,b,c\n1,,3\n,,\n"), [["a", "b", "c"], ["1", "", "3"]]);
});

test("una fila de solo separadores (como la deja Excel) se descarta pero cuenta en la numeración", () => {
  const p = parseCsv("a,b\n,\n1,2");
  assert.deepEqual(p.records.map((r) => r.row), [1, 3]);
});

test("comillas sin cerrar: error claro con la fila donde empiezan", () => {
  const p = parseCsv('a,b\n1,"sin cerrar\n2,3\n');
  assert.match(p.error ?? "", /fila 2/);
  assert.equal(p.records.length, 0);
});

test("campo entre comillas vacío", () => {
  assert.deepEqual(cells('a,b\n"",x\n'), [["a", "b"], ["", "x"]]);
});

test("espacios dentro de comillas se conservan", () => {
  assert.equal(cells('a\n"  hola  "\n')[1][0], "  hola  ");
});
