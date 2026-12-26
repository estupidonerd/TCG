"use client";

import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from "react";
import { usePathname } from "next/navigation";
import { THEME_COLORS, THEME_KEY, parseThemeChoice, resolveTheme, type ThemeChoice } from "@/lib/theme/theme";

type ThemeContextValue = {
  // Null mientras no se ha leído lo guardado (en el servidor no se sabe).
  choice: ThemeChoice | null;
  setChoice: (choice: ThemeChoice) => void;
};

const ThemeContext = createContext<ThemeContextValue>({ choice: null, setChoice: () => {} });

export function useTheme() {
  return useContext(ThemeContext);
}

// Mantiene el tema puesto: al cambiar la elección, al cambiar de pantalla (/admin va siempre en claro), cuando el
// dispositivo pasa de claro a oscuro y cuando se cambia en otra pestaña. La primera vez ya lo puso el script del <head>.
export function ThemeProvider({ children }: { children: ReactNode }) {
  const [choice, setStored] = useState<ThemeChoice | null>(null);
  const pathname = usePathname();

  useEffect(() => {
    const read = () => {
      try {
        setStored(parseThemeChoice(window.localStorage.getItem(THEME_KEY)));
      } catch {
        setStored("auto");
      }
    };
    read();
    const onStorage = (event: StorageEvent) => event.key === THEME_KEY && read();
    window.addEventListener("storage", onStorage);
    return () => window.removeEventListener("storage", onStorage);
  }, []);

  useEffect(() => {
    if (choice === null) return;
    const media = window.matchMedia("(prefers-color-scheme: dark)");
    const apply = () => {
      const theme = resolveTheme(choice, media.matches, pathname);
      document.documentElement.setAttribute("data-theme", theme);
      document.querySelector('meta[name="theme-color"]')?.setAttribute("content", THEME_COLORS[theme]);
    };
    apply();
    media.addEventListener("change", apply);
    return () => media.removeEventListener("change", apply);
  }, [choice, pathname]);

  const setChoice = useCallback((next: ThemeChoice) => {
    // Primero se aplica: si no se puede guardar, igual vale mientras la página siga abierta.
    setStored(next);
    try {
      window.localStorage.setItem(THEME_KEY, next);
    } catch {
      // Sin almacenamiento (modo privado, permisos): no pasa nada.
    }
  }, []);

  return <ThemeContext.Provider value={{ choice, setChoice }}>{children}</ThemeContext.Provider>;
}
