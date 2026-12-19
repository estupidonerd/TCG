import { test } from "node:test";
import assert from "node:assert/strict";
import { readImageSize } from "./image-size.ts";

const bytes = (...parts: (number | string | number[])[]): Uint8Array => {
  const out: number[] = [];
  for (const p of parts) {
    if (typeof p === "number") out.push(p);
    else if (typeof p === "string") for (const ch of p) out.push(ch.charCodeAt(0));
    else out.push(...p);
  }
  return new Uint8Array(out);
};
const be32 = (n: number) => [(n >>> 24) & 255, (n >>> 16) & 255, (n >>> 8) & 255, n & 255];
const le16 = (n: number) => [n & 255, (n >> 8) & 255];
const le24 = (n: number) => [n & 255, (n >> 8) & 255, (n >> 16) & 255];

test("PNG: lee el ancho y el alto del IHDR", () => {
  const png = bytes([137, 80, 78, 71, 13, 10, 26, 10], be32(13), "IHDR", be32(1200), be32(1600), [8, 6, 0, 0, 0]);
  assert.deepEqual(readImageSize(png), { format: "png", width: 1200, height: 1600 });
});

test("WebP VP8X (con transparencia)", () => {
  const webp = bytes("RIFF", be32(0), "WEBP", "VP8X", be32(10), [0x10, 0, 0, 0], le24(1199), le24(1599));
  assert.deepEqual(readImageSize(webp), { format: "webp", width: 1200, height: 1600 });
});

test("WebP VP8L (sin pérdida)", () => {
  const bits = ((999 & 0x3fff) | ((1399 & 0x3fff) << 14)) >>> 0;
  const webp = bytes("RIFF", be32(0), "WEBP", "VP8L", be32(5), 0x2f, [bits & 255, (bits >> 8) & 255, (bits >> 16) & 255, (bits >>> 24) & 255], new Array(8).fill(0));
  assert.deepEqual(readImageSize(webp), { format: "webp", width: 1000, height: 1400 });
});

test("WebP VP8 (con pérdida)", () => {
  const webp = bytes("RIFF", be32(0), "WEBP", "VP8 ", be32(10), [0, 0, 0], [0x9d, 0x01, 0x2a], le16(512), le16(512));
  assert.deepEqual(readImageSize(webp), { format: "webp", width: 512, height: 512 });
});

test("JPG: salta el APP0 y lee el SOF0", () => {
  const app0 = [0xff, 0xe0, 0x00, 0x10, 74, 70, 73, 70, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0];
  const sof = [0xff, 0xc0, 0x00, 0x11, 8, (1400 >> 8) & 255, 1400 & 255, (1000 >> 8) & 255, 1000 & 255, 3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1];
  const jpg = bytes([0xff, 0xd8], app0, sof, [0xff, 0xd9]);
  assert.deepEqual(readImageSize(jpg), { format: "jpeg", width: 1000, height: 1400 });
});

test("lo que no es una imagen reconocible da null", () => {
  assert.equal(readImageSize(new Uint8Array([1, 2, 3])), null);
  assert.equal(readImageSize(bytes("GIF89a", new Array(40).fill(0))), null);
  assert.equal(readImageSize(new Uint8Array(0)), null);
});
