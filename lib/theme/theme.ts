// El tema del jugador: Claro, Oscuro o Automático (sigue al dispositivo; es el de fábrica). Puro (sin React) para poder
// probarlo. Se guarda en el navegador, no en la base.

export const THEME_KEY = "tcg_theme";
export const THEME_CHOICES = ["light", "dark", "auto"] as const;
export type ThemeChoice = (typeof THEME_CHOICES)[number];
export type Theme = "light" | "dark";

export const THEME_LABELS: Record<ThemeChoice, string> = { light: "Claro", dark: "Oscuro", auto: "Automático" };
// El color de la barra del navegador en el celular.
export const THEME_COLORS: Record<Theme, string> = { light: "#eaeff4", dark: "#000021" };

export function parseThemeChoice(value: unknown): ThemeChoice {
  return value === "light" || value === "dark" ? value : "auto";
}

// /admin se queda siempre en claro, sea cual sea la elección.
export function isAlwaysLight(pathname: string): boolean {
  return pathname === "/admin" || pathname.startsWith("/admin/");
}

export function resolveTheme(choice: ThemeChoice, prefersDark: boolean, pathname: string): Theme {
  if (isAlwaysLight(pathname)) return "light";
  if (choice === "auto") return prefersDark ? "dark" : "light";
  return choice;
}

// Va en el <head> y corre ANTES de la primera pintura, para que no haya un destello de claro. Repite resolveTheme en
// JavaScript plano (theme.test.ts comprueba que dan lo mismo). Sin almacenamiento o sin matchMedia, no falla.
export const THEME_SCRIPT = `(function(){try{
var c="auto";try{var v=localStorage.getItem("${THEME_KEY}");if(v==="light"||v==="dark")c=v}catch(e){}
var p=location.pathname,d=false;try{d=window.matchMedia("(prefers-color-scheme: dark)").matches}catch(e){}
var t=(p==="/admin"||p.indexOf("/admin/")===0)?"light":(c==="auto"?(d?"dark":"light"):c);
document.documentElement.setAttribute("data-theme",t);
var m=document.querySelector('meta[name="theme-color"]');if(m)m.setAttribute("content",t==="dark"?"${THEME_COLORS.dark}":"${THEME_COLORS.light}")
}catch(e){}})()`;
