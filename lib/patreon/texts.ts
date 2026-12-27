// Los textos del botón «Soy Patreon» y sus ventanas. Puro.
import { TIER_LABELS, type PatronStatus } from "./shared.ts";

export const PATREON_TEXTS = {
  button: { none: "Soy Patreon", pending: "Verificación pendiente", review: "En revisión", conflict: "En revisión", patron: "Ya eres Patreon" },
  close: "Cerrar",
  understood: "Entendido",
  form: {
    title: "Soy Patreon",
    intro: "Verificamos tu apoyo con el correo que usas en Patreon.",
    name: "Tu nombre en Patreon",
    email: "Tu correo de Patreon",
    emailHint: "Si usas otro correo en Patreon, cámbialo aquí.",
    honor:
      "Usa solo tu propio correo de Patreon. Si usas el de otra persona, las ventajas de ambas cuentas se suspenden hasta revisarlo.",
    submit: "Verificar",
    sending: "Verificando…",
    failed: "No se pudo verificar. Inténtalo de nuevo.",
    rejected: "No pudimos verificarte. Revisa tus datos e inténtalo de nuevo.",
    retry: (date: string) => `No pudimos verificarte. Podrás intentarlo de nuevo el ${date}.`,
  },
  pending: {
    title: "Verificación pendiente",
    body: "Todavía no pudimos confirmarlo solos. Lo revisamos otra vez cada vez que actualizamos la lista de Patreon. Si quieres que lo miremos antes, escríbenos.",
    fix: "Corregir mis datos",
    left: (n: number) => (n === 1 ? "Te queda 1 corrección hoy." : `Te quedan ${n} correcciones hoy.`),
    none: "Ya no te quedan correcciones hoy.",
  },
  review: { title: "En revisión", body: "Tu solicitud está en revisión con el equipo. Si quieres, escríbenos." },
  conflict: {
    title: "Ventajas suspendidas",
    body: "Las ventajas de Patreon de esta cuenta están suspendidas por la regla de honor: dos cuentas usaron el mismo correo. Lo revisamos con el equipo. Escríbenos para resolverlo.",
  },
  discordRejected: {
    title: "No pudimos verificarte",
    body: "Ese correo de Patreon le corresponde a otra cuenta, según el usuario de Discord. Si crees que es un error, escríbenos.",
  },
  patron: {
    title: "¡Gracias por apoyar el podcast!",
    done: "Listo, ya eres Patreon",
    level: (tier: keyof typeof TIER_LABELS) => `Tu nivel: ${TIER_LABELS[tier]}.`,
    next: (date: string) => `Tu próximo sobre Patreon llega el ${date}.`,
    stored: (n: number) => (n === 1 ? "Tienes 1 sobre Patreon sin abrir." : `Tienes ${n} sobres Patreon sin abrir.`),
    open: "Abrirlos en Mis sobres",
  },
  write: {
    button: "Copiar mensaje y escribirnos",
    copied: "Mensaje copiado. En nuestra página de Patreon toca «Mensaje» y pégalo.",
    // Para quien no pueda escribir allí: el correo de contacto de Ayuda.
    otherwise: "Si no puedes, escríbenos a",
    manual: "No se pudo copiar solo. Copia este mensaje:",
    newTab: " (se abre en una pestaña nueva)",
  },
} as const;

// «2027-03-31» (ya en la zona del juego) como «31 de marzo».
export function longDay(day: string): string {
  const [year, month, date] = day.split("-").map(Number);
  return new Intl.DateTimeFormat("es-CO", { day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(Date.UTC(year, month - 1, date)));
}

export function buttonLabel(state: PatronStatus["state"]): string {
  return state === "rejected" ? PATREON_TEXTS.button.none : PATREON_TEXTS.button[state];
}
