import { fieldInputClass } from "@/components/admin/form-field";

// Qué pasa con un nivel puesto a mano cuando llega el siguiente CSV.
export function PinSelect({ pin, onChange }: { pin: boolean; onChange: (pin: boolean) => void }) {
  return (
    <select value={pin ? "pin" : "csv"} onChange={(e) => onChange(e.target.value === "pin")} aria-label="Qué hace el CSV con este nivel" className={fieldInputClass}>
      <option value="csv">Usar el CSV</option>
      <option value="pin">Fijar a mano</option>
    </select>
  );
}

export const PIN_HELP = "«Usar el CSV»: la siguiente importación puede cambiarle o quitarle el nivel. «Fijar a mano»: el CSV no se lo cambia.";
