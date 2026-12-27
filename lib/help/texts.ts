// TODOS los textos de Ayuda viven aquí: la pantalla /ayuda y el formulario de «Enviar feedback».
// Se revisan al reordenar los menús: nombran las secciones Colección, Mercado y Arcade (su nombre se puede cambiar desde
// el admin), las pestañas Mis sobres, Imprimir, Intercambios, Amigos y Tienda, y Canjear, Ajustes y el avatar.

export type HelpLink = { href: string; label: string };

export type HelpQuestion = {
  question: string;
  answer: string;
  link?: HelpLink;
  // Después de la respuesta va el correo de contacto, si está configurado.
  withContact?: boolean;
};

export const HELP_TEXTS = {
  title: "Ayuda",
  intro: "Cómo funciona el juego, preguntas frecuentes y cómo escribirnos.",
  howToPlay: {
    title: "Cómo jugar",
    paragraphs: [
      "Con tus cartas impresas puedes jugar en la mesa. Cada carta tiene un solo número, de 0 a 10, que es a la vez su Poder, su Coste y su Resistencia.",
      "Cada carta tiene además un Género y un Rasgo, y de ellos salen sus habilidades. Con 3 o más cartas del mismo Género en la mesa, su habilidad mejora (versión Fandom).",
      "Imprime tus cartas desde Colección, en la pestaña Imprimir.",
    ],
    download: "Descargar el PDF de la guía",
    downloadName: "guia-estupido-nerd.pdf",
  },
  faqTitle: "Preguntas frecuentes",
  faq: [
    {
      question: "¿Cómo consigo sobres?",
      answer:
        "Con los códigos de los episodios y de los sobres físicos, que canjeas desde tu avatar, en Canjear. También con el sobre mensual automático, que abres en Colección, Mis sobres, y en la Tienda.",
      link: { href: "/canjear", label: "Ir a Canjear" },
    },
    {
      question: "¿Cómo canjeo un código?",
      answer: "Toca tu avatar, elige Canjear, escribe el código y confírmalo.",
      link: { href: "/canjear", label: "Ir a Canjear" },
    },
    {
      question: "¿Qué son las monedas?",
      answer: "Las ganas en Arcade y las gastas en la Tienda. No se compran con dinero.",
    },
    {
      question: "¿Qué es la forja?",
      answer: "Pones cartas repetidas y puede salir algo mejor. Si no sale, puedes recibir monedas de consuelo.",
    },
    {
      question: "¿Cómo intercambio cartas?",
      answer: "En Mercado, pestaña Intercambios: eliges a la persona, las cartas que ofreces y las que pides.",
      link: { href: "/intercambios", label: "Ir a Intercambios" },
    },
    {
      question: "¿Cómo bloqueo a alguien?",
      answer: "Se bloquea desde Amigos o Intercambios y se desbloquea en Ajustes, desde tu avatar.",
      link: { href: "/ajustes", label: "Desbloquear en Ajustes" },
    },
    {
      question: "¿Cómo elimino mi cuenta?",
      answer: "Desde Ajustes, con «Eliminar mi cuenta». Es definitivo.",
      link: { href: "/ajustes", label: "Ir a Ajustes" },
    },
    {
      question: "¿Cómo activo mis ventajas de Patreon?",
      answer:
        "En la Tienda, toca «Soy Patreon», escribe tu nombre y el correo que usas en Patreon y toca «Verificar». Si tu correo está en nuestra lista, se activa al instante; si no, queda pendiente y lo revisamos. Usa solo tu propio correo: si usas el de otra persona, las ventajas de ambas cuentas se suspenden hasta revisarlo.",
      link: { href: "/mercado/tienda", label: "Ir a la Tienda" },
    },
  ] satisfies HelpQuestion[],
  report: {
    title: "Reportar un problema o enviar una sugerencia",
  },
  form: {
    modalTitle: "Cuéntanos qué pasó",
    typeLabel: "Tipo de reporte",
    messageLabel: "Mensaje",
    placeholder: "Escribe aquí tu mensaje…",
    notice: "Guardamos tu navegador y dispositivo para poder reproducir el problema",
    send: "Enviar",
    sending: "Enviando…",
    cancel: "Cancelar",
    close: "Cerrar",
    again: "Enviar otro",
    sentTitle: "¡Gracias por tu mensaje!",
    sentBody: "Ya lo recibimos y lo vamos a revisar.",
    empty: "Escribe un mensaje antes de enviar.",
    failed: "No pudimos enviar tu mensaje. Intenta de nuevo.",
  },
  legal: {
    title: "Legal y contacto",
    privacy: "Política de privacidad",
    terms: "Términos",
    contact: "Correo de contacto",
  },
};
