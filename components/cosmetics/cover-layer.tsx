// El cover de la skin equipada: una capa decorativa transparente del mismo tamaño y proporción que la carta (5:7). Va
// DENTRO de la cara frontal de la carta, por encima del marco oficial y de la capa de la carta (CardArtOverlay): gira
// con ella, la recortan sus esquinas redondeadas y queda dentro del borde de rareza. No recibe toques y no cambia el
// tamaño de la carta. Sin cover no dibuja nada.
export function CoverLayer({ coverUrl }: { coverUrl: string | null }) {
  if (!coverUrl) return null;
  return (
    // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics, a su tamaño
    <img
      src={coverUrl}
      alt=""
      aria-hidden="true"
      draggable={false}
      data-cosmetic-cover=""
      className="pointer-events-none absolute inset-0 h-full w-full select-none object-fill"
    />
  );
}
