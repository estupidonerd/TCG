// Qué se guarda con un reporte: navegador, sistema y tipo de dispositivo. Nunca el modelo exacto ni el texto completo que
// manda el navegador. Un iPhone dice «iPhone»; un iPad, «iPad».
export function describeDevice(userAgent: string, maxTouchPoints = 0): string {
  const ua = userAgent ?? "";
  // El orden importa: casi todos dicen también «Chrome» o «Safari».
  const browsers: [string, RegExp][] = [
    ["Edge", /(?:Edg|EdgiOS|EdgA)\/(\d+)/],
    ["Opera", /OPR\/(\d+)/],
    ["Samsung Internet", /SamsungBrowser\/(\d+)/],
    ["Instagram", /Instagram (\d+)/],
    ["Facebook", /FBAV\/(\d+)/],
    ["Chrome", /(?:Chrome|CriOS)\/(\d+)/],
    ["Firefox", /(?:Firefox|FxiOS)\/(\d+)/],
    ["Safari", /Version\/(\d+)[^ ]* .*Safari/],
  ];
  const found = browsers.map(([name, re]) => ({ name, match: re.exec(ua) })).find((b) => b.match);
  const browser = found?.match ? `${found.name} ${found.match[1]}` : "Otro navegador";

  // Desde iPadOS 13 un iPad se presenta como Mac: se distingue porque es táctil.
  const ipad = /iPad/.test(ua) || (/Macintosh/.test(ua) && maxTouchPoints > 1);
  let system = "Otro sistema";
  let device = "computador";
  if (/iPhone/.test(ua)) {
    system = "iOS";
    device = "celular (iPhone)";
  } else if (ipad) {
    system = "iPadOS";
    device = "tableta (iPad)";
  } else if (/Android/.test(ua)) {
    system = "Android";
    device = /Mobile/.test(ua) ? "celular" : "tableta";
  } else if (/Windows/.test(ua)) system = "Windows";
  else if (/CrOS/.test(ua)) system = "ChromeOS";
  else if (/Macintosh|Mac OS X/.test(ua)) system = "macOS";
  else if (/Linux/.test(ua)) system = "Linux";

  return `${browser} · ${system} · ${device}`;
}
