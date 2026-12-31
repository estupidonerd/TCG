// Espera a que una imagen termine de cargar; falla si no se pudo. Se usa el evento de carga y no image.decode():
// decode() puede quedarse sin responder cuando el navegador no está pintando la página.
export function imageLoaded(image: HTMLImageElement): Promise<void> {
  return new Promise((resolve, reject) => {
    const check = () => (image.naturalWidth > 0 ? resolve() : reject(new Error("la imagen no cargó")));
    if (image.complete) {
      check();
      return;
    }
    image.addEventListener("load", check, { once: true });
    image.addEventListener("error", () => reject(new Error("la imagen no cargó")), { once: true });
  });
}
