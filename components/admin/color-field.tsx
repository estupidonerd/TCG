"use client";

import { useState } from "react";

const HEX_PATTERN = /^#[0-9a-fA-F]{6}$/;

// Selector visual + input de texto hex, sincronizados entre sí por el mismo
// estado. `name` es el input real que viaja en el FormData del form padre
// (siempre el valor de texto, ya validado con el pattern hex).
export function ColorField({
  label,
  name,
  defaultValue,
  onChange,
  onTextChange,
  compact = false,
}: {
  label: string;
  name: string;
  defaultValue: string | null;
  // Opcional: avisa al padre cada vez que el valor es un hex válido (para
  // vistas previas en vivo). Sin esto, el componente funciona igual que antes.
  onChange?: (hex: string) => void;
  // Opcional: avisa con el texto tal cual cada vez que cambia (también vacío o a medio escribir).
  onTextChange?: (text: string) => void;
  // Versión más chica para filas compactas; sin esto se ve igual que siempre.
  compact?: boolean;
}) {
  const [hex, setHex] = useState(defaultValue && HEX_PATTERN.test(defaultValue) ? defaultValue : "#000000");
  const [text, setText] = useState(defaultValue ?? "");

  return (
    <label className="flex flex-col gap-1">
      <span className={compact ? "text-xs font-semibold text-marca-noche/70" : "text-sm font-semibold text-marca-noche"}>
        {label}
      </span>
      <div className="flex items-center gap-2">
        <input
          type="color"
          value={hex}
          onChange={(event) => {
            setHex(event.target.value);
            setText(event.target.value);
            onChange?.(event.target.value);
            onTextChange?.(event.target.value);
          }}
          className={`${compact ? "h-8 w-10" : "h-9 w-12"} shrink-0 cursor-pointer rounded border border-marca-noche/20 bg-white p-1`}
        />
        <input
          type="text"
          name={name}
          value={text}
          onChange={(event) => {
            const value = event.target.value;
            setText(value);
            onTextChange?.(value);
            if (HEX_PATTERN.test(value)) {
              setHex(value);
              onChange?.(value);
            }
          }}
          pattern="^#[0-9a-fA-F]{6}$"
          placeholder="#8100cc"
          className={`${compact ? "w-24 py-1" : "w-28 py-1.5"} rounded border border-marca-noche/20 bg-white px-2 text-sm text-marca-noche focus:border-marca-violeta focus:outline-none`}
        />
      </div>
    </label>
  );
}
