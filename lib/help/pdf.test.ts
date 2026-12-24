import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { GUIDE_PDF_MAX_BYTES, guidePdfError } from "./pdf.ts";

const bytes = (s: string) => new TextEncoder().encode(s);

describe("PDF de la guía", () => {
  it("acepta un PDF por su contenido", () => {
    assert.equal(guidePdfError(bytes("%PDF-1.7\n1 0 obj\nendobj\n%%EOF\n")), null);
  });

  it("rechaza otra cosa aunque se llame .pdf", () => {
    assert.equal(guidePdfError(bytes("<html>%%EOF</html>")), "El archivo no es un PDF válido.");
    assert.equal(guidePdfError(bytes("%PDF-1.7 cortado")), "El archivo no es un PDF válido.");
    assert.equal(guidePdfError(bytes("")), "El archivo no es un PDF válido.");
  });

  it("rechaza más de 4 MB con su peso", () => {
    const big = new Uint8Array(GUIDE_PDF_MAX_BYTES + 1024 * 1024);
    assert.equal(guidePdfError(big), "El PDF pesa 5,0 MB y el tope es 4 MB. Comprímelo y vuelve a subirlo.");
  });
});
