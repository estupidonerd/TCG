"use client";

import { useEffect, useId, useRef, useState } from "react";

const KEY = "admin-section:";

// Una sección que se pliega: título, nota opcional y lo de dentro. Recuerda en este navegador cómo la dejaste. El
// contenido sigue montado aunque esté plegado, así que no se pierde lo escrito sin guardar.
export function CollapsibleSection({
  id,
  title,
  note,
  defaultOpen = false,
  forceOpen = false,
  children,
}: {
  // Fijo y único: con él se recuerda el estado.
  id: string;
  title: string;
  note?: string;
  defaultOpen?: boolean;
  // Se llegó directo a esta sección: sale abierta y a la vista, sin importar cómo se dejó.
  forceOpen?: boolean;
  children: React.ReactNode;
}) {
  const [open, setOpen] = useState(defaultOpen || forceOpen);
  const ref = useRef<HTMLElement>(null);
  const contentId = useId();

  // Se lee después de montar: el servidor no sabe qué guardó este navegador.
  useEffect(() => {
    if (forceOpen) {
      setOpen(true);
      ref.current?.scrollIntoView({ block: "start" });
      return;
    }
    try {
      const saved = window.localStorage.getItem(KEY + id);
      if (saved !== null) setOpen(saved === "1");
    } catch {
      // Sin almacenamiento (modo privado o bloqueado): queda como viene.
    }
  }, [id, forceOpen]);

  const toggle = () => {
    const next = !open;
    setOpen(next);
    try {
      window.localStorage.setItem(KEY + id, next ? "1" : "0");
    } catch {
      // Sin almacenamiento: se pliega igual, solo que no se recuerda.
    }
  };

  return (
    <section ref={ref} className="scroll-mt-4 rounded-lg border border-line bg-surface">
      <h2>
        <button
          type="button"
          aria-expanded={open}
          aria-controls={contentId}
          onClick={toggle}
          className="flex min-h-14 w-full touch-manipulation items-center justify-between gap-3 px-4 py-2 text-left"
        >
          <span className="text-lg">{title}</span>
          <svg
            aria-hidden="true"
            viewBox="0 0 20 20"
            className={`h-5 w-5 shrink-0 transition-transform motion-reduce:transition-none ${open ? "rotate-180" : ""}`}
          >
            <path d="M5 8l5 5 5-5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </button>
      </h2>
      <div id={contentId} hidden={!open} className="border-t border-line p-4">
        {note && <p className="mb-4 text-sm text-muted">{note}</p>}
        {children}
      </div>
    </section>
  );
}
