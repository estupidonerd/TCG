import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { describeDevice } from "./device.ts";

const IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1";
const IPAD = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15";
const ANDROID = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36";
const TABLET = "Mozilla/5.0 (Linux; Android 13; SM-X700) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/26.0 Chrome/122.0.0.0 Safari/537.36";
const WINDOWS = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0";
const CHROME_IOS = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/131.0.6778.73 Mobile/15E148 Safari/604.1";

describe("dispositivo de un reporte", () => {
  it("navegador, sistema y tipo", () => {
    assert.equal(describeDevice(IPHONE, 5), "Safari 18 · iOS · celular (iPhone)");
    assert.equal(describeDevice(CHROME_IOS, 5), "Chrome 131 · iOS · celular (iPhone)");
    assert.equal(describeDevice(ANDROID, 5), "Chrome 131 · Android · celular");
    assert.equal(describeDevice(TABLET, 5), "Samsung Internet 26 · Android · tableta");
    assert.equal(describeDevice(WINDOWS, 0), "Edge 131 · Windows · computador");
  });

  it("un iPad se distingue de un Mac porque es táctil", () => {
    assert.equal(describeDevice(IPAD, 5), "Safari 18 · iPadOS · tableta (iPad)");
    assert.equal(describeDevice(IPAD, 0), "Safari 18 · macOS · computador");
  });

  it("no guarda el modelo ni el texto completo", () => {
    assert.ok(!describeDevice(TABLET, 5).includes("SM-X700"));
    assert.ok(describeDevice("x".repeat(2000)).length < 300);
  });
});
