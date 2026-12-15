// El símbolo de las cartas secretas marcadas a mano (2.19): ✦ (una estrella de cuatro puntas), en el rojo de la
// marca y sin círculo. Es el mismo ✦ que sale en la ficha «censurada» de una carta que no tienes. Va donde las
// variantes llevan su ❖ morado (VariantMark): sobre el borde de la carta, en la esquina de una fila o junto a un
// nombre. Está dibujado como imagen vectorial (no como letra) para que su centro sea exactamente el centro de su
// caja en cualquier aparato, y siempre con texto para lector de pantalla. Una variante ya es secreta y lleva su ❖:
// este símbolo es solo para las secretas que NO son variantes.
export function SecretMark({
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
      aria-label="Carta secreta"
      viewBox="0 0 24 24"
      className={`inline-block shrink-0 text-primary ${sizeClass} ${className}`}
      fill="currentColor"
    >
      <title>Secreta</title>
      {/* Estrella de cuatro puntas con los lados curvados hacia adentro. */}
      <path d="M12 0.8C13.6 6.6 17.4 10.4 23.2 12C17.4 13.6 13.6 17.4 12 23.2C10.4 17.4 6.6 13.6 0.8 12C6.6 10.4 10.4 6.6 12 0.8Z" />
    </svg>
  );
}
