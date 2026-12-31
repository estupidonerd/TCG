// Tiñe una imagen con un color usando su transparencia (lo mismo que hace la máscara CSS en pantalla) y devuelve un
// PNG ya teñido. Solo navegador. El almacenamiento tiene que permitir leer la imagen (CORS): si no, falla.
import { imageLoaded } from "./image-loaded";
import { tintKey } from "./tint-jobs";

// Cada combinación se tiñe una sola vez y se reutiliza mientras la página siga abierta.
const cache = new Map<string, Promise<string>>();

export function tintImage(url: string, color: string): Promise<string> {
  const key = tintKey(url, color);
  let done = cache.get(key);
  if (!done) {
    done = draw(url, color);
    cache.set(key, done);
    // Un fallo no se guarda: al reintentar se vuelve a probar.
    done.catch(() => cache.delete(key));
  }
  return done;
}

async function draw(url: string, color: string): Promise<string> {
  const response = await fetch(url, { mode: "cors" });
  if (!response.ok) throw new Error("imagen no disponible");
  const objectUrl = URL.createObjectURL(await response.blob());
  try {
    const image = new Image();
    image.src = objectUrl;
    await imageLoaded(image);
    const canvas = document.createElement("canvas");
    canvas.width = image.naturalWidth;
    canvas.height = image.naturalHeight;
    const context = canvas.getContext("2d");
    if (!context || canvas.width === 0 || canvas.height === 0) throw new Error("no se pudo teñir");
    context.drawImage(image, 0, 0);
    context.globalCompositeOperation = "source-in";
    context.fillStyle = color;
    context.fillRect(0, 0, canvas.width, canvas.height);
    return canvas.toDataURL("image/png");
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}
