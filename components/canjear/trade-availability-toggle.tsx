"use client";

import { useState } from "react";
import { createClient } from "@/lib/supabase/client";

// Interruptor binario para el resultado del sobre: a diferencia del
// selector fino de /coleccion (0 a quantity-1), acá "on" = todos los
// duplicados públicos (quantity - 1) y "off" = todos privados (0).
export function TradeAvailabilityToggle({
  cardId,
  quantity,
  initialAvailable,
  onChange,
}: {
  cardId: string;
  quantity: number;
  initialAvailable: boolean;
  // Para quien necesite recordar el valor si el interruptor se desmonta (el panel del resumen de un sobre).
  onChange?: (available: boolean) => void;
}) {
  const [available, setAvailable] = useState(initialAvailable);
  const [pending, setPending] = useState(false);

  const toggle = async () => {
    const next = !available;
    const previous = available;
    setAvailable(next);
    onChange?.(next);
    setPending(true);
    const supabase = createClient();
    const { error } = await supabase.rpc("set_card_public_quantity", {
      p_card_id: cardId,
      p_public_quantity: next ? quantity - 1 : 0,
    });
    setPending(false);
    if (error) {
      setAvailable(previous);
      onChange?.(previous);
    }
  };

  return (
    <button
      type="button"
      onClick={toggle}
      disabled={pending}
      aria-pressed={available}
      aria-label="Disponible para intercambio"
      className={`relative h-6 w-11 shrink-0 touch-manipulation rounded-full transition-colors motion-reduce:transition-none disabled:opacity-50 ${
        available ? "bg-marca-violeta" : "bg-marca-noche/20"
      }`}
    >
      <span
        // left-0: la perilla se mide desde el borde izquierdo del carril. Sin él, su posición inicial dependía de cómo el
        // navegador centra el contenido de un <button> y la perilla se salía del carril.
        className={`absolute left-0 top-0.5 h-5 w-5 rounded-full bg-white shadow transition-transform motion-reduce:transition-none ${
          available ? "translate-x-5" : "translate-x-0.5"
        }`}
      />
    </button>
  );
}
