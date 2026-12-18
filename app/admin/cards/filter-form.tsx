"use client";

import { useEffect, useRef, useTransition, type ChangeEvent, type FormEvent, type ReactNode } from "react";
import { usePathname, useRouter, useSearchParams } from "next/navigation";

// Formulario de filtros del listado: al cambiar cualquier lista desplegable se
// aplica solo. El buscador de texto no se aplica al escribir (pediría la lista
// con cada letra): se aplica con Enter (en celular, la tecla «Buscar»). No hay
// botón «Filtrar»: con un solo campo de texto, Enter envía el formulario.
//
// Los filtros siguen en la URL (?set=…&rarity=…&genre=…) y el filtrado sigue en el
// servidor, pero se navega con el router de Next en vez de enviar el
// formulario: no se recarga la página, no parpadea y no se pierde la posición.
// Cada filtro queda en el historial (el botón Atrás vuelve al anterior) y la
// URL se puede compartir. La selección de cartas (sessionStorage) no se toca.
// «Limpiar filtros» aparece solo con algún filtro puesto y vuelve a la lista
// sin filtros por el mismo camino (sin recargar), conservando el orden.
const FILTER_PARAMS = ["q", "set", "rarity", "genre", "print"];

export function AutoFilterForm({ className, children }: { className?: string; children: ReactNode }) {
  const router = useRouter();
  const pathname = usePathname();
  const searchParams = useSearchParams();
  const [pending, startTransition] = useTransition();
  const formRef = useRef<HTMLFormElement>(null);

  // Cuando la URL cambia (un filtro nuevo, o el botón Atrás o Adelante), los
  // campos toman los valores de esa URL. Son campos no controlados
  // (defaultValue que manda el servidor), y React no los vuelve a poner solos
  // al navegar sin recargar: sin esto, con Atrás la lista mostraba el filtro
  // anterior pero las listas desplegables se quedaban con el último.
  useEffect(() => {
    const form = formRef.current;
    if (!form) return;
    for (const element of Array.from(form.elements)) {
      if (element instanceof HTMLSelectElement && element.name) {
        const value = searchParams.get(element.name);
        const hasOption = value !== null && Array.from(element.options).some((o) => o.value === value);
        element.value = hasOption ? value : (element.options[0]?.value ?? "");
      } else if (element instanceof HTMLInputElement && element.name && element.type === "text") {
        element.value = searchParams.get(element.name) ?? "";
      }
    }
  }, [searchParams]);

  const apply = (form: HTMLFormElement) => {
    const params = new URLSearchParams();
    for (const [name, value] of new FormData(form)) {
      if (typeof value === "string" && value.trim() !== "") params.set(name, value);
    }
    const query = params.toString();
    startTransition(() => {
      router.push(query ? `${pathname}?${query}` : pathname, { scroll: false });
    });
  };

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    apply(event.currentTarget);
  };

  // Filtros de verdad (el orden no es un filtro: se conserva al limpiar).
  const hasFilters = FILTER_PARAMS.some((name) => (searchParams.get(name) ?? "").trim() !== "");

  const clearFilters = () => {
    const sort = searchParams.get("sort");
    const query = sort && sort !== "name" ? `?sort=${encodeURIComponent(sort)}` : "";
    startTransition(() => {
      router.push(`${pathname}${query}`, { scroll: false });
    });
  };

  const handleChange = (event: ChangeEvent<HTMLFormElement>) => {
    if (event.target instanceof HTMLSelectElement) {
      apply(event.currentTarget);
    }
  };

  return (
    // method="get" queda como respaldo si el JavaScript no cargó.
    <form
      ref={formRef}
      method="get"
      className={className}
      onSubmit={handleSubmit}
      onChange={handleChange}
      aria-busy={pending}
    >
      {children}
      {hasFilters && (
        <button
          type="button"
          onClick={clearFilters}
          className="w-full touch-manipulation rounded border border-marca-noche/20 bg-white px-4 py-2 text-sm font-semibold text-marca-noche hover:border-marca-violeta hover:text-marca-violeta sm:w-auto"
        >
          Limpiar filtros
        </button>
      )}
      {pending && (
        <span role="status" className="self-center text-sm text-marca-noche/60">
          Filtrando…
        </span>
      )}
    </form>
  );
}
