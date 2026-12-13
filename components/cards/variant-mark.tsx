// El símbolo de las cartas variante: ❖ (un rombo hecho de cuatro rombos), en el morado de la
// marca y sin círculo. Está dibujado como imagen vectorial y no como letra: así su centro es
// exactamente el centro de su caja en cualquier aparato (el carácter ❖ cambia de tipografía y de
// altura según el navegador) y se puede poner justo sobre el borde de una carta. Va sobre el
// borde de la carta, en la esquina de una fila o junto a un nombre, siempre con texto para lector
// de pantalla (las cartas y sus marcos siguen con colores propios).
export function VariantMark({
  className = "",
  size = "sm",
}: {
  className?: string;
  size?: "sm" | "md";
}) {
  const sizeClass = size === "md" ? "h-6 w-6" : "h-4 w-4";
  return (
    <svg
      role="img"
      aria-label="Carta variante"
      viewBox="0 0 24 24"
      className={`inline-block shrink-0 text-accent ${sizeClass} ${className}`}
      fill="currentColor"
    >
      <title>Variante</title>
      {/* Cuatro rombos (arriba, derecha, abajo, izquierda) con un hueco fino entre ellos. */}
      <polygon points="12,1.6 16.9,6.5 12,11.4 7.1,6.5" />
      <polygon points="17.5,7.1 22.4,12 17.5,16.9 12.6,12" />
      <polygon points="12,12.6 16.9,17.5 12,22.4 7.1,17.5" />
      <polygon points="6.5,7.1 11.4,12 6.5,16.9 1.6,12" />
    </svg>
  );
}
