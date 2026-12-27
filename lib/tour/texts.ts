// Los textos del recorrido de bienvenida, todos aquí: para cambiar una frase o el nombre de una sección basta con
// tocar este archivo. El recorrido no usa capturas ni señala sitios de la pantalla.

// La clave con la que se guarda que ya se vio (user_notices).
export const TOUR_KEY = "welcome_tour";

const SECTION = { arcade: "Arcade", forge: "Forja", shop: "Tienda", help: "Ayuda" } as const;

export const TOUR_STEPS = [
  {
    emoji: "👋",
    title: "Bienvenido al TCG",
    text: "Cada carta es una obra de las que hemos comentado en el podcast. Aquí vive tu colección.",
  },
  {
    emoji: "🎁",
    title: "Sobres y códigos",
    text: "Canjea los códigos de los episodios y de tus sobres físicos para abrir sobres. Además, cada mes te llega uno solo.",
  },
  {
    emoji: "🕹️",
    title: SECTION.arcade,
    text: "Cada día hay un reto. Acierta, mantén tu racha y gana monedas y la carta de la semana.",
  },
  {
    emoji: "⚒️",
    title: `${SECTION.forge} y ${SECTION.shop}`,
    text: `Lleva tus repetidas a la ${SECTION.forge.toLowerCase()} y, con suerte, sale algo mejor. Gasta tus monedas en sobres y en la legendaria del ciclo.`,
  },
  {
    emoji: "🔄",
    title: "Intercambia y juega",
    text: `Cambia cartas con otros jugadores. Y si quieres jugar con cartas de verdad, descarga la guía: en Ajustes, desde ${SECTION.help}.`,
  },
] as const;

export const TOUR_BUTTONS = {
  next: "Siguiente",
  back: "Atrás",
  skip: "Saltar",
  finish: "Empezar",
  step: (n: number, total: number) => `Paso ${n} de ${total}`,
  // El botón de Ayuda para volver a verlo.
  again: "Ver el recorrido",
} as const;
