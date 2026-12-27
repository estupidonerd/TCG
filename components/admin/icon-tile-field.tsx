"use client";

import { useEffect, useRef, useState, type ChangeEvent } from "react";

const HEX_PATTERN = /^#[0-9a-fA-F]{6}$/;

// Cuadrito de ícono: un botón cuadrado que muestra el ícono y, al tocarlo, abre el selector de archivo. Dentro lleva el
// <input type="file"> real (con `name`, en el mismo <form>), así que el FormData es el de siempre. El input es
// `sr-only`, no `hidden`: sigue siendo enfocable y se opera con Enter o Espacio.
//
// El ícono se pinta como máscara con el color dado (el del Género; sin color o con uno inválido, el azul casi negro de
// la marca), que es como lo ve el jugador: así un PNG blanco o transparente también se entiende sobre fondo claro.
// Sin ícono guardado ni elegido muestra un "+".
//
// La vista previa se calcula desde el archivo elegido (input.files): si el selector se cancela y el navegador vacía la
// selección (Chrome), vuelve al ícono guardado en vez de quedarse mostrando una imagen que ya no se enviará.
export function IconTileField({
  name,
  label,
  initialUrl,
  color,
  size = "md",
  onChange,
}: {
  name: string;
  // Nombre del género o rasgo, para el lector de pantalla.
  label: string;
  initialUrl: string | null;
  color?: string | null;
  size?: "md" | "lg";
  // Opcional: avisa con una dirección local del archivo recién elegido (o null si se quitó), para vistas en vivo.
  onChange?: (url: string | null) => void;
}) {
  const [chosenUrl, setChosenUrl] = useState<string | null>(null);
  const chosenRef = useRef<string | null>(null);

  useEffect(() => {
    return () => {
      if (chosenRef.current) URL.revokeObjectURL(chosenRef.current);
    };
  }, []);

  const handleChange = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0] ?? null;
    if (chosenRef.current) URL.revokeObjectURL(chosenRef.current);
    chosenRef.current = file ? URL.createObjectURL(file) : null;
    setChosenUrl(chosenRef.current);
    onChange?.(chosenRef.current);
  };

  const url = chosenUrl ?? initialUrl;
  const tint = color && HEX_PATTERN.test(color) ? color : "var(--marca-noche)";
  const box = size === "lg" ? "h-[72px] w-[72px]" : "h-12 w-12";

  return (
    <label
      className={`relative flex ${box} shrink-0 cursor-pointer items-center justify-center rounded-lg border bg-white focus-within:ring-2 focus-within:ring-marca-violeta ${
        url ? "border-marca-noche/20" : "border-dashed border-marca-noche/40"
      }`}
    >
      <input
        type="file"
        name={name}
        accept="image/png,image/jpeg,image/webp"
        aria-label={url ? `Cambiar el ícono de ${label}` : `Subir el ícono de ${label}`}
        onChange={handleChange}
        className="sr-only"
      />
      {url ? (
        <span
          aria-hidden="true"
          className="block h-[70%] w-[70%]"
          style={{
            backgroundColor: tint,
            WebkitMaskImage: `url(${url})`,
            maskImage: `url(${url})`,
            WebkitMaskRepeat: "no-repeat",
            maskRepeat: "no-repeat",
            WebkitMaskSize: "contain",
            maskSize: "contain",
            WebkitMaskPosition: "center",
            maskPosition: "center",
          }}
        />
      ) : (
        <span aria-hidden="true" className="text-2xl font-bold leading-none text-marca-noche/60">
          +
        </span>
      )}
      {chosenUrl && (
        <span
          title="Cambiado: se guarda al guardar"
          className="absolute -right-1 -top-1 rounded-full bg-marca-violeta px-1.5 py-0.5 text-[9px] font-bold uppercase leading-none text-white"
        >
          Nuevo
        </span>
      )}
    </label>
  );
}
