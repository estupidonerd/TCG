"use client";

// Capa transparente que va encima de la ilustración en las vistas del jugador: el clic derecho, mantener
// presionado y «ver imagen» caen en ella y no en la <img>. No frena los toques: va DENTRO del mismo link o
// botón que ya tenía la carta, así que el clic sube hasta él.
//
// Es un componente aparte a propósito (no parte de CardArtOverlay): el admin y la hoja de Imprimir no la
// llevan, y las cartas sin plantilla (donde CardArtOverlay no dibuja nada) sí.
export function CardShield() {
  return (
    <span
      aria-hidden="true"
      data-card-shield
      className="card-no-save absolute inset-0"
      onContextMenu={(event) => event.preventDefault()}
    />
  );
}
